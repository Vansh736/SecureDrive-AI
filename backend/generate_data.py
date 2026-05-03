import pandas as pd
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import train_test_split
from sklearn.metrics import accuracy_score, classification_report
import joblib

def generate_synthetic_data(num_samples=10000):
    np.random.seed(42)
    data = []
    
    for _ in range(num_samples):
        # Determine base class
        # 0: Normal, 1: Suspicious, 2: Intrusion
        label_id = np.random.choice([0, 1, 2], p=[0.7, 0.2, 0.1])
        
        if label_id == 0: # Normal
            unusual_time = np.random.choice([0, 0, 0, 1])
            failed_logins = np.random.choice([0, 0, 1])
            ip_rep = np.random.randint(70, 101)
            device_trust = 1
            session_duration = np.random.randint(60, 3600)
            login_attempts = failed_logins + 1
            label = "Normal"
            
        elif label_id == 1: # Suspicious
            unusual_time = np.random.choice([0, 1, 1])
            failed_logins = np.random.randint(1, 4)
            ip_rep = np.random.randint(30, 80)
            device_trust = np.random.choice([0, 1])
            session_duration = np.random.randint(10, 1800)
            login_attempts = failed_logins + np.random.randint(1, 3)
            label = "Suspicious"
            
        else: # Intrusion
            unusual_time = 1
            failed_logins = np.random.randint(3, 15)
            ip_rep = np.random.randint(0, 40)
            device_trust = 0
            session_duration = np.random.randint(0, 300)
            login_attempts = failed_logins + np.random.randint(1, 5)
            label = "Intrusion"
            
        data.append([
            unusual_time, failed_logins, ip_rep, device_trust,
            session_duration, login_attempts, label
        ])
    
    columns = [
        'unusual_time_access', 'failed_logins', 'ip_reputation_score',
        'device_trust_score', 'session_duration', 'login_attempts', 'label'
    ]
    return pd.DataFrame(data, columns=columns)

if __name__ == "__main__":
    print("Generating synthetic dataset...")
    df = generate_synthetic_data(10000)
    
    X = df.drop('label', axis=1)
    y = df['label']
    
    # Save the reference feature format
    joblib.dump(list(X.columns), 'model_features.pkl')
    
    print("Training Random Forest model...")
    X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)
    
    rf = RandomForestClassifier(n_estimators=100, random_state=42)
    rf.fit(X_train, y_train)
    
    preds = rf.predict(X_test)
    acc = accuracy_score(y_test, preds)
    print(f"Model Accuracy: {acc * 100:.2f}%")
    print(classification_report(y_test, preds))
    
    joblib.dump(rf, 'model.pkl')
    print("Model saved as 'model.pkl'.")
