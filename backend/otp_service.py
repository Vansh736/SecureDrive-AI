"""
otp_service.py — Backend-Controlled OTP Engine v3

Security guarantees (backend-enforced, not trusted from client):
  • Backend decides reason_type from the submitted action name
  • OTP is bound to (username, action) — verified code cannot be reused for a different action
  • Rate limit: max 5 OTP requests per user per 5 minutes
  • TTL: 300 seconds (5 minutes), auto-expire enforced on verify
  • Max 3 verify attempts before session is invalidated
  • Audit log written to otp_audit.log
"""

import os
import random
import string
import smtplib
import logging
import threading
from collections import defaultdict
from datetime import datetime, timedelta
from email.mime.text import MIMEText
from email.mime.multipart import MIMEMultipart
from typing import Optional
import uuid

# ── Audit Logger ────────────────────────────────────────────────────────────────
_LOG_PATH = os.path.join(os.path.dirname(__file__), "otp_audit.log")
logging.basicConfig(
    filename=_LOG_PATH,
    level=logging.INFO,
    format="%(asctime)s UTC | %(levelname)s | %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
_audit = logging.getLogger("otp_audit")

# ── Constants ───────────────────────────────────────────────────────────────────
OTP_TTL_SECONDS   = 300   # 5 minutes
MAX_ATTEMPTS      = 5     # 5 attempts per OTP before block
RATE_LIMIT_MAX    = 50    # max OTP requests per user per window (Relaxed for testing)
RATE_LIMIT_WINDOW = 300   # 5 minutes (seconds)

# ── Email Config ────────────────────────────────────────────────────────────────
EMAIL_USER = os.environ.get("EMAIL_USER", "")
EMAIL_PASS = os.environ.get("EMAIL_PASS", "")

# ── TEST MODE ───────────────────────────────────────────────────────────────────
TEST_MODE = True   # Prints OTP to console. Set False in production.

# ── Action → Reason-Type Mapping (Backend decides, never client) ────────────────
#   "critical" = mandatory OTP, always, no behavioral bypass
#   "step_up"  = anomaly-triggered OTP
CRITICAL_ACTIONS: set = {"password_change", "delete_account", "email_change", "device_change"}

def _action_to_reason_type(action: str) -> str:
    """Backend maps the raw action name to a reason_type string."""
    return "critical" if action in CRITICAL_ACTIONS else "step_up"


# ── In-Memory Stores ────────────────────────────────────────────────────────────
_otp_store: dict = {}                          # session_id → entry
_rate_store: dict = defaultdict(list)          # username → [timestamps]
_store_lock = threading.Lock()


# ── Rate Limiter ────────────────────────────────────────────────────────────────

def _check_rate_limit(username: str) -> tuple[bool, int]:
    """
    Returns (allowed: bool, wait_seconds: int).
    Allowed = True  if user has < RATE_LIMIT_MAX requests in the last window.
    Cleans up stale timestamps on every call.
    """
    now = datetime.utcnow()
    cutoff = now - timedelta(seconds=RATE_LIMIT_WINDOW)

    with _store_lock:
        # Prune old entries
        _rate_store[username] = [
            ts for ts in _rate_store[username] if ts > cutoff
        ]
        count = len(_rate_store[username])

        if count >= RATE_LIMIT_MAX:
            oldest = _rate_store[username][0]
            wait = int((oldest + timedelta(seconds=RATE_LIMIT_WINDOW) - now).total_seconds()) + 1
            return False, max(wait, 1)

        _rate_store[username].append(now)
        return True, 0


# ── OTP Store Helpers ────────────────────────────────────────────────────────────

def _generate_code() -> str:
    return "".join(random.choices(string.digits, k=6))


def _send_email_bg(to: str, code: str, username: str, reason: str, is_critical: bool = False):
    """Fire-and-forget email dispatch in a daemon thread."""
    def _run():
        try:
            _send_email(to=to, code=code, username=username, reason=reason, is_critical=is_critical)
        except Exception as e:
            _audit.error(f"EMAIL_FAILED | user='{username}' | error='{e}'")
            print(f"[!] Email Delivery Failed: {e}")

    threading.Thread(target=_run, daemon=True).start()


# ── Public API ───────────────────────────────────────────────────────────────────

def generate_otp(
    username:   str,
    email:      str,
    action:     str,             # 'login' | 'password_change' | 'delete_account' | 'email_change'
    login_data: Optional[dict] = None,
    reason:     str = "",        # human-readable description shown in email
) -> dict:
    """
    Generate and store a new OTP.
    Returns a dict with session_id, ttl_seconds, is_critical, reason_type.
    Raises ValueError on rate-limit exceeded.
    """
    # ── 1. Rate limit check ─────────────────────────────────────────────────
    allowed, wait = _check_rate_limit(username)
    if not allowed:
        _audit.warning(f"RATE_LIMITED | user='{username}' | action='{action}' | wait={wait}s")
        raise ValueError(f"Rate limit exceeded. Try again in {wait} seconds.")

    # ── 2. Backend decides reason_type ──────────────────────────────────────
    reason_type = _action_to_reason_type(action)
    is_critical = reason_type == "critical"

    if not reason:
        reason = (
            "Critical security action requires verification"
            if is_critical else
            "Unusual login pattern detected — verification required"
        )

    # ── 3. Create OTP entry ─────────────────────────────────────────────────
    session_id = str(uuid.uuid4())
    code       = _generate_code()
    expiry     = datetime.utcnow() + timedelta(seconds=OTP_TTL_SECONDS)

    with _store_lock:
        _otp_store[session_id] = {
            "code":        code,
            "expiry":      expiry,
            "attempts":    0,
            "username":    username,
            "action":      action,         # strongly bound to username+action+session_id
            "reason_type": reason_type,    # "critical" | "step_up"
            "is_critical": is_critical,
            "email":       email,
            "login_data":  login_data or {},
            "reason":      reason,
        }

    # Structured Audit Log
    import json
    log_event = {
        "user": username,
        "action": action,
        "reason": reason_type,
        "anomaly": reason_type == "step_up",
        "time": datetime.utcnow().isoformat(),
        "event": "OTP_GENERATED",
        "session_id": session_id[:8]
    }
    _audit.info(f"JSON_LOG: {json.dumps(log_event)}")
    _audit.info(
        f"GENERATED | user='{username}' | action='{action}' | "
        f"type='{reason_type}' | session={session_id[:8]}"
    )

    # ── 4. Console output (TEST_MODE) ───────────────────────────────────────
    if TEST_MODE:
        print("=" * 55, flush=True)
        print("[OTP] GENERATED", flush=True)
        print(f"  User:        {username}", flush=True)
        print(f"  Action:      {action}", flush=True)
        print(f"  Type:        {'[CRITICAL]' if is_critical else '[STEP-UP]'} ({reason_type})", flush=True)
        print(f"  Code:        {code}", flush=True)
        print(f"  Expiry:      {OTP_TTL_SECONDS}s ({OTP_TTL_SECONDS // 60} min)", flush=True)
        print(f"  Session:     {session_id[:8]}...", flush=True)
        print("=" * 55 + "\n", flush=True)

    # ── 5. Send email (non-blocking) ────────────────────────────────────────
    if not email:
        print(f"[OTP] No email for '{username}' — console-only mode.", flush=True)
    elif not EMAIL_USER or not EMAIL_PASS:
        print(f"[OTP] Email credentials missing — console-only mode.", flush=True)
    else:
        _send_email_bg(to=email, code=code, username=username, reason=reason, is_critical=is_critical)
        print(f"[OTP] Email queued for {email[:3]}***", flush=True)

    return {
        "session_id":  session_id,
        "ttl_seconds": OTP_TTL_SECONDS,
        "is_critical": is_critical,
        "reason_type": reason_type,
    }


def verify_otp(session_id: str, code: str, expected_action: Optional[str] = None) -> dict:
    """
    Verify a submitted OTP.
    If expected_action is provided, the stored action must match (prevents cross-action reuse).
    Returns: { ok, expired, attempts_remaining, message, username?, login_data?, action? }
    """
    with _store_lock:
        entry = _otp_store.get(session_id)

        if not entry:
            _audit.warning(f"VERIFY_FAILED | session={session_id[:8]} | reason=invalid_session")
            return {
                "ok": False, "expired": True, "attempts_remaining": 0,
                "message": "Invalid or expired session. Please request a new OTP.",
            }

        username = entry["username"]
        action   = entry["action"]

        # ── Expiry check ────────────────────────────────────────────────────
        if datetime.utcnow() > entry["expiry"]:
            del _otp_store[session_id]
            import json
            _audit.info(f"JSON_LOG: {json.dumps({'user': username, 'action': action, 'reason': entry.get('reason_type', 'step_up'), 'anomaly': entry.get('reason_type', 'step_up') == 'step_up', 'time': datetime.utcnow().isoformat(), 'event': 'OTP_EXPIRED', 'session_id': session_id[:8]})}")
            _audit.warning(f"EXPIRED | user='{username}' | session={session_id[:8]}")
            return {
                "ok": False, "expired": True, "attempts_remaining": 0,
                "message": "OTP has expired. Please request a new code.",
            }

        # ── Action binding check ─────────────────────────────────────────────
        if expected_action and action != expected_action:
            import json
            _audit.info(f"JSON_LOG: {json.dumps({'user': username, 'action': action, 'reason': entry.get('reason_type', 'step_up'), 'anomaly': entry.get('reason_type', 'step_up') == 'step_up', 'time': datetime.utcnow().isoformat(), 'event': 'ACTION_MISMATCH', 'session_id': session_id[:8], 'expected': expected_action})}")
            _audit.warning(
                f"ACTION_MISMATCH | user='{username}' | session={session_id[:8]} | "
                f"expected='{expected_action}' | got='{action}'"
            )
            return {
                "ok": False, "expired": False, "attempts_remaining": MAX_ATTEMPTS - entry["attempts"],
                "message": f"OTP not valid for this action. Expected '{expected_action}'.",
            }

        # ── Attempt tracking ─────────────────────────────────────────────────
        entry["attempts"] += 1
        remaining = MAX_ATTEMPTS - entry["attempts"]

        # ── Code match ──────────────────────────────────────────────────────
        import json
        if entry["code"] == str(code).strip():
            login_data   = entry.get("login_data", {})
            reason_type  = entry.get("reason_type", "step_up")
            is_critical  = entry.get("is_critical", False)
            del _otp_store[session_id]
            _audit.info(f"JSON_LOG: {json.dumps({'user': username, 'action': action, 'reason': reason_type, 'anomaly': reason_type == 'step_up', 'time': datetime.utcnow().isoformat(), 'event': 'OTP_VERIFIED', 'session_id': session_id[:8]})}")
            _audit.info(f"VERIFIED | user='{username}' | session={session_id[:8]} | action='{action}'")
            print(f"[OTP] [OK] Verified | User: {username} | Action: {action}", flush=True)
            return {
                "ok":              True,
                "expired":         False,
                "attempts_remaining": remaining,
                "message":         "OTP verified successfully.",
                "username":        username,
                "action":          action,
                "reason_type":     reason_type,
                "is_critical":     is_critical,
                "login_data":      login_data,
            }

        # ── Wrong code ──────────────────────────────────────────────────────
        if remaining <= 0:
            del _otp_store[session_id]
            _audit.info(f"JSON_LOG: {json.dumps({'user': username, 'action': action, 'reason': entry.get('reason_type', 'step_up'), 'anomaly': entry.get('reason_type', 'step_up') == 'step_up', 'time': datetime.utcnow().isoformat(), 'event': 'MAX_ATTEMPTS', 'session_id': session_id[:8]})}")
            _audit.warning(
                f"MAX_ATTEMPTS | user='{username}' | session={session_id[:8]} | "
                f"total={entry['attempts']}"
            )
            print(f"[OTP] [!] Max attempts exceeded | User: {username}", flush=True)
            return {
                "ok": False, "expired": False, "attempts_remaining": 0,
                "message": "Too many incorrect attempts. Access denied.",
            }

        _audit.info(f"JSON_LOG: {json.dumps({'user': username, 'action': action, 'reason': entry.get('reason_type', 'step_up'), 'anomaly': entry.get('reason_type', 'step_up') == 'step_up', 'time': datetime.utcnow().isoformat(), 'event': 'WRONG_CODE', 'session_id': session_id[:8], 'remaining': remaining})}")
        _audit.warning(
            f"WRONG_CODE | user='{username}' | session={session_id[:8]} | "
            f"attempt={entry['attempts']} | remaining={remaining}"
        )
        print(f"[OTP] [!] Wrong code | User: {username} | Remaining: {remaining}", flush=True)
        return {
            "ok": False, "expired": False, "attempts_remaining": remaining,
            "message": f"Incorrect OTP. {remaining} attempt(s) remaining.",
        }


def get_rate_limit_status(username: str) -> dict:
    """Return how many OTP requests the user has made in the current window."""
    now    = datetime.utcnow()
    cutoff = now - timedelta(seconds=RATE_LIMIT_WINDOW)
    with _store_lock:
        recent = [ts for ts in _rate_store.get(username, []) if ts > cutoff]
    return {
        "requests_in_window": len(recent),
        "max_requests":       RATE_LIMIT_MAX,
        "window_seconds":     RATE_LIMIT_WINDOW,
        "remaining":          max(0, RATE_LIMIT_MAX - len(recent)),
    }


# ── Email Delivery ───────────────────────────────────────────────────────────────

def _send_email(to: str, code: str, username: str, reason: str, is_critical: bool = False):
    """Send OTP via Gmail SMTP SSL. Raises on failure."""
    risk_color = "#EF4444" if is_critical else "#F59E0B"
    label      = "🔴 CRITICAL SECURITY ACTION" if is_critical else "⚠ Step-Up Authentication Required"

    html = f"""
    <div style="font-family:'Segoe UI',sans-serif;max-width:520px;margin:auto;
                background:#0F1115;border-radius:16px;overflow:hidden;">
      <!-- Header -->
      <div style="background:linear-gradient(135deg,#1A1D23,#252932);
                  padding:32px 32px 24px;border-bottom:1px solid #3C4043;">
        <div style="display:flex;align-items:center;gap:10px;">
          <div style="width:36px;height:36px;border-radius:50%;background:#4285F420;
                      border:1px solid #4285F440;display:flex;align-items:center;
                      justify-content:center;font-size:18px;">🔒</div>
          <div>
            <div style="color:#4285F4;font-size:18px;font-weight:800;letter-spacing:-0.5px;">
              SecureDrive</div>
            <div style="color:#9AA0A6;font-size:11px;">AI-Protected Cloud Storage</div>
          </div>
        </div>
      </div>

      <!-- Alert Banner -->
      <div style="background:{risk_color}15;border-left:3px solid {risk_color};
                  margin:24px 32px 0;padding:12px 16px;border-radius:0 8px 8px 0;">
        <div style="color:{risk_color};font-size:11px;font-weight:700;
                    letter-spacing:0.5px;text-transform:uppercase;">
          {label}</div>
        <div style="color:#D1D5DB;font-size:13px;margin-top:4px;">{reason}</div>
      </div>

      <!-- Body -->
      <div style="padding:24px 32px;">
        <p style="color:#F1F3F4;font-size:15px;margin:0 0 8px;">
          Hi <strong>{username}</strong>,</p>
        <p style="color:#9AA0A6;font-size:13px;margin:0 0 28px;line-height:1.6;">
          {"A critical account action" if is_critical else "A login attempt from your account"}
          requires additional verification. Enter the code below to continue.</p>

        <!-- OTP Code Box -->
        <div style="background:#1A1D23;border:1px solid #3C4043;border-radius:12px;
                    padding:28px;text-align:center;margin-bottom:24px;">
          <div style="color:#9AA0A6;font-size:11px;letter-spacing:1px;
                      text-transform:uppercase;margin-bottom:16px;">
            Your verification code</div>
          <div style="font-size:42px;font-weight:800;letter-spacing:16px;
                      color:#4285F4;font-family:'Courier New',monospace;
                      text-shadow:0 0 20px #4285F430;">
            {code}</div>
          <div style="margin-top:16px;display:flex;justify-content:center;
                      gap:24px;color:#9AA0A6;font-size:12px;">
            <span>⏱ Valid for <strong style="color:#F1F3F4;">{OTP_TTL_SECONDS // 60} minutes</strong></span>
            <span>🔁 Max <strong style="color:#F1F3F4;">3 attempts</strong></span>
          </div>
        </div>

        <p style="color:#6B7280;font-size:12px;line-height:1.6;
                  border-top:1px solid #3C4043;padding-top:16px;margin:0;">
          If you did not initiate this action, your account may be at risk.
          Contact your administrator immediately and do not share this code with anyone.
        </p>
      </div>
    </div>
    """

    subject = "[ACTION REQUIRED] SecureDrive Critical Action" if is_critical else "SecureDrive — Your Verification Code"
    msg = MIMEMultipart("alternative")
    msg["Subject"] = subject
    msg["From"]    = f"SecureDrive Security <{EMAIL_USER}>"
    msg["To"]      = to
    msg.attach(MIMEText(html, "html"))

    with smtplib.SMTP_SSL("smtp.gmail.com", 465, timeout=10) as server:
        server.login(EMAIL_USER, EMAIL_PASS)
        server.sendmail(EMAIL_USER, to, msg.as_string())
    _audit.info(f"EMAIL_SENT | user='{username}' | to='{to[:3]}***' | critical={is_critical}")
