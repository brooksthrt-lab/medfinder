import os
import secrets
from typing import Literal
from uuid import UUID

import psycopg
from dotenv import load_dotenv
from fastapi import Depends, FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

import hashlib
import hmac
import re
from datetime import datetime, timedelta, timezone

import jwt
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

load_dotenv()
DATABASE_URL = os.getenv("DATABASE_URL")
ADMIN_KEY = os.getenv("ADMIN_KEY")

JWT_SECRET = os.getenv("JWT_SECRET")
DEV_CODE = os.getenv("DEV_CODE")

CODE_TTL_MIN = 5
MAX_ATTEMPTS = 5
MAX_CODES_PER_HOUR = 5
TOKEN_DAYS = 30

if not JWT_SECRET or len(JWT_SECRET) < 32:
    raise RuntimeError("Set JWT_SECRET (32+ characters) in backend/.env")
if DEV_CODE:
    print("WARNING: DEV_CODE is set, so every login code is fixed. Development only.")

app = FastAPI(title="MedFinder API")
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/health/db")
def health_db():
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute("SELECT postgis_version()").fetchone()
        return {"database": "ok", "postgis": row[0]}
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")


@app.get("/pharmacies/nearby")
def nearby_pharmacies(
    lng: float = Query(..., ge=-180, le=180),
    lat: float = Query(..., ge=-90, le=90),
    radius_m: int = Query(3000, ge=100, le=10000),
):
    sql = """
        SELECT id, name, phone, address,
               ST_Distance(
                   location,
                   ST_SetSRID(ST_MakePoint(%(lng)s, %(lat)s), 4326)::geography
               ) AS meters
        FROM pharmacies
        WHERE status = 'approved'
          AND is_open = true
          AND ST_DWithin(
                location,
                ST_SetSRID(ST_MakePoint(%(lng)s, %(lat)s), 4326)::geography,
                %(radius)s
              )
        ORDER BY meters
    """
    params = {"lng": lng, "lat": lat, "radius": radius_m}
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            rows = conn.execute(sql, params).fetchall()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return [
        {
            "id": str(r[0]),
            "name": r[1],
            "phone": r[2],
            "address": r[3],
            "distance_m": round(r[4]),
        }
        for r in rows
    ]

@app.get("/medicines/search")
def search_medicines(q: str = Query(..., min_length=2, max_length=50)):
    q = q.strip()
    sql = """
        SELECT id, name, strength, form, aliases,
               GREATEST(
                   similarity(name, %(q)s),
                   COALESCE(
                       (SELECT max(similarity(a, %(q)s)) FROM unnest(aliases) AS a),
                       0
                   )
               ) AS score
        FROM medicines
        WHERE similarity(name, %(q)s) > 0.25
           OR name ILIKE %(prefix)s
           OR EXISTS (
                SELECT 1 FROM unnest(aliases) AS a
                WHERE similarity(a, %(q)s) > 0.25 OR a ILIKE %(prefix)s
              )
        ORDER BY score DESC, name
        LIMIT 10
    """
    params = {"q": q, "prefix": q + "%"}
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            rows = conn.execute(sql, params).fetchall()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return [
        {
            "id": str(r[0]),
            "name": r[1],
            "strength": r[2],
            "form": r[3],
            "aliases": r[4],
        }
        for r in rows
    ]    

class RequestIn(BaseModel):
    phone: str = Field(min_length=9, max_length=15)
    medicine_id: UUID
    lng: float = Field(ge=-180, le=180)
    lat: float = Field(ge=-90, le=90)
    radius_m: int = Field(3000, ge=100, le=10000)


