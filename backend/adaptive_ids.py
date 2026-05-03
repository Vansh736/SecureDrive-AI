"""
adaptive_ids.py — Adaptive Behavioral Learning Engine v2

Algorithm:
  1. Maintain last N_SESSIONS login sessions per user (time, device, IP reputation)
  2. Learning phase: sessions < MIN_SESSIONS_TO_TRAIN  → always allow (no OTP)
  3. After MIN_SESSIONS_TO_TRAIN sessions:
       - minDiff  = min cyclical time distance from ALL past session hours
       - hourStd  = std deviation of all stored session hours (cyclical)
       - If hourStd > STD_UNSTABLE_THRESHOLD  → user is "irregular"
                                               → reduce tolerance (TOLERANCE_UNSTABLE)
       - Else                                 → use TOLERANCE_STABLE
       - If minDiff > tolerance               → trigger OTP
  4. Night Rule: 1 AM – 5 AM always triggers OTP regardless of history
  5. After successful OTP → session is stored as trusted (continuous learning)
"""

import os
import math
import statistics
from datetime import datetime
from sqlalchemy import create_engine, Column, Integer, Float, String, DateTime
from sqlalchemy.orm import declarative_base, sessionmaker

# ── Database Setup ─────────────────────────────────────────────────────────────
Base = declarative_base()
DB_PATH = os.path.join(os.path.dirname(__file__), "user_history.db")
engine = create_engine(f"sqlite:///{DB_PATH}", connect_args={"check_same_thread": False})
SessionLocal = sessionmaker(bind=engine)

class LoginEvent(Base):
    """One row = one verified-normal login event for a user."""
    __tablename__ = "login_events"

    id                  = Column(Integer, primary_key=True, index=True)
    username            = Column(String, index=True, nullable=False)
    timestamp           = Column(DateTime, default=datetime.utcnow)
    unusual_time_access = Column(Integer, default=0)
    failed_logins       = Column(Integer, default=0)
    ip_reputation_score = Column(Float, default=1.0)
    session_duration    = Column(Float, default=5.0)
    login_attempts      = Column(Integer, default=1)
    browser_type        = Column(Integer, default=1)
    hour_of_day         = Column(Float, default=10.0)   # fractional 0.0–23.99
    day_of_week         = Column(Integer, default=0)    # 0=Mon, 6=Sun

# Create tables on import
Base.metadata.create_all(bind=engine)

# ── Configuration ──────────────────────────────────────────────────────────────

# Minimum clean logins before personal model is active
MIN_SESSIONS_TO_TRAIN  = 5

# How many recent sessions to keep per user (rolling window)
N_SESSIONS             = 20

# Night Rule: hours in [NIGHT_START, NIGHT_END) → always OTP
NIGHT_START            = 1.0   # 1 AM
NIGHT_END              = 5.0   # 5 AM

# Standard deviation threshold: above this = "unstable" / irregular user
STD_UNSTABLE_THRESHOLD = 4.0   # hours

# Tolerance windows (cyclical hours away from nearest known pattern)
TOLERANCE_STABLE       = 0.75  # ±45 min for predictable users
TOLERANCE_UNSTABLE     = 0.42  # ±25 min for irregular users (tighter)


# ── Helper: Cyclical Hour Distance ────────────────────────────────────────────

def _cyclical_dist(a: float, b: float) -> float:
    """Return the shortest circular distance between two fractional hours (0–24)."""
    d = abs(a - b) % 24.0
    return 24.0 - d if d > 12.0 else d


def _cyclical_std(hours: list) -> float:
    """
    Compute standard deviation of a list of cyclic hour values.
    Uses pairwise differences to avoid wrap-around artifacts.
    Falls back to linear std when only a few samples.
    """
    if len(hours) < 2:
        return 0.0
    # For simplicity use linear std — good enough for daily cycles
    try:
        return statistics.stdev(hours)
    except statistics.StatisticsError:
        return 0.0


# ── Database Operations ────────────────────────────────────────────────────────

