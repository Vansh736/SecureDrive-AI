"""
main.py — Hybrid IDS API v5: RF (global) + Adaptive Behavioral Engine (per-user)

Backend is the SOLE source of truth for:
  • Anomaly detection
  • OTP triggering decisions
  • OTP reason_type classification (critical vs step_up)
  • Rate limiting

Endpoints:
  POST /predict                        → Hybrid detection + standardized OTP decision
  POST /otp/generate                   → Generate OTP (action-based, backend-classified)
  POST /otp/verify                     → Verify OTP (action-bound)
  GET  /otp/rate-limit/{username}      → Rate-limit status for a user
  GET  /user/{username}                → User history & behavioral model status
  GET  /user/{username}/history        → Raw session hours (for chart)
  POST /user/{username}/reset          → Wipe behavioral baseline
  POST /user/{username}/inject-test-data → Inject synthetic sessions (testing)
  GET  /health                         → Health check
  GET  /                               → Config & version
"""

import sys
sys.stdout.reconfigure(encoding='utf-8', errors='replace')
sys.stderr.reconfigure(encoding='utf-8', errors='replace')

from pydantic import BaseModel
from typing import Optional
from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.middleware.cors import CORSMiddleware
import joblib
import pandas as pd
from dotenv import load_dotenv

load_dotenv()

from adaptive_ids import (
    log_login_event,
    score_login_anomaly,
    get_user_session_count,
    get_user_history,
    delete_user_history,
    MIN_SESSIONS_TO_TRAIN,
    N_SESSIONS,
    STD_UNSTABLE_THRESHOLD,
    TOLERANCE_STABLE,
    TOLERANCE_UNSTABLE,
)
from otp_service import (
    generate_otp,
    verify_otp,
    get_rate_limit_status,
    OTP_TTL_SECONDS,
    MAX_ATTEMPTS,
    CRITICAL_ACTIONS,
)

app = FastAPI(title="SecureDrive Hybrid IDS — v5")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.middleware("http")
async def log_requests(request: Request, call_next):
    print(f"[API] {request.method} {request.url.path}")
    return await call_next(request)


# ── Load Random Forest model ─────────────────────────────────────────────────────
try:
    model    = joblib.load("model.pkl")
    features = joblib.load("model_features.pkl")
    print("[OK] RF model loaded")
except Exception as e:
    print(f"[!] RF model load failed: {e}")
    model, features = None, []


# ═══════════════════════════════════════════════════════════════════════════════
# REQUEST / RESPONSE SCHEMAS
# ═══════════════════════════════════════════════════════════════════════════════

class PredictRequest(BaseModel):
    username:            str   = "anonymous"
    unusual_time_access: int
    failed_logins:       int
    ip_reputation_score: float
    device_trust_score:  int   = 1
    session_duration:    float
    login_attempts:      int
    browser_type:        int   = 1       # 1=Mobile 2=Desktop 3=Other
    local_hour:          Optional[int]   = None   # 0–23 (client local time)
    local_minute:        Optional[int]   = None   # 0–59
    local_day_of_week:   Optional[int]   = None   # 0=Mon … 6=Sun


class OtpGenerateRequest(BaseModel):
    username:   str
    email:      str  = ""
    # 'action' is the canonical field — backend maps it to reason_type
    action:     str  = "login"      # login | password_change | delete_account | email_change | device_change
    login_data: Optional[dict] = None
    reason:     str  = ""

class OtpVerifyRequest(BaseModel):
    session_id:      str
    code:            str
    expected_action: Optional[str] = None   # if provided, backend enforces action binding

# ═══════════════════════════════════════════════════════════════════════════════
# /predict — MAIN DETECTION ENDPOINT
# ═══════════════════════════════════════════════════════════════════════════════