@app.post("/requests", status_code=201)
def create_request(body: RequestIn):
    point = "ST_SetSRID(ST_MakePoint(%s, %s), 4326)::geography"
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            user = conn.execute(
                """INSERT INTO users (phone) VALUES (%s)
                   ON CONFLICT (phone) DO UPDATE SET phone = EXCLUDED.phone
                   RETURNING id""",
                (body.phone,),
            ).fetchone()

            med = conn.execute(
                "SELECT 1 FROM medicines WHERE id = %s", (body.medicine_id,)
            ).fetchone()
            if med is None:
                raise HTTPException(status_code=404, detail="Medicine not found")

            req = conn.execute(
                f"""INSERT INTO requests (user_id, medicine_id, location, radius_m)
                    VALUES (%s, %s, {point}, %s)
                    RETURNING id, expires_at""",
                (user[0], body.medicine_id, body.lng, body.lat, body.radius_m),
            ).fetchone()

            count = conn.execute(
                f"""SELECT count(*) FROM pharmacies
                    WHERE status = 'approved' AND is_open = true
                      AND ST_DWithin(location, {point}, %s)""",
                (body.lng, body.lat, body.radius_m),
            ).fetchone()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return {
        "request_id": str(req[0]),
        "expires_at": req[1].isoformat(),
        "pharmacies_in_range": count[0],
    }


@app.get("/requests/{request_id}")
def get_request(request_id: UUID):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            req = conn.execute(
                """SELECT r.status, r.expires_at, m.name, m.strength, m.form
                   FROM requests r JOIN medicines m ON m.id = r.medicine_id
                   WHERE r.id = %s""",
                (request_id,),
            ).fetchone()
            if req is None:
                raise HTTPException(status_code=404, detail="Request not found")
            rows = conn.execute(
                """SELECT p.id, p.name, p.phone, p.address,
                          resp.available, resp.price_birr,
                          ST_Distance(p.location, rq.location),
                          ST_X(p.location::geometry), ST_Y(p.location::geometry)
                   FROM responses resp
                   JOIN pharmacies p ON p.id = resp.pharmacy_id
                   JOIN requests rq ON rq.id = resp.request_id
                   WHERE resp.request_id = %s
                   ORDER BY resp.available DESC,
                            resp.price_birr NULLS LAST, 7""",
                (request_id,),
            ).fetchall()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return {
        "status": req[0],
        "expires_at": req[1].isoformat(),
        "medicine": " ".join(x for x in (req[2], req[3], req[4]) if x),
        "responses": [
            {
                "pharmacy_id": str(r[0]),
                "name": r[1],
                "phone": r[2],
                "address": r[3],
                "available": r[4],
                "price_birr": float(r[5]) if r[5] is not None else None,
                "distance_m": round(r[6]),
                "lng": r[7],
                "lat": r[8],
            }
            for r in rows
        ],
    }

class ResponseIn(BaseModel):
    pharmacy_id: UUID
    available: bool
    price_birr: float | None = Field(None, ge=0, le=1000000)


@app.post("/requests/{request_id}/responses", status_code=201)
def reply_to_request(request_id: UUID, body: ResponseIn):
    if body.available and body.price_birr is None:
        raise HTTPException(
            status_code=422, detail="price_birr is required when available is true"
        )
    price = body.price_birr if body.available else None

    try:
        with psycopg.connect(DATABASE_URL) as conn:
            req = conn.execute(
                "SELECT status, expires_at > now() FROM requests WHERE id = %s",
                (request_id,),
            ).fetchone()
            if req is None:
                raise HTTPException(status_code=404, detail="Request not found")
            if req[0] != "open" or not req[1]:
                raise HTTPException(status_code=409, detail="Request is closed or expired")

            eligible = conn.execute(
                """SELECT 1 FROM pharmacies p, requests r
                   WHERE p.id = %s AND r.id = %s
                     AND p.status = 'approved' AND p.is_open = true
                     AND ST_DWithin(p.location, r.location, r.radius_m)""",
                (body.pharmacy_id, request_id),
            ).fetchone()
            if eligible is None:
                raise HTTPException(
                    status_code=403, detail="Pharmacy is not eligible for this request"
                )

            row = conn.execute(
                """INSERT INTO responses (request_id, pharmacy_id, available, price_birr)
                   VALUES (%s, %s, %s, %s)
                   ON CONFLICT (request_id, pharmacy_id)
                   DO UPDATE SET available = EXCLUDED.available,
                                 price_birr = EXCLUDED.price_birr
                   RETURNING id""",
                (request_id, body.pharmacy_id, body.available, price),
            ).fetchone()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return {"response_id": str(row[0])}