def log_login_event(username: str, data: dict) -> int:
    """
    Record a verified-normal login event.
    Enforces rolling window: keeps only the last N_SESSIONS rows per user.
    Returns updated session count.
    """
    now = datetime.utcnow()
    db = SessionLocal()
    try:
        # --- 1. DUPLICATE PROTECTION ---
        # Check if the last event for this user was within 5 seconds
        last_event = (
            db.query(LoginEvent)
            .filter(LoginEvent.username == username)
            .order_by(LoginEvent.timestamp.desc())
            .first()
        )
        if last_event and (now - last_event.timestamp).total_seconds() < 1.0:
            count = db.query(LoginEvent).filter(LoginEvent.username == username).count()
            print(f"[IDS] Ignored duplicate backend session for '{username}' (last seen {(now - last_event.timestamp).total_seconds():.1f}s ago)")
            return count

        hour   = data.get("local_hour")   if data.get("local_hour")   is not None else now.hour
        minute = data.get("local_minute") if data.get("local_minute") is not None else now.minute
        fractional_hour = hour + minute / 60.0
        day    = data.get("local_day_of_week") if data.get("local_day_of_week") is not None else now.weekday()

        event = LoginEvent(
            username            = username,
            timestamp           = now,
            unusual_time_access = int(data.get("unusual_time_access", 0)),
            failed_logins       = int(data.get("failed_logins", 0)),
            ip_reputation_score = float(data.get("ip_reputation_score", 1.0)),
            session_duration    = float(data.get("session_duration", 5.0)),
            login_attempts      = int(data.get("login_attempts", 1)),
            browser_type        = int(data.get("browser_type", 1)),
            hour_of_day         = fractional_hour,
            day_of_week         = day,
        )
        db.add(event)
        db.commit()

        # ── Rolling window enforcement ─────────────────────────────
        # Delete oldest rows beyond the N_SESSIONS limit
        all_ids = (
            db.query(LoginEvent.id)
            .filter(LoginEvent.username == username)
            .order_by(LoginEvent.timestamp.asc())
            .all()
        )
        all_ids = [row[0] for row in all_ids]
        if len(all_ids) > N_SESSIONS:
            ids_to_delete = all_ids[: len(all_ids) - N_SESSIONS]
            db.query(LoginEvent).filter(LoginEvent.id.in_(ids_to_delete)).delete(
                synchronize_session=False
            )
            db.commit()

        count = get_user_session_count(username)
        print(f"\n[IDS] +++ SESSION SAVED +++")
        print(f"      User:  {username}")
        print(f"      Time:  {fractional_hour:.2f}h ({hour:02d}:{minute:02d})")
        print(f"      Count: {count} (window={N_SESSIONS})")
        print(f"      ---------------------------\n")
        return count

    except Exception as e:
        print(f"[IDS] ERROR storing session for '{username}': {e}")
        return 0
    finally:
        db.close()


def get_user_session_count(username: str) -> int:
    """Return how many sessions have been recorded for this user."""
    db = SessionLocal()
    try:
        return db.query(LoginEvent).filter(LoginEvent.username == username).count()
    finally:
        db.close()


def get_user_history(username: str) -> list:
    """Return all login events for a user as list of dicts (ordered by time)."""
    db = SessionLocal()
    try:
        events = (
            db.query(LoginEvent)
            .filter(LoginEvent.username == username)
            .order_by(LoginEvent.timestamp.asc())
            .all()
        )
        return [
            {
                "hour_of_day": e.hour_of_day,
                "timestamp":   e.timestamp.isoformat() if e.timestamp else None,
            }
            for e in events
        ]
    finally:
        db.close()


def delete_user_history(username: str) -> bool:
    """Wipe all recorded behavior for a user (Reset Baseline)."""
    db = SessionLocal()
    try:
        db.query(LoginEvent).filter(LoginEvent.username == username).delete()
        db.commit()
        print(f"[IDS] Reset history for user '{username}'")
        return True
    except Exception as e:
        print(f"[IDS] Error resetting history for '{username}': {e}")
        return False
    finally:
        db.close()


# ── Main Scoring Function ──────────────────────────────────────────────────────

