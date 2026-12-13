import json
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = "http://127.0.0.1:8000"
CODE = "123456"  # requires DEV_CODE=123456 in backend/.env
PATIENT = "+251900000000"
OTHER_PATIENT = "+251900000099"
PHARMACY_A = "+251911000001"  # Test Pharmacy A (seed.sql), near the test point
PHARMACY_C = "+251911000003"  # Test Pharmacy C, far away
passed = failed = 0


def call(method, path, body=None, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        raw = e.read()
        return e.code, json.loads(raw) if raw else None


def login(phone, role):
    call("POST", "/auth/request-code", {"phone": phone})
    s, b = call("POST", "/auth/verify-code", {"phone": phone, "code": CODE, "role": role})
    if s != 200:
        print(f"Login failed for {phone} ({s}). Is DEV_CODE=123456 set? Too many codes this hour?")
        sys.exit(1)
    return b["token"]


def check(name, ok):
    global passed, failed
    print(("PASS  " if ok else "FAIL  ") + name)
    passed, failed = (passed + 1, failed) if ok else (passed, failed + 1)


pat = login(PATIENT, "patient")
other = login(OTHER_PATIENT, "patient")
pha = login(PHARMACY_A, "pharmacy")
phc = login(PHARMACY_C, "pharmacy")

s, _ = call("GET", "/health")
check("health returns 200", s == 200)

# --- access control ---
s, _ = call("GET", "/auth/me")
check("no token is rejected (401)", s == 401)
s, _ = call("POST", "/requests", {"medicine_id": str(uuid.uuid4()), "lng": 38.78, "lat": 8.99})
check("creating a request without login is rejected (401)", s == 401)
s, _ = call("GET", "/me/requests", token=pat)
check("patient token on pharmacy endpoint is rejected (403)", s == 403)
s, _ = call("POST", "/requests", {"medicine_id": str(uuid.uuid4()), "lng": 38.78, "lat": 8.99}, token=pha)
check("pharmacy token on patient endpoint is rejected (403)", s == 403)

# --- search and nearby ---
s, b = call("GET", "/medicines/search?q=amoxicilin")
check("typo 'amoxicilin' finds Amoxicillin", s == 200 and any(m["name"] == "Amoxicillin" for m in b))
s, b = call("GET", "/medicines/search?q=panadol")
check("brand 'panadol' finds Paracetamol", s == 200 and any(m["name"] == "Paracetamol" for m in b))
s, b = call("GET", "/medicines/search?q=" + urllib.parse.quote("' OR 1=1 --"))
check("SQL injection attempt returns nothing", s == 200 and b == [])
s, _ = call("GET", "/pharmacies/nearby?lng=38.78&lat=8.99")
check("nearby requires login (401)", s == 401)
s, near = call("GET", "/pharmacies/nearby?lng=38.78&lat=8.99", token=pat)
check("nearby works, is sorted, hides phones",
      s == 200 and len(near) > 0
      and [p["distance_m"] for p in near] == sorted(p["distance_m"] for p in near)
      and all("phone" not in p for p in near))

# --- request flow ---
s, meds = call("GET", "/medicines/search?q=paracetamol")
med_id = meds[0]["id"]
body = {"medicine_id": med_id, "lng": 38.78, "lat": 8.99, "radius_m": 3000}
s, created = call("POST", "/requests", body, token=pat)
check("create request returns 201", s == 201 and "request_id" in created)
rid = created["request_id"]
s, _ = call("POST", "/requests", dict(body, medicine_id=str(uuid.uuid4())), token=pat)
check("unknown medicine returns 404", s == 404)
s, b = call("GET", f"/requests/{rid}", token=pat)
check("owner sees open request with no replies", s == 200 and b["status"] == "open" and b["responses"] == [])
s, _ = call("GET", f"/requests/{rid}", token=other)
check("another patient cannot read it (404)", s == 404)
s, _ = call("GET", f"/requests/{rid}", token=pha)
check("a pharmacy cannot read patient requests (403)", s == 403)

# --- pharmacy side ---
s, b = call("GET", "/me/requests", token=pha)
check("request shows in pharmacy A inbox", s == 200 and any(r["request_id"] == rid for r in b))
s, b = call("GET", "/me/requests", token=phc)
check("far pharmacy C does not see it", s == 200 and not any(r["request_id"] == rid for r in b))
s, _ = call("POST", f"/requests/{rid}/responses", {"available": True}, token=pha)
check("yes without price rejected (422)", s == 422)
s, _ = call("POST", f"/requests/{rid}/responses", {"available": True, "price_birr": 85}, token=pha)
check("yes with price returns 201", s == 201)
s, b = call("GET", f"/requests/{rid}", token=pat)
check("patient sees price 85", len(b["responses"]) == 1 and b["responses"][0]["price_birr"] == 85.0)
s, _ = call("POST", f"/requests/{rid}/responses", {"available": False}, token=pha)
s, b = call("GET", f"/requests/{rid}", token=pat)
check("changed reply: still one, unavailable, no price",
      len(b["responses"]) == 1 and b["responses"][0]["available"] is False
      and b["responses"][0]["price_birr"] is None)
s, b = call("GET", "/me/requests", token=pha)
check("answered request leaves the inbox", not any(r["request_id"] == rid for r in b))
s, _ = call("POST", f"/requests/{rid}/responses", {"available": True, "price_birr": 50}, token=phc)
check("out-of-range pharmacy blocked (403)", s == 403)
s, _ = call("POST", f"/requests/{rid}/responses", {"available": False}, token=pat)
check("patient cannot reply as a pharmacy (403)", s == 403)
s, _ = call("POST", f"/requests/{uuid.uuid4()}/responses", {"available": False}, token=pha)
check("reply to unknown request returns 404", s == 404)
s, b = call("GET", "/me/history", token=pha)
check("reply appears in history", s == 200 and len(b) > 0)
s, b = call("GET", "/me/pharmacy", token=pha)
check("my pharmacy is approved", s == 200 and b["status"] == "approved")

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)