# -*- coding: utf-8 -*-
# Force UTF-8 output on Windows
import sys
if sys.platform == 'win32':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
"""
test_anomaly_time.py — Dynamic Anomaly Detection Validator

This script tests the full anomaly detection pipeline with time tolerance.

Step 1: Inject fake logins far from current time
Step 2: Test that current time IS flagged as anomaly (OTP triggered)
Step 3: Clean up test data (optional)

Usage:
    python test_anomaly_time.py
    python test_anomaly_time.py --offset 8 --user testuser
    python test_anomaly_time.py --cleanup --user testuser
"""

import os
import sys
import math
import argparse
from datetime import datetime, timedelta

sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from adaptive_ids import SessionLocal, LoginEvent, score_login_anomaly, delete_user_history

# ── Config ─────────────────────────────────────────────────────────────────────
DEFAULT_USER   = "anomaly_test_user"
DEFAULT_OFFSET = 8.0    # Hours before current time to place fake logins
NUM_SESSIONS   = 20     # Sessions to inject (must be >= MIN_SESSIONS_TO_TRAIN = 5)
# ───────────────────────────────────────────────────────────────────────────────

GREEN = "\033[92m"
RED   = "\033[91m"
CYAN  = "\033[96m"
YELLOW = "\033[93m"
RESET = "\033[0m"


def inject_test_sessions(username: str, offset_hours: float, num: int = NUM_SESSIONS):
    """Inject logins clustered around (now - offset_hours)."""
    now_utc = datetime.utcnow()
    target  = now_utc - timedelta(hours=offset_hours)
    frac_target = target.hour + target.minute / 60.0

    db = SessionLocal()
    count_before = db.query(LoginEvent).filter(LoginEvent.username == username).count()
    
    for i in range(num):
        jitter_min = (i % 5 - 2) * 7   # ±14 min spread
        jitter_frac = jitter_min / 60.0
        frac = (frac_target + jitter_frac) % 24.0

        event_time = target + timedelta(days=-i, minutes=jitter_min)
        db.add(LoginEvent(
            username=username,
            timestamp=event_time,
            unusual_time_access=0,
            failed_logins=0,
            ip_reputation_score=0.9,
            session_duration=300.0,
            login_attempts=1,
            browser_type=1,
            hour_of_day=frac,
            day_of_week=event_time.weekday(),
        ))
    db.commit()

    count_after = db.query(LoginEvent).filter(LoginEvent.username == username).count()
    db.close()

    print(f"\n{CYAN}[INJECT]{RESET} Inserted {count_after - count_before} sessions for '{username}'")
    print(f"  -> Clustered around: {target.strftime('%H:%M')} UTC "
          f"({frac_target:.2f}h fractional, {offset_hours}h offset from now)")
    return frac_target


def test_current_time_anomaly(username: str):
    """Score a login right now — should be flagged as anomaly."""
    now_local = datetime.now()
    hour   = now_local.hour
    minute = now_local.minute
    frac   = hour + minute / 60.0

    print(f"\n{CYAN}[TEST]{RESET}  Scoring login at current local time: "
          f"{now_local.strftime('%H:%M')} ({frac:.2f}h fractional)")

    result = score_login_anomaly(username, {
        "local_hour":          hour,
        "local_minute":        minute,
        "local_day_of_week":   now_local.weekday(),
        "ip_reputation_score": 0.9,
        "session_duration":    300.0,
        "login_attempts":      1,
        "browser_type":        1,
        "unusual_time_access": 0,
    })

    print(f"\n  Session count : {result['session_count']}")
    print(f"  Needs more data: {result['needs_more_data']}")
    print(f"  Anomaly score : {result['anomaly_score']}")
    is_anomaly = result['is_anomaly']
    color = RED if is_anomaly else GREEN
    label = "ANOMALY ✘ (OTP would trigger)" if is_anomaly else "NORMAL ✔ (no OTP)"
    print(f"  Result        : {color}{label}{RESET}")
    print(f"  Message       : {result['message']}")
    return is_anomaly


