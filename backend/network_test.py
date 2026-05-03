import requests

url = "http://10.254.182.115:8001/predict"
payload = {
    "username": "Vansh_Test",
    "unusual_time_access": 0,
    "failed_logins": 0,
    "ip_reputation_score": 0.9,
    "session_duration": 5.0,
    "login_attempts": 1,
    "browser_type": 1,
    "local_hour": 14,
    "local_minute": 30,
    "local_day_of_week": 1
}

try:
    print(f"Testing backend at {url}...")
    response = requests.post(url, json=payload, timeout=5)
    print(f"Status Code: {response.status_code}")
    print(f"Response: {response.json()}")
    
    print("\nFetching history...")
    history_url = "http://10.254.182.115:8001/user/Vansh_Test/history"
    res_hist = requests.get(history_url, timeout=5)
    print(f"History Response: {res_hist.json()}")
    
except Exception as e:
    print(f"Error: {e}")
