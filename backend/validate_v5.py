
import sys
import os
import time
from datetime import datetime, timedelta

# Ensure we can import from the current directory
sys.path.append(os.path.dirname(__file__))

from adaptive_ids import (
    score_login_anomaly, 
    log_login_event, 
    delete_user_history, 
    get_user_session_count,
    _cyclical_dist,
    MIN_SESSIONS_TO_TRAIN
)

def run_e2e_validation():
    test_user = "test_validator"
    
    print("="*60)
    print("STARTING E2E BEHAVIORAL CLUSTER VALIDATION")
    print("="*60)

    # 0. RESET
    delete_user_history(test_user)
    print(f"\n[INIT] Resetting history for '{test_user}'")

    # 1. PRE-LEARNING (Inject sessions at 09:00 AM)
    print(f"\n[PRE-LEARNING] Injecting {MIN_SESSIONS_TO_TRAIN} seed sessions at 09:00 AM...")
    for i in range(MIN_SESSIONS_TO_TRAIN):
        # We need a small sleep to bypass the 1-second duplicate protection in log_login_event
        log_login_event(test_user, {"local_hour": 9, "local_minute": 0})
        time.sleep(1.1) 
    
    count = get_user_session_count(test_user)
    print(f"Current session count: {count}")

    # STEP 1: INITIAL ANOMALY (11:10 AM)
    print("\n" + "-"*40)
    print("STEP 1: Initial Anomaly (11:10 AM)")
    print("-"*40)
    s1 = score_login_anomaly(test_user, {"local_hour": 11, "local_minute": 10})
    print(f"Result: require_otp={s1['is_anomaly']}")
    print(f"Reason: {s1['message']}")
    print(f"minDiff: {s1['time_min_dist']}h | tolerance: {s1['tolerance_used']}h")

    # STEP 2: OTP VERIFICATION (Simulate)
    print("\n" + "-"*40)
    print("STEP 2: OTP Verification & Learning")
    print("-"*40)
    print("Action: Simulating successful OTP verification for 11:10 AM login...")
    time.sleep(1.1)
    log_login_event(test_user, {"local_hour": 11, "local_minute": 10})
    print(f"New session count: {get_user_session_count(test_user)}")

    # STEP 3: NEXT-DAY SAME-TIME (11:05 AM)
    print("\n" + "-"*40)
    print("STEP 3: Next-Day Same-Time (11:05 AM)")
    print("-"*40)
    s3 = score_login_anomaly(test_user, {"local_hour": 11, "local_minute": 5})
    print(f"Result: require_otp={s3['is_anomaly']}")
    print(f"Reason: {s3['message']}")
    print(f"minDiff: {s3['time_min_dist']}h | tolerance: {s3['tolerance_used']}h")

    # STEP 4: NEARBY CLUSTER (11:20 AM)
    print("\n" + "-"*40)
    print("STEP 4: Nearby Cluster (11:20 AM)")
    print("-"*40)
    s4 = score_login_anomaly(test_user, {"local_hour": 11, "local_minute": 20})
    print(f"Result: require_otp={s4['is_anomaly']}")
    print(f"Reason: {s4['message']}")
    print(f"minDiff: {s4['time_min_dist']}h | tolerance: {s4['tolerance_used']}h")

    # STEP 5: FAR-AWAY CLUSTER (06:00 PM)
    print("\n" + "-"*40)
    print("STEP 5: Far-Away Cluster (18:00 / 06:00 PM)")
    print("-"*40)
    s5 = score_login_anomaly(test_user, {"local_hour": 18, "local_minute": 0})
    print(f"Result: require_otp={s5['is_anomaly']}")
    print(f"Reason: {s5['message']}")
    print(f"minDiff: {s5['time_min_dist']}h | tolerance: {s5['tolerance_used']}h")

    # ADDITIONAL: MIDNIGHT BOUNDARY TEST (11:55 PM vs 12:05 AM)
    print("\n" + "-"*40)
    print("ADDITIONAL: Midnight Boundary Cyclical Test")
    print("-"*40)
    t1 = 23.916 # 23:55
    t2 = 0.083  # 00:05
    dist = _cyclical_dist(t1, t2)
    print(f"Time A: 23:55 (23.916h)")
    print(f"Time B: 00:05 (0.083h)")
    print(f"Calculated Cyclical Distance: {dist*60:.2f} minutes")
    
    print("\n" + "="*60)
    print("VALIDATION COMPLETE")
    print("="*60)

if __name__ == "__main__":
    run_e2e_validation()
