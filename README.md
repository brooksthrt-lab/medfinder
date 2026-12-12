# MedFinder

A request-based medicine finder for Addis Ababa. Patients request a medicine,
nearby pharmacies reply with availability and price, and the patient picks one.

## Stack
- Backend: Python (FastAPI), PostgreSQL + PostGIS
- Mobile: Flutter (patient app + pharmacy app)

## Status
Backend MVP working: fuzzy medicine search, nearby pharmacy search, request/reply flow, and a smoke test suite. Flutter apps next.

## Run locally

1. Install PostgreSQL 17 + PostGIS, create a database named `medfinder`
2. Run `backend/db/schema.sql`, then `backend/db/seed.sql`
3. Copy `backend/.env.example` to `backend/.env` and set your password
4. In `backend/`: create a venv, `pip install -r requirements.txt`
5. Start the API: `uvicorn app.main:app --reload`
6. Test it: `python tests/smoke_test.py`

API docs: http://127.0.0.1:8000/docs