import json
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = "http://127.0.0.1:8000"
PHONE = "+251900000000"
passed = failed = 0


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path,
        data=data,
        method=method,
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        raw = e.read()
        return e.code, json.loads(raw) if raw else None


def check(name, ok):
    global passed, failed
    print(("PASS  " if ok else "FAIL  ") + name)
    if ok:
        passed += 1
    else:
        failed += 1


# --- health ---
s, b = call("GET", "/health")
check("health returns 200", s == 200)
s, b = call("GET", "/health/db")
check("health/db returns 200 and PostGIS version", s == 200 and "postgis" in b)

# --- medicine search ---
s, b = call("GET", "/medicines/search?q=amoxicilin")
check("typo 'amoxicilin' finds Amoxicillin", s == 200 and any(m["name"] == "Amoxicillin" for m in b))
s, b = call("GET", "/medicines/search?q=panadol")
check("brand 'panadol' finds Paracetamol", s == 200 and any(m["name"] == "Paracetamol" for m in b))
s, b = call("GET", "/medicines/search?q=ibu")
check("prefix 'ibu' finds Ibuprofen", s == 200 and any(m["name"] == "Ibuprofen" for m in b))
s, b = call("GET", "/medicines/search?q=xyz")
check("nonsense 'xyz' returns empty list", s == 200 and b == [])
inj = urllib.parse.quote("' OR 1=1 --")
s, b = call("GET", "/medicines/search?q=" + inj)
check("SQL injection attempt returns nothing", s == 200 and b == [])
s, b = call("GET", "/medicines/search?q=a")
check("1-letter search rejected (422)", s == 422)

# --- nearby pharmacies ---
s, near = call("GET", "/pharmacies/nearby?lng=38.78&lat=8.99")
check("nearby returns a non-empty list", s == 200 and len(near) > 0)
dists = [p["distance_m"] for p in near]
check("nearby is sorted nearest first", dists == sorted(dists))
s, b = call("GET", "/pharmacies/nearby?lng=38.78&lat=500")
check("lat=500 rejected (422)", s == 422)
s, wide = call("GET", "/pharmacies/nearby?lng=38.78&lat=8.99&radius_m=10000")
near_ids = {p["id"] for p in near}
far = [p for p in wide if p["id"] not in near_ids]

# --- request flow ---
s, meds = call("GET", "/medicines/search?q=paracetamol")
med_id = meds[0]["id"]
body = {"phone": PHONE, "medicine_id": med_id, "lng": 38.78, "lat": 8.99, "radius_m": 3000}
s, created = call("POST", "/requests", body)
check("create request returns 201", s == 201 and "request_id" in created)
rid = created["request_id"]

bad = dict(body, medicine_id=str(uuid.uuid4()))
s, b = call("POST", "/requests", bad)
check("unknown medicine returns 404", s == 404)

s, b = call("GET", f"/requests/{rid}")
check("new request is open with no responses", s == 200 and b["status"] == "open" and b["responses"] == [])
s, b = call("GET", f"/requests/{uuid.uuid4()}")
check("unknown request returns 404", s == 404)

# --- pharmacy replies ---
ph = near[0]["id"]
s, b = call("POST", f"/requests/{rid}/responses", {"pharmacy_id": ph, "available": True})
check("yes without price rejected (422)", s == 422)
s, b = call("POST", f"/requests/{rid}/responses", {"pharmacy_id": ph, "available": True, "price_birr": 85})
check("yes with price returns 201", s == 201)
s, b = call("GET", f"/requests/{rid}")
check("reply visible with price 85", len(b["responses"]) == 1 and b["responses"][0]["price_birr"] == 85.0)
s, b = call("POST", f"/requests/{rid}/responses", {"pharmacy_id": ph, "available": False})
check("changing reply to No returns 201", s == 201)
s, b = call("GET", f"/requests/{rid}")
check("still one reply, now unavailable, no price",
      len(b["responses"]) == 1 and b["responses"][0]["available"] is False and b["responses"][0]["price_birr"] is None)
if far:
    s, b = call("POST", f"/requests/{rid}/responses", {"pharmacy_id": far[0]["id"], "available": True, "price_birr": 50})
    check("out-of-range pharmacy blocked (403)", s == 403)
else:
    print("SKIP  out-of-range pharmacy test (no far pharmacy found)")
s, b = call("POST", f"/requests/{uuid.uuid4()}/responses", {"pharmacy_id": ph, "available": False})
check("reply to unknown request returns 404", s == 404)

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)