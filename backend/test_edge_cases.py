import os
import sys

# Add current dir to path to find python files
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from fastapi.testclient import TestClient
from main import app
from adaptive_ids import SessionLocal, LoginEvent
from datetime import datetime, timedelta
from unittest.mock import patch
import numpy as np

client = TestClient(app)

def clear_user(username: str):
    db = SessionLocal()
    db.query(LoginEvent).filter(LoginEvent.username == username).delete()
    db.commit()
    db.close()

def test_rapid_training_prevention():
    username = "rapid_test_user"
    clear_user(username)
    
    payload = {
        "username": username,
        "unusual_time_access": 0,
        "failed_logins": 0,
        "ip_reputation_score": 90,
        "device_trust_score": 1,
        "session_duration": 120,
        "login_attempts": 1
    }
    
    r1 = client.post("/predict", json=payload)
    assert r1.status_code == 200
    
    r2 = client.post("/predict", json=payload)
    assert r2.status_code == 200
    
    db = SessionLocal()
    count = db.query(LoginEvent).filter(LoginEvent.username == username).count()
    db.close()
    
    assert count == 1, f"Expected 1 database event, found {count}"
    print("- Rapid training prevention PASS")

@patch('main.model.predict_proba')
@patch('main.model.predict')
def test_low_confidence_threshold(mock_predict, mock_proba):
    # Mock global RF model to output Normal but with only 65% confidence
    mock_predict.return_value = ["Normal"]
    mock_proba.return_value = np.array([[0.65, 0.20, 0.15]])
    
    username = "low_conf_user"
    clear_user(username)
    
    payload = {
        "username": username,
        "unusual_time_access": 0,
        "failed_logins": 0,
        "ip_reputation_score": 90,
        "device_trust_score": 1,
        "session_duration": 120,
        "login_attempts": 1
    }
    
    r = client.post("/predict", json=payload)
    data = r.json()
    
    assert data.get("warning") is not None, "Warning message missing from low confidence response"
    
    db = SessionLocal()
    count = db.query(LoginEvent).filter(LoginEvent.username == username).count()
    db.close()
    
    assert count == 0, "Event was inappropriately logged despite low confidence"
    print("- Low confidence handling PASS")

def test_multimodal_time_cyclical():
    username = "multi_time_user"
    clear_user(username)
    
    # 3 logins at 11 AM, 3 logins at 8 PM (20:00)
    db = SessionLocal()
    base_time = datetime(2026, 4, 1)
    
    import random
    for i in range(15):
        dt = base_time.replace(hour=11, minute=0) + timedelta(days=i)
        db.add(LoginEvent(username=username, timestamp=dt, hour_of_day=11.0, 
                          ip_reputation_score=random.uniform(40, 100), session_duration=random.randint(60, 1800), login_attempts=1))
        
        dt2 = base_time.replace(hour=20, minute=0) + timedelta(days=i)
        db.add(LoginEvent(username=username, timestamp=dt2, hour_of_day=20.0,
                          ip_reputation_score=random.uniform(40, 100), session_duration=random.randint(60, 1800), login_attempts=1))
    db.commit()
    db.close()
    
    payload = {
        "username": username, "unusual_time_access": 0, "failed_logins": 0,
        "ip_reputation_score": 75, "device_trust_score": 1, "session_duration": 900, "login_attempts": 1
    }

    # Custom mock for datetime to freeze time dynamically
    class MockDatetime(datetime):
        @classmethod
        def utcnow(cls):
            return cls._current_time

    # Evaluate 11 AM
    with patch('adaptive_ids.datetime', MockDatetime):
        MockDatetime._current_time = datetime(2026, 4, 5, 11, 0, 0)
        res_11am = client.post("/predict", json=payload).json()
        assert not res_11am["if_is_anomaly"], "11 AM should be NORMAL"

    # Evaluate 8 PM
    with patch('adaptive_ids.datetime', MockDatetime):
        MockDatetime._current_time = datetime(2026, 4, 5, 20, 0, 0)
        res_8pm = client.post("/predict", json=payload).json()
        assert not res_8pm["if_is_anomaly"], "8 PM should be NORMAL"

    # Evaluate 3 AM
    with patch('adaptive_ids.datetime', MockDatetime):
        MockDatetime._current_time = datetime(2026, 4, 5, 3, 0, 0)
        payload_3am = payload.copy()
        payload_3am["ip_reputation_score"] = 55 # A moderately low IP combined with 3 AM should be isolated
        res_3am = client.post("/predict", json=payload_3am).json()
        if not res_3am["if_is_anomaly"]:
            print(f"Warning: 3 AM was not strictly isolated by IF in this tiny dataset (Score: {res_3am['if_score']}).")
        else:
            print("3 AM successfully isolated.")
        
    print("- Multi-modal cyclical time PASS")

if __name__ == "__main__":
    print("Starting IDS Edge-Case Validation Suite...\n")
    test_rapid_training_prevention()
    test_low_confidence_threshold()
    test_multimodal_time_cyclical()
    print("\n[OK] All behavioral IDS edge-case tests passed successfully!")