@app.get("/pharmacies/{pharmacy_id}/requests")
def pharmacy_inbox(pharmacy_id: UUID):
    sql = """
        SELECT r.id, m.name, m.strength, m.form,
               r.created_at, r.expires_at,
               ST_Distance(p.location, r.location),
               ST_X(ST_SnapToGrid(r.location::geometry, 0.005)),
               ST_Y(ST_SnapToGrid(r.location::geometry, 0.005)),
               ST_X(p.location::geometry),
               ST_Y(p.location::geometry)
        FROM requests r
        JOIN medicines m ON m.id = r.medicine_id
        JOIN pharmacies p ON p.id = %s
        WHERE r.status = 'open'
          AND r.expires_at > now()
          AND ST_DWithin(p.location, r.location, r.radius_m)
          AND NOT EXISTS (
                SELECT 1 FROM responses x
                WHERE x.request_id = r.id AND x.pharmacy_id = p.id
              )
        ORDER BY r.created_at DESC
    """
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            ph = conn.execute(
                "SELECT status, is_open FROM pharmacies WHERE id = %s",
                (pharmacy_id,),
            ).fetchone()
            if ph is None:
                raise HTTPException(status_code=404, detail="Pharmacy not found")
            if ph[0] != "approved" or not ph[1]:
                return []
            rows = conn.execute(sql, (pharmacy_id,)).fetchall()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return [
        {
            "request_id": str(r[0]),
            "medicine": r[1],
            "strength": r[2],
            "form": r[3],
            "created_at": r[4].isoformat(),
            "expires_at": r[5].isoformat(),
            "distance_m": max(100, int(round(r[6], -2))),
            "approx_lng": r[7],
            "approx_lat": r[8],
            "pharmacy_lng": r[9],
            "pharmacy_lat": r[10],
        }
        for r in rows
    ]
@app.get("/pharmacies")
def list_pharmacies():
    # TEMPORARY dev helper for the pharmacy picker. Remove when login exists.
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            rows = conn.execute(
                "SELECT id, name FROM pharmacies WHERE status = 'approved' ORDER BY name"
            ).fetchall()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    return [{"id": str(r[0]), "name": r[1]} for r in rows]  

class OpenIn(BaseModel):
    is_open: bool


@app.get("/pharmacies/{pharmacy_id}")
def get_pharmacy(pharmacy_id: UUID):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                "SELECT name, status, is_open FROM pharmacies WHERE id = %s",
                (pharmacy_id,),
            ).fetchone()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    if row is None:
        raise HTTPException(status_code=404, detail="Pharmacy not found")
    return {"id": str(pharmacy_id), "name": row[0], "status": row[1], "is_open": row[2]}


@app.patch("/pharmacies/{pharmacy_id}/open")
def set_pharmacy_open(pharmacy_id: UUID, body: OpenIn):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                """UPDATE pharmacies SET is_open = %s
                   WHERE id = %s AND status = 'approved'
                   RETURNING is_open""",
                (body.is_open, pharmacy_id),
            ).fetchone()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    if row is None:
        raise HTTPException(status_code=404, detail="Approved pharmacy not found")
    return {"is_open": row[0]} 

