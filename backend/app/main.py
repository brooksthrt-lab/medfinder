import os

import psycopg
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException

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