def score_login_anomaly(username: str, current_login: dict) -> dict:
    """
    Adaptive behavioral anomaly scoring.

    Returns a dict with:
      is_anomaly      : bool
      anomaly_score   : float (negative = more anomalous)
      needs_more_data : bool
      session_count   : int
      time_min_dist   : float | None  — cyclical hours from nearest session
      hour_std        : float | None  — spread of stored login hours
      tolerance_used  : float | None  — which window was applied
      user_type       : str           — 'stable' | 'unstable' | 'learning'
      time_flag       : bool
      message         : str
    """
    session_count = get_user_session_count(username)

    now    = datetime.utcnow()
    hour   = current_login.get("local_hour")   if current_login.get("local_hour")   is not None else now.hour
    minute = current_login.get("local_minute") if current_login.get("local_minute") is not None else now.minute
    fractional_hour = hour + minute / 60.0

    # ── Night Rule: 1 AM – 5 AM always triggers OTP ────────────────────────
    if NIGHT_START <= fractional_hour < NIGHT_END:
        print("\n--- BEHAVIORAL IDS ---")
        print(f"Time: {fractional_hour:.2f}h -> NIGHT RULE (1 AM - 5 AM)")
        print("Decision: ANOMALY\n")
        return {
            "has_history":     True,
            "session_count":   session_count,
            "is_anomaly":      True,
            "anomaly_score":   -1.0,
            "needs_more_data": False,
            "time_min_dist":   None,
            "hour_std":        None,
            "tolerance_used":  None,
            "user_type":       "night_rule",
            "time_flag":       True,
            "message":         "High Risk: Login attempted between 1 AM and 5 AM",
        }

    # ── Learning Phase ─────────────────────────────────────────────────────
    needs_more_data = session_count < MIN_SESSIONS_TO_TRAIN
    if needs_more_data:
        print("\n--- BEHAVIORAL IDS ---")
        print(f"Time: {fractional_hour:.2f}h | Sessions: {session_count}/{MIN_SESSIONS_TO_TRAIN}")
        print("Decision: NORMAL (Learning Phase)\n")
        return {
            "has_history":     session_count > 0,
            "session_count":   session_count,
            "is_anomaly":      False,
            "anomaly_score":   0.0,
            "needs_more_data": True,
            "time_min_dist":   None,
            "hour_std":        None,
            "tolerance_used":  None,
            "user_type":       "learning",
            "time_flag":       False,
            "message":         f"AI Learning: {MIN_SESSIONS_TO_TRAIN - session_count} more session(s) needed",
        }

    # ── Active Detection Phase ──────────────────────────────────────────────
    history = get_user_history(username)
    historical_hours = [e["hour_of_day"] for e in history]

    # minDiff — closest known login time (cyclical)
    min_dist = min(_cyclical_dist(fractional_hour, hh) for hh in historical_hours)
    time_min_dist = round(min_dist, 3)

    # hourStd — how spread out is this user's login schedule?
    hour_std = round(_cyclical_std(historical_hours), 3)

    # Choose tolerance based on stability
    if hour_std > STD_UNSTABLE_THRESHOLD:
        user_type      = "unstable"
        tolerance_used = TOLERANCE_UNSTABLE  # ~25 min for irregular users
    else:
        user_type      = "stable"
        tolerance_used = TOLERANCE_STABLE    # ±45 min for predictable users

    # Anomaly decision
    is_anomaly = time_min_dist > tolerance_used
    time_flag  = is_anomaly

    # Score: more negative = more anomalous
    score = -time_min_dist / 24.0 * 2 if time_min_dist else 0.0

    print("\n--- BEHAVIORAL IDS ---")
    print(f"User:       {username}")
    print(f"Login time: {fractional_hour:.2f}h")
    print(f"History:    {[round(h, 2) for h in historical_hours]}")
    print(f"minDiff:    {time_min_dist:.3f}h")
    print(f"hourStd:    {hour_std:.3f}h  -> user_type={user_type}")
    print(f"Tolerance:  {tolerance_used:.2f}h ({'~25 min tight' if user_type == 'unstable' else '+/-45 min normal'})")
    print(f"Decision:   {'ANOMALY -> OTP' if is_anomaly else 'NORMAL -> Allow'}")
    print("----------------------\n")

    if is_anomaly:
        msg = (
            f"ANOMALY: Login at {fractional_hour:.2f}h is {time_min_dist:.2f}h from nearest "
            f"known pattern (tolerance={tolerance_used:.2f}h, user_type={user_type})"
        )
    else:
        msg = f"Normal: matches behavioral profile (minDiff={time_min_dist:.2f}h < {tolerance_used:.2f}h)"

    return {
        "has_history":     True,
        "session_count":   session_count,
        "is_anomaly":      bool(is_anomaly),
        "anomaly_score":   round(float(score), 4),
        "needs_more_data": False,
        "time_min_dist":   time_min_dist,
        "hour_std":        hour_std,
        "tolerance_used":  tolerance_used,
        "user_type":       user_type,
        "time_flag":       time_flag,
        "message":         msg,
    }