@app.post("/predict")
def predict(req: PredictRequest):
    try:
        print("REQUEST:", req.model_dump())
        """
        Hybrid IDS: RF (global threats) + Adaptive Behavioral Engine (personal patterns).

        Standardized response includes:
          require_otp     – bool  : should the client prompt for OTP?
          reason_type     – str   : "step_up" (for all login-anomaly OTPs)
          ttl_seconds     – int   : OTP validity window
          is_anomaly      – bool  : was this flagged by the behavioral engine?
          user_type       – str   : "stable" | "unstable" | "learning" | "night_rule"
          tolerance_used  – float : hours tolerance applied (null during learning)
        """
        print(f"\n[PREDICT] user='{req.username}' | {req.local_hour}:{req.local_minute}")

        if model is None:
            raise HTTPException(status_code=503, detail="RF model not loaded — check model.pkl")

        # ── 1. Global RF Prediction ──────────────────────────────────────────────
        data = [[
            req.unusual_time_access,
            req.failed_logins,
            int(req.ip_reputation_score * 100),
            req.device_trust_score,
            req.session_duration,
            req.login_attempts,
        ]]
        df            = pd.DataFrame(data, columns=features)
        rf_raw        = model.predict(df)[0]
        rf_proba      = model.predict_proba(df)[0]
        rf_confidence = float(max(rf_proba))
        rf_is_bad     = rf_raw != "Normal"

        # ── 2. Adaptive Behavioral Engine ────────────────────────────────────────
        current_login_data = {
            "unusual_time_access": req.unusual_time_access,
            "failed_logins":       req.failed_logins,
            "ip_reputation_score": req.ip_reputation_score,
            "session_duration":    req.session_duration,
            "login_attempts":      req.login_attempts,
            "browser_type":        req.browser_type,
            "local_hour":          req.local_hour,
            "local_minute":        req.local_minute,
            "local_day_of_week":   req.local_day_of_week,
        }
        anomaly = score_login_anomaly(req.username, current_login_data)

        # ── 3. Session Learning (only for clean, normal logins) ──────────────────
        if not rf_is_bad and not anomaly["is_anomaly"] and req.username != "anonymous":
            new_count = log_login_event(req.username, current_login_data)
            anomaly["session_count"] = new_count
            sessions_left = max(0, MIN_SESSIONS_TO_TRAIN - new_count)
            anomaly["message"] = (
                f"AI Learning: {sessions_left} more session(s) needed"
                if sessions_left > 0 else
                f"✅ Normal — matched profile ({new_count} sessions)"
            )
            anomaly["needs_more_data"] = sessions_left > 0

        # ── 4. Final Decision ────────────────────────────────────────────────────
        # Backend is sole authority — Flutter MUST NOT override this
        behavioral_anomaly = anomaly["is_anomaly"] and not anomaly["needs_more_data"]
        final_intrusion    = rf_is_bad or behavioral_anomaly

        if rf_is_bad and behavioral_anomaly:
            risk_level     = "Critical"
            confidence     = min(rf_confidence + 0.1, 0.99)
            trigger_reason = "Both global RF model and personal baseline flagged this login"
        elif rf_is_bad:
            risk_level     = "High"
            confidence     = rf_confidence
            trigger_reason = f"Global RF model: {rf_raw}"
        elif behavioral_anomaly:
            risk_level     = "Medium"
            confidence     = max(0.60, min(0.90, 0.75 + abs(anomaly["anomaly_score"]) * 0.5))
            trigger_reason = anomaly["message"]
        else:
            risk_level     = "Low"
            confidence     = rf_confidence
            trigger_reason = "Normal — matched both global and personal pattern"

        require_otp = risk_level in ("Critical", "High", "Medium")

        # ── 5. Standardized Response & Logging ───────────────────────────────────
        resp = {
            # ── STANDARDIZED FIELDS (spec §6) ──────────────────────────────────
            "require_otp":    require_otp,
            "reason_type":    "step_up",
            "ttl_seconds":    OTP_TTL_SECONDS,
            "is_anomaly":     anomaly["is_anomaly"],
            "user_type":      anomaly.get("user_type", "learning"),
            "tolerance_used": anomaly.get("tolerance_used"),

            # ── BACKWARD-COMPATIBLE FIELDS ──────────────────────────────────────
            "prediction":    1 if final_intrusion else 0,
            "result":        "Intrusion Traffic" if final_intrusion else "Normal Traffic",
            "confidence":    round(confidence, 2),
            "risk_level":    risk_level,
            "action":        "otp_required" if require_otp else "allow",
            "otp_required":  require_otp,

            # ── DETAILED BREAKDOWN ──────────────────────────────────────────────
            "rf_result":        rf_raw,
            "rf_confidence":    round(rf_confidence, 2),
            "if_is_anomaly":    anomaly["is_anomaly"],
            "if_score":         anomaly["anomaly_score"],
            "if_needs_data":    anomaly["needs_more_data"],
            "if_session_count": anomaly["session_count"],
            "if_message":       anomaly["message"],
            "if_time_flag":     anomaly.get("time_flag", False),
            "if_time_min_dist": anomaly.get("time_min_dist"),
            "if_hour_std":      anomaly.get("hour_std"),
            "if_tolerance_used":anomaly.get("tolerance_used"),
            "if_user_type":     anomaly.get("user_type", "learning"),
            "trigger_reason":   trigger_reason,
            "is_safe_learning": True,
            "learning_blocked_reason": None,
        }
        print(f"\n==== PREDICT RESPONSE ====\n"
              f"  user={req.username} time={req.local_hour}:{req.local_minute}\n"
              f"  require_otp={require_otp} is_anomaly={anomaly['is_anomaly']}\n"
              f"  minDiff={anomaly.get('time_min_dist')} tolerance={anomaly.get('tolerance_used')}\n"
              f"  risk_level={risk_level} user_type={anomaly.get('user_type')}\n"
              f"==========================\n")
        return resp
    except Exception as e:
        print(f"CRASH in /predict: {e}")
        import traceback
        traceback.print_exc()
        return {
            "require_otp":    True,
            "reason_type":    "error_fallback",
            "ttl_seconds":    OTP_TTL_SECONDS,
            "is_anomaly":     True,
            "user_type":      "learning",
            "tolerance_used": None,
            "prediction":     1,
            "result":         "Intrusion Traffic",
            "confidence":     1.0,
            "risk_level":     "Critical",
            "action":         "otp_required",
            "otp_required":   True,
            "rf_result":      "Normal",
            "rf_confidence":  1.0,
            "if_is_anomaly":  True,
            "if_score":       0.0,
            "if_needs_data":  True,
            "if_session_count": 0,
            "if_message":     f"Fallback due to backend error: {e}",
            "if_time_flag":   False,
            "if_time_min_dist": None,
            "if_hour_std":    None,
            "if_tolerance_used": None,
            "if_user_type":   "learning",
            "trigger_reason": "Backend internal crash",
        }


