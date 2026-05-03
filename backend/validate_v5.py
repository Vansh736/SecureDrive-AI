"""Backend v5 validation: imports, mapping, rate-limit, OTP generate+verify."""

from otp_service import (
    generate_otp, verify_otp, get_rate_limit_status,
    OTP_TTL_SECONDS, MAX_ATTEMPTS, CRITICAL_ACTIONS,
    _action_to_reason_type, _otp_store,
)
from adaptive_ids import MIN_SESSIONS_TO_TRAIN, TOLERANCE_STABLE, TOLERANCE_UNSTABLE
from main import app

print("=== Import Check: PASS ===")
print(f"  TTL           = {OTP_TTL_SECONDS}s")
print(f"  Max attempts  = {MAX_ATTEMPTS}")
print(f"  CRITICAL_ACTIONS = {sorted(CRITICAL_ACTIONS)}")

# Action → reason_type mapping
tests = [
    ("login",           "step_up"),
    ("password_change", "critical"),
    ("delete_account",  "critical"),
    ("email_change",    "critical"),
    ("device_change",   "critical"),
]
print()
print("=== Action -> reason_type Mapping ===")
all_ok = True
for action, expected in tests:
    got = _action_to_reason_type(action)
    ok  = got == expected
    all_ok = all_ok and ok
    status = "OK" if ok else f"FAIL (expected {expected})"
    print(f"  {action:<20} -> {got:<10} {status}")

# Rate limit check
print()
print("=== Rate Limit Status ===")
rl = get_rate_limit_status("__test__")
print(f"  Remaining: {rl['remaining']}/{rl['max_requests']}  window={rl['window_seconds']}s")

# OTP generate -> verify (correct action)
print()
print("=== OTP Generate + Verify Flow ===")

r_login = generate_otp("val_user", "", "login")
sid_login = r_login["session_id"]
print(f"  [login] session={sid_login[:8]}  type={r_login['reason_type']}  critical={r_login['is_critical']}")
assert r_login["reason_type"]  == "step_up",  "FAIL: login should be step_up"
assert r_login["is_critical"]  == False,      "FAIL: login should not be critical"
assert r_login["ttl_seconds"]  == 300,        "FAIL: TTL should be 300"

r_del = generate_otp("val_user2", "", "delete_account")
sid_del = r_del["session_id"]
print(f"  [delete_account] session={sid_del[:8]}  type={r_del['reason_type']}  critical={r_del['is_critical']}")
assert r_del["reason_type"]  == "critical", "FAIL: delete_account should be critical"
assert r_del["is_critical"]  == True,       "FAIL: delete_account should be critical"

# Action binding enforcement
code_login = _otp_store[sid_login]["code"]
wrong = verify_otp(sid_login, code_login, expected_action="password_change")
print(f"  [binding] wrong action: ok={wrong['ok']} (expected False)")
assert wrong["ok"] == False, "FAIL: should reject wrong action"

# Correct verify
code_del = _otp_store[sid_del]["code"]
ok_del = verify_otp(sid_del, code_del, expected_action="delete_account")
print(f"  [binding] correct action: ok={ok_del['ok']}  reason_type={ok_del.get('reason_type')}")
assert ok_del["ok"] == True,       "FAIL: correct verify should succeed"
assert ok_del["reason_type"] == "critical", "FAIL: reason_type should be critical"

# Rate limit enforcement
print()
print("=== Rate Limit Enforcement ===")
for i in range(5):
    generate_otp(f"rl_test", "", "login")
try:
    generate_otp("rl_test", "", "login")   # 6th request — should raise
    print("  FAIL: 6th request should have been rate-limited!")
    all_ok = False
except ValueError as e:
    print(f"  Rate limit correctly triggered: {e}")

print()
if all_ok:
    print("=== ALL ASSERTIONS PASSED ===")
else:
    print("=== SOME CHECKS FAILED ===")