@app.get("/pharmacies/{pharmacy_id}/history")
def pharmacy_history(pharmacy_id: UUID):
    sql = """
        SELECT m.name, m.strength, m.form,
               resp.available, resp.price_birr, resp.created_at,
               (r.status = 'open' AND r.expires_at > now())
        FROM responses resp
        JOIN requests r ON r.id = resp.request_id
        JOIN medicines m ON m.id = r.medicine_id
        WHERE resp.pharmacy_id = %s
        ORDER BY resp.created_at DESC
        LIMIT 50
    """
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            ph = conn.execute(
                "SELECT 1 FROM pharmacies WHERE id = %s", (pharmacy_id,)
            ).fetchone()
            if ph is None:
                raise HTTPException(status_code=404, detail="Pharmacy not found")
            rows = conn.execute(sql, (pharmacy_id,)).fetchall()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    return [
        {
            "medicine": r[0],
            "strength": r[1],
            "form": r[2],
            "available": r[3],
            "price_birr": float(r[4]) if r[4] is not None else None,
            "replied_at": r[5].isoformat(),
            "request_open": r[6],
        }
        for r in rows
    ]  

class RegisterIn(BaseModel):
    name: str = Field(min_length=2, max_length=100)
    phone: str = Field(min_length=9, max_length=15)
    license_no: str = Field(min_length=3, max_length=50)
    address: str | None = Field(None, max_length=200)
    lng: float = Field(ge=-180, le=180)
    lat: float = Field(ge=-90, le=90)


@app.post("/pharmacies/register", status_code=201)
def register_pharmacy(body: RegisterIn):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                """INSERT INTO pharmacies (name, phone, license_no, address, location)
                   VALUES (%s, %s, %s, %s,
                           ST_SetSRID(ST_MakePoint(%s, %s), 4326)::geography)
                   RETURNING id""",
                (
                    body.name.strip(),
                    body.phone.strip(),
                    body.license_no.strip(),
                    body.address.strip() if body.address else None,
                    body.lng,
                    body.lat,
                ),
            ).fetchone()
    except psycopg.errors.UniqueViolation:
        raise HTTPException(
            status_code=409, detail="A pharmacy with this phone is already registered"
        )
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    return {"pharmacy_id": str(row[0]), "status": "pending"}


def require_admin(x_admin_key: str | None = Header(None)):
    if (
        not ADMIN_KEY
        or not x_admin_key
        or not secrets.compare_digest(x_admin_key.encode(), ADMIN_KEY.encode())
    ):
        raise HTTPException(status_code=401, detail="Admin key required")


class StatusIn(BaseModel):
    status: Literal["approved", "suspended"]


@app.get("/admin/pharmacies", dependencies=[Depends(require_admin)])
def admin_list(
    status: Literal["pending", "approved", "suspended"] = "pending",
):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            rows = conn.execute(
                """SELECT id, name, phone, license_no, address, created_at,
                          ST_X(location::geometry), ST_Y(location::geometry)
                   FROM pharmacies WHERE status = %s ORDER BY created_at""",
                (status,),
            ).fetchall()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    return [
        {
            "id": str(r[0]), "name": r[1], "phone": r[2], "license_no": r[3],
            "address": r[4], "created_at": r[5].isoformat(),
            "lng": r[6], "lat": r[7],
        }
        for r in rows
    ]


@app.post(
    "/admin/pharmacies/{pharmacy_id}/status",
    dependencies=[Depends(require_admin)],
)
def admin_set_status(pharmacy_id: UUID, body: StatusIn):
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                "UPDATE pharmacies SET status = %s WHERE id = %s RETURNING status",
                (body.status, pharmacy_id),
            ).fetchone()
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    if row is None:
        raise HTTPException(status_code=404, detail="Pharmacy not found")
    return {"status": row[0]}   

def normalize_phone(raw: str) -> str:
    p = re.sub(r"[\s\-()]", "", raw)
    if re.fullmatch(r"0[79]\d{8}", p):
        p = "+251" + p[1:]
    elif re.fullmatch(r"251[79]\d{8}", p):
        p = "+" + p
    if not re.fullmatch(r"\+\d{10,15}", p):
        raise HTTPException(status_code=422, detail="Enter a valid phone number")
    return p