# ═══════════════════════════════════════════════════════════════════════════════
# OTP ENDPOINTS
# ═══════════════════════════════════════════════════════════════════════════════

@app.post("/otp/generate")
def otp_generate(req: OtpGenerateRequest):
    print(f"\n[API] /otp/generate | user={req.username}")
    try:
        result = generate_otp(
            username   = req.username,
            email      = req.email,
            action     = req.action,
            login_data = req.login_data,
            reason     = req.reason,
        )
        print(f"[API] /otp/generate -> SUCCESS (session={result['session_id'][:8]})")
    except ValueError as e:
        print(f"[API] /otp/generate -> RATE LIMITED: {e}")
        raise HTTPException(status_code=429, detail=str(e))
    except Exception as e:
        print(f"[API] /otp/generate -> ERROR: {e}")
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=str(e))

    return {
        "session_id":   result["session_id"],
        "ttl_seconds":  result["ttl_seconds"],
        "is_critical":  result["is_critical"],
        "reason_type":  result["reason_type"],
        "max_attempts": MAX_ATTEMPTS,
        "message": (
            "[CRITICAL ACTION] OTP sent. Check your email."
            if result["is_critical"] else
            "Step-up OTP sent. Check your email or console."
        ),
    }


@app.post("/otp/verify")
def otp_verify(req: OtpVerifyRequest):
    """
    Verify OTP. Optionally enforce action binding.
    On success, records the verified login session to the behavioral baseline.
    """
    print(f"[OTP/VERIFY] session={req.session_id[:8]}... | expected_action={req.expected_action}")
    result = verify_otp(
        session_id      = req.session_id,
        code            = req.code,
        expected_action = req.expected_action,
    )

    # On verified login OTP → record session to behavioral baseline
    if result.get("ok") and result.get("action") == "login":
        username   = result.get("username")
        login_data = result.get("login_data", {})
        if username and login_data:
            print(f"[OTP/VERIFY] Recording behavioral session for '{username}'...")
            new_count = log_login_event(username, login_data)
            result["updated_session_count"] = new_count
        else:
            print(f"[OTP/VERIFY] ⚠ Login OTP ok but missing username/login_data")

    return result


@app.get("/otp/rate-limit/{username}")
def otp_rate_limit_status(username: str):
    """Check how many OTP requests a user has made in the current window."""
    return get_rate_limit_status(username)


# ═══════════════════════════════════════════════════════════════════════════════
# USER HISTORY ENDPOINTS
# ═══════════════════════════════════════════════════════════════════════════════

@app.get("/user/{username}")
def get_user_info(username: str):
    count   = get_user_session_count(username)
    history = get_user_history(username)
    return {
        "username":               username,
        "session_count":          count,
        "model_trained":          count >= MIN_SESSIONS_TO_TRAIN,
        "sessions_until_trained": max(0, MIN_SESSIONS_TO_TRAIN - count),
        "last_5_logins":          history[-5:] if history else [],
        "history":                [e["hour_of_day"] for e in history] if history else [],
        "message": (
            f"Adaptive detection ACTIVE (trained on {count} sessions)"
            if count >= MIN_SESSIONS_TO_TRAIN else
            f"Learning — {MIN_SESSIONS_TO_TRAIN - count} more normal login(s) needed"
        ),
    }


@app.get("/user/{username}/history")
def get_user_history_list(username: str, response: Response):
    """Raw session times for behavioral chart."""
    history = get_user_history(username)
    times   = [e["hour_of_day"] for e in history] if history else []
    print(f"[API] History for '{username}' — {len(times)} sessions")
    response.headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
    response.headers["Pragma"]        = "no-cache"
    response.headers["Expires"]       = "0"
    return {"username": username, "history": times}


