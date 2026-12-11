import os

import psycopg
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, Query

load_dotenv()
DATABASE_URL = os.getenv("DATABASE_URL")

app = FastAPI(title="MedFinder API")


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