def hash_code(phone: str, code: str) -> str:
    return hmac.new(
        JWT_SECRET.encode(), f"{phone}:{code}".encode(), hashlib.sha256
    ).hexdigest()


class CodeRequestIn(BaseModel):
    phone: str = Field(min_length=9, max_length=20)


class VerifyIn(BaseModel):
    phone: str = Field(min_length=9, max_length=20)
    code: str = Field(pattern=r"^\d{6}$")
    role: Literal["patient", "pharmacy"]


@app.post("/auth/request-code")
def request_code(body: CodeRequestIn):
    phone = normalize_phone(body.phone)
    code = DEV_CODE or f"{secrets.randbelow(1_000_000):06d}"
    expires = datetime.now(timezone.utc) + timedelta(minutes=CODE_TTL_MIN)
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            recent = conn.execute(
                """SELECT count(*) FROM login_codes
                   WHERE phone = %s AND created_at > now() - interval '1 hour'""",
                (phone,),
            ).fetchone()[0]
            too_many = recent >= MAX_CODES_PER_HOUR
            if not too_many:
                conn.execute(
                    """INSERT INTO login_codes (phone, code_hash, expires_at)
                       VALUES (%s, %s, %s)""",
                    (phone, hash_code(phone, code), expires),
                )
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")
    if too_many:
        raise HTTPException(
            status_code=429, detail="Too many codes requested. Try again later."
        )
    # Development stand-in for an SMS provider.
    print(f"[DEV] Login code for {phone}: {code}")
    return {"sent": True}


@app.post("/auth/verify-code")
def verify_code(body: VerifyIn):
    phone = normalize_phone(body.phone)
    outcome = "invalid"
    try:
        with psycopg.connect(DATABASE_URL) as conn:
            row = conn.execute(
                """SELECT id, code_hash, attempts FROM login_codes
                   WHERE phone = %s AND used = false AND expires_at > now()
                   ORDER BY created_at DESC LIMIT 1
                   FOR UPDATE""",
                (phone,),
            ).fetchone()
            if row is not None:
                if row[2] >= MAX_ATTEMPTS:
                    outcome = "locked"
                elif hmac.compare_digest(row[1], hash_code(phone, body.code)):
                    conn.execute(
                        "UPDATE login_codes SET used = true WHERE id = %s", (row[0],)
                    )
                    outcome = "ok"
                else:
                    conn.execute(
                        "UPDATE login_codes SET attempts = attempts + 1 WHERE id = %s",
                        (row[0],),
                    )
    except Exception:
        raise HTTPException(status_code=503, detail="Database unreachable")

    # Raised after the with-block so the attempt counter is committed first.
    if outcome == "locked":
        raise HTTPException(
            status_code=429, detail="Too many wrong tries. Request a new code."
        )
    if outcome != "ok":
        raise HTTPException(status_code=401, detail="Wrong or expired code")

    token = jwt.encode(
        {
            "sub": phone,
            "role": body.role,
            "exp": datetime.now(timezone.utc) + timedelta(days=TOKEN_DAYS),
        },
        JWT_SECRET,
        algorithm="HS256",
    )
    return {"token": token, "role": body.role, "phone": phone}


bearer = HTTPBearer(auto_error=False)


def current_claims(
    creds: HTTPAuthorizationCredentials | None = Depends(bearer),
) -> dict:
    if creds is None:
        raise HTTPException(status_code=401, detail="Login required")
    try:
        return jwt.decode(creds.credentials, JWT_SECRET, algorithms=["HS256"])
    except jwt.PyJWTError:
        raise HTTPException(status_code=401, detail="Invalid or expired token")


@app.get("/auth/me")
def whoami(claims: dict = Depends(current_claims)):
    return {"phone": claims["sub"], "role": claims["role"]}      