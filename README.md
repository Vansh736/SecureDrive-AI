# SecureDrive — Adaptive Behavioral Authentication System

> **AI-powered mobile security system** with deterministic behavioral anomaly detection, step-up OTP authentication, and adaptive learning — built with Flutter + FastAPI.

---

## ✨ Features

| Feature | Description |
|---------|-------------|
| 🧠 **Adaptive Behavioral IDS** | Learns your personal login-time patterns (hour, minute, day) over 5 sessions |
| 🕐 **Time-Based Anomaly Detection** | Flags logins outside your ±45-min behavioral window |
| 🌙 **Night Rule** | Logins between 1 AM–5 AM always trigger OTP regardless of history |
| 📧 **Step-Up OTP Authentication** | 6-digit OTP sent via email when anomaly is detected |
| 🔐 **Critical Action OTP** | Password change, email change, and account deletion always require OTP |
| 🌲 **Dual-Layer IDS** | Global Random Forest model + per-user Adaptive Behavioral Engine |
| 📱 **Mobile-First Design** | Flutter app with in-app server configuration (no hardcoded IPs) |
| ⏱ **Test Offset Mode** | Simulate future login times instantly for fast behavioral testing |

---

## 🏗 Tech Stack

| Layer | Technology |
|-------|-----------|
| Mobile App | Flutter (Dart) |
| Backend API | FastAPI (Python) |
| Behavioral DB | SQLite via SQLAlchemy |
| ML Model | Scikit-learn Random Forest |
| OTP Delivery | Gmail SMTP (App Password) |
| Auth | Firebase Authentication |
| File Storage | Firebase Cloud Storage |

---

## 📁 Project Structure

```
ids_project/
├── backend/              # FastAPI backend (IDS + OTP engine)
│   ├── main.py           # API endpoints (/predict, /otp/generate, /otp/verify)
│   ├── adaptive_ids.py   # Behavioral learning engine
│   ├── otp_service.py    # OTP generation, verification, rate limiting
│   ├── model.pkl         # Pre-trained Random Forest model
│   ├── requirements.txt
│   └── .env.example      # Template for secrets
└── mobile_app/           # Flutter mobile application
    ├── lib/
    │   ├── screens/      # Login, OTP, Dashboard, Profile, Security Check
    │   ├── services/     # ApiService, BehavioralService, AuthService
    │   └── models/       # PredictionResult model
    └── pubspec.yaml
```

---

## 🚀 Running Locally

### 1. Backend

```bash
cd backend

# Install dependencies
pip install -r requirements.txt

# Configure secrets
cp .env.example .env
# Edit .env and fill in your Gmail credentials

# Start server
python main.py
# → Running at http://0.0.0.0:8002
```

> **Note:** The server will print your local IP address on startup. Use that IP in the Flutter app.

### 2. Flutter App

```bash
cd mobile_app

# Install packages
flutter pub get

# Run on device
flutter run
```

**First time setup:**
1. Open the app and tap the ⚙️ gear icon on the login screen
2. Enter your PC's local IP address (shown in backend terminal)
3. The app will verify connection and show "Backend Online"

---

## 🧪 Testing Behavioral Learning

Use the **Test Offset Mode** (⚙️ settings → "Test Time Offset" slider):

| Step | Offset | Expected Result |
|------|--------|-----------------|
| Login 1–5 | `+0 to +4 min` | Normal (Learning Phase) |
| Login 6 | `+60 min` | 🚨 OTP Required (Anomaly) |
| Login 7 | `+61 min` | ✅ No OTP (Adapted) |

> Run all 7 logins in minutes instead of hours!

---

## 🔐 Security Design

- **Backend is sole authority** — OTP decisions are never made client-side
- **Action binding** — OTP codes are bound to a specific action and cannot be reused
- **Rate limiting** — Max OTP requests enforced server-side
- **Rolling window** — Only last 20 sessions are used for behavioral profiling
- **No secrets in code** — All credentials via `.env` (excluded from git)

---

## ⚙️ Environment Variables

Create a `.env` file in `backend/` (use `.env.example` as template):

```env
EMAIL_USER=your-gmail@gmail.com
EMAIL_PASS=your-16-char-app-password
```

Generate an App Password at: `myaccount.google.com → Security → 2-Step Verification → App Passwords`

---

## 📜 License

MIT License — feel free to use and modify for educational purposes.