@app.post("/user/{username}/reset")
@app.delete("/user/{username}/reset")
def reset_user_ai(username: str):
    success = delete_user_history(username)
    if success:
        return {"message": f"Behavioral baseline cleared for '{username}'"}
    raise HTTPException(status_code=500, detail="Failed to clear history")


# ── Test Data Injection ──────────────────────────────────────────────────────────
class InjectTestDataRequest(BaseModel):
    num_sessions: int   = 20
    offset_hours: float = 8.0
    ip_rep:       float = 0.9
    session_dur:  float = 300.0

@app.post("/user/{username}/inject-test-data")
def inject_test_data(username: str, req: InjectTestDataRequest):
    """
    Inject synthetic sessions clustered around (now - offset_hours).
    Current login will fall outside the learned window → triggers OTP.
    """
    from adaptive_ids import SessionLocal, LoginEvent
    from datetime import datetime, timedelta

    now_utc     = datetime.utcnow()
    target_utc  = now_utc - timedelta(hours=req.offset_hours)
    target_hour = target_utc.hour
    target_min  = target_utc.minute
    frac_target = target_hour + target_min / 60.0

    db = SessionLocal()
    try:
        for i in range(req.num_sessions):
            jitter_min  = (i % 5 - 2) * 7
            jitter_frac = jitter_min / 60.0
            frac        = (frac_target + jitter_frac) % 24.0
            h           = int(frac)
            m           = int((frac - h) * 60)
            event_time  = now_utc - timedelta(hours=req.offset_hours, minutes=-jitter_min, days=i)
            db.add(LoginEvent(
                username=username, timestamp=event_time,
                unusual_time_access=0, failed_logins=0,
                ip_reputation_score=req.ip_rep, session_duration=req.session_dur,
                login_attempts=1, browser_type=1,
                hour_of_day=frac, day_of_week=event_time.weekday(),
            ))
        db.commit()
    finally:
        db.close()

    return {
        "message": (
            f"Injected {req.num_sessions} sessions for '{username}' "
            f"centered around {target_hour:02d}:{target_min:02d} UTC"
        ),
        "target_fractional_hour": round(frac_target, 2),
        "tip": "Login now — current time is outside the learned cluster → OTP triggered.",
    }


@app.get("/behavioral/history/{username}")
def get_behavioral_history(username: str):
    """Return all recorded behavioral sessions for a user."""
    from adaptive_ids import get_user_history, get_user_session_count
    history_events = get_user_history(username)
    history_hours  = [e["hour_of_day"] for e in history_events]
    count          = get_user_session_count(username)
    return {
        "username":      username,
        "session_count": count,
        "history":       history_hours,  # list of fractional hours
    }


# ═══════════════════════════════════════════════════════════════════════════════
# HEALTH / ROOT
# ═══════════════════════════════════════════════════════════════════════════════

@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/")
def root():
    return {
        "status":  "running",
        "version": "5.0 — Adaptive Behavioral Auth + Backend-Controlled OTP",
        "security_model": {
            "anomaly_detection":   "backend_only",
            "otp_classification":  "backend_only",
            "rate_limiting":       "backend_only",
            "client_role":         "display_only",
        },
        "config": {
            "min_sessions_to_train": MIN_SESSIONS_TO_TRAIN,
            "session_window":        N_SESSIONS,
            "std_unstable_threshold":STD_UNSTABLE_THRESHOLD,
            "tolerance_stable_h":    TOLERANCE_STABLE,
            "tolerance_unstable_h":  TOLERANCE_UNSTABLE,
            "otp_ttl_seconds":       OTP_TTL_SECONDS,
            "otp_max_attempts":      MAX_ATTEMPTS,
            "rate_limit_max":        5,
            "rate_limit_window_s":   300,
            "critical_actions":      sorted(CRITICAL_ACTIONS),
        },
        "endpoints": [
            "POST /predict",
            "POST /otp/generate",
            "POST /otp/verify",
            "GET  /otp/rate-limit/{username}",
            "GET  /user/{username}",
            "GET  /user/{username}/history",
            "POST /user/{username}/reset",
            "POST /user/{username}/inject-test-data",
            "GET  /health",
        ],
    }


# ═══════════════════════════════════════════════════════════════════════════════
if __name__ == "__main__":
    import uvicorn, socket

    def _local_ip():
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.connect(("8.8.8.8", 80))
            ip = s.getsockname()[0]
            s.close()
            return ip
        except Exception:
            return "127.0.0.1"

    ip = _local_ip()
    print("\n" + "=" * 52)
    print(f"  SecureDrive IDS v5 - http://{ip}:8002")
    print(f"  Mobile app -> connect to this IP")
    print("=" * 52 + "\n")
    uvicorn.run(app, host="0.0.0.0", port=8002)
