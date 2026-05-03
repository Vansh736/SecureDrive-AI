from fastapi.testclient import TestClient
from main import app

client = TestClient(app)

def test_prediction():
    response = client.post(
        "/predict",
        json={
            "unusual_time_access": 0,
            "failed_logins": 0,
            "ip_reputation_score": 90,
            "device_trust_score": 1,
            "session_duration": 120,
            "login_attempts": 1
        }
    )
    print("Normal test payload result:", response.json())
    
    response = client.post(
        "/predict",
        json={
            "unusual_time_access": 1,
            "failed_logins": 5,
            "ip_reputation_score": 10,
            "device_trust_score": 0,
            "session_duration": 10,
            "login_attempts": 6
        }
    )
    print("Intrusion test payload result:", response.json())

if __name__ == "__main__":
    test_prediction()