def test_nearby_time_normal(username: str, offset_hours: float):
    """Score a login 30 min from the cluster center — should be NORMAL (within tolerance)."""
    now_utc = datetime.utcnow()
    target  = now_utc - timedelta(hours=offset_hours)
    # 30 minutes from center = 0.5h, inside ±0.75h tolerance
    nearby  = target + timedelta(minutes=30)
    frac    = nearby.hour + nearby.minute / 60.0

    print(f"\n{CYAN}[TEST]{RESET}  Scoring login 30 min from cluster center: "
          f"{nearby.strftime('%H:%M')} UTC ({frac:.2f}h fractional)")

    result = score_login_anomaly(username, {
        "local_hour":          nearby.hour,
        "local_minute":        nearby.minute,
        "local_day_of_week":   nearby.weekday(),
        "ip_reputation_score": 0.9,
        "session_duration":    300.0,
        "login_attempts":      1,
        "browser_type":        1,
        "unusual_time_access": 0,
    })

    is_anomaly = result['is_anomaly']
    color = RED if is_anomaly else GREEN
    label = "ANOMALY ✘ (unexpected — within 30min should be normal)" if is_anomaly else "NORMAL ✔ (within ±45min tolerance)"
    print(f"  Result        : {color}{label}{RESET}")
    print(f"  Anomaly score : {result['anomaly_score']}")
    return not is_anomaly  # Test passes if NOT anomaly


def cyclical_diff_demo():
    """Demonstrate cyclical time arithmetic."""
    print(f"\n{CYAN}[DEMO]{RESET}  Cyclical time difference examples:")
    def cdiff(a, b):
        d = abs(a - b)
        return 24.0 - d if d > 12.0 else d

    pairs = [
        (12.97, 13.08),   # 12:58 vs 1:05 — ~0.12h apart
        (23.9,  0.1),     # 11:54 PM vs 12:06 AM — 0.2h apart
        (9.0,   17.0),    # 9 AM vs 5 PM — 8h apart (anomaly)
        (13.0,  5.0),     # 1 PM vs 5 AM — 8h apart (anomaly)
    ]
    for a, b in pairs:
        diff = cdiff(a, b)
        flag = f"{RED}ANOMALY (> 0.75h){RESET}" if diff > 0.75 else f"{GREEN}NORMAL (< 0.75h){RESET}"
        print(f"  {a:.2f}h vs {b:.2f}h  →  diff = {diff:.2f}h  →  {flag}")


def main():
    parser = argparse.ArgumentParser(description="Dynamic anomaly detection tester")
    parser.add_argument("--user",    default=DEFAULT_USER,   help="Username to test with")
    parser.add_argument("--offset",  type=float, default=DEFAULT_OFFSET, help="Hours before now to inject fake data")
    parser.add_argument("--cleanup", action="store_true",    help="Remove test data only")
    args = parser.parse_args()

    print(f"\n{'='*60}")
    print(f"  SecureDrive — Dynamic Anomaly Detection Test")
    print(f"  User    : {args.user}")
    print(f"  Offset  : {args.offset}h before current time")
    print(f"  Now     : {datetime.now().strftime('%Y-%m-%d %H:%M:%S')} (local)")
    print(f"{'='*60}")

    if args.cleanup:
        delete_user_history(args.user)
        print(f"\n{GREEN}[CLEANUP]{RESET} Removed all test data for '{args.user}'")
        return

    # Reset any existing data first
    delete_user_history(args.user)

    # Inject far-away data
    cluster_center = inject_test_sessions(args.user, args.offset)

    # Show cyclical demo
    cyclical_diff_demo()

    # Test 1: Current time → should be ANOMALY
    print(f"\n{'─'*60}")
    print(f"{YELLOW}[TEST 1]{RESET} Current time vs learned cluster (should trigger OTP):")
    is_anomaly = test_current_time_anomaly(args.user)

    # Test 2: Nearby time → should be NORMAL
    print(f"\n{'─'*60}")
    print(f"{YELLOW}[TEST 2]{RESET} Time 30min from cluster center (should be normal):")
    nearby_ok = test_nearby_time_normal(args.user, args.offset)

    # Summary
    print(f"\n{'='*60}")
    t1 = f"{GREEN}PASS{RESET}" if is_anomaly else f"{RED}FAIL{RESET}"
    t2 = f"{GREEN}PASS{RESET}" if nearby_ok else f"{RED}FAIL{RESET}"
    print(f"  Test 1 — Current time triggers OTP : {t1}")
    print(f"  Test 2 — Nearby time is NORMAL     : {t2}")
    print(f"{'='*60}\n")

    if is_anomaly and nearby_ok:
        print(f"{GREEN}[OK]{RESET} All tests passed! Dynamic time tolerance is working correctly.")
        print(f"\n{YELLOW}Next steps:{RESET}")
        print(f"  1. Now open the mobile app and login — OTP should trigger.")
        print(f"  2. After testing, run:  python test_anomaly_time.py --cleanup --user {args.user}")
        print(f"  3. Then login normally to start building your real profile.")
    else:
        print(f"{RED}[!]{RESET} Some checks failed. Review the output above.")


if __name__ == "__main__":
    main()
