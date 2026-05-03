import React, { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  HardDrive, Lock, User, Eye, EyeOff,
  Shield, Upload, Star, ShieldCheck, AlertCircle, Info
} from 'lucide-react';
import { useAuth } from '../App.jsx';
import { buildBehaviorPayload } from '../api.js';
import './LoginPage.css';

let sessionAttempts = 0;
let sessionFails = 0;

export default function LoginPage() {
  const navigate = useNavigate();
  const { setAuthState } = useAuth();

  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [showPwd, setShowPwd] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError('');

    if (!username.trim() || !password.trim()) {
      setError('Please enter both username and password.');
      return;
    }

    sessionAttempts++;

    // Minimum credential length check (demo validation)
    if (username.trim().length < 3 || password.length < 4) {
      sessionFails++;
      setError('Invalid username or password.');
      return;
    }

    setLoading(true);

    try {
      // buildBehaviorPayload is async — it performs a real IP reputation lookup
      const payload = await buildBehaviorPayload({
        loginAttempts: sessionAttempts,
        failedLogins: sessionFails,
        username: username.trim(),
      });

      setAuthState({ user: { username: username.trim() }, behaviorPayload: payload, idsResult: null });
      navigate('/security-check');
    } catch (err) {
      console.error('Failed to build payload:', err);
      // Fail-safe: navigate anyway with a basic payload
      setAuthState({
        user: { username: username.trim() },
        behaviorPayload: {
          network_packet_size: 500, protocol_type: 1, login_attempts: sessionAttempts,
          session_duration: 2, encryption_used: 1, ip_reputation_score: 0.85,
          failed_logins: sessionFails, browser_type: 1, unusual_time_access: 0,
        },
        idsResult: null,
      });
      navigate('/security-check');
    }
  };

  return (
    <div className="lp-root">
      {/* Header / Logo */}
      <div className="lp-header">
        <div className="lp-logo-icon">
          <HardDrive />
        </div>
        <div className="lp-logo-name">SecureDrive</div>
        <p className="lp-tagline">AI-powered secure cloud storage with real-time intrusion detection.</p>
      </div>

      {/* Form card */}
      <div className="glass lp-card">
        <h2>Welcome back</h2>
        <p className="sub">Sign in to access your files</p>

        <form onSubmit={handleSubmit} noValidate>
          {/* Username */}
          <div className="fgroup">
            <label className="flabel" htmlFor="username">Username</label>
            <div className="finput-wrap">
              <input
                id="username"
                type="text"
                className="finput"
                placeholder="Enter your username"
                value={username}
                autoComplete="username"
                autoCapitalize="none"
                onChange={(e) => setUsername(e.target.value)}
                disabled={loading}
              />
              <span className="finput-icon"><User size={17} /></span>
            </div>
          </div>

          {/* Password */}
          <div className="fgroup">
            <label className="flabel" htmlFor="password">Password</label>
            <div className="finput-wrap">
              <input
                id="password"
                type={showPwd ? 'text' : 'password'}
                className="finput"
                placeholder="Enter your password"
                value={password}
                autoComplete="current-password"
                onChange={(e) => setPassword(e.target.value)}
                disabled={loading}
              />
              <span className="finput-icon"><Lock size={17} /></span>
              <button
                type="button"
                className="eye-btn"
                onClick={() => setShowPwd(!showPwd)}
                aria-label={showPwd ? 'Hide password' : 'Show password'}
              >
                {showPwd ? <EyeOff size={17} /> : <Eye size={17} />}
              </button>
            </div>
            {error && (
              <p className="ferror">
                <AlertCircle size={13} /> {error}
              </p>
            )}
          </div>

          <button type="submit" className="login-btn" disabled={loading}>
            {loading
              ? <><div className="spinner" /> Redirecting…</>
              : <><Shield size={16} /> Sign In Securely</>
            }
          </button>
        </form>

        <div className="secure-badge">
          <ShieldCheck size={14} />
          Protected by AI Intrusion Detection System
        </div>

        {/* Demo hint */}
        <div style={{
          marginTop: 14,
          padding: '10px 14px',
          background: 'rgba(251,146,60,0.08)',
          border: '1px solid rgba(251,146,60,0.22)',
          borderRadius: 'var(--radius-md)',
          display: 'flex', gap: 8, alignItems: 'flex-start',
          fontSize: '0.76rem', color: '#fb923c', lineHeight: 1.55
        }}>
          <Info size={13} style={{ flexShrink: 0, marginTop: 1 }} />
          <span>
            <strong>Test the IDS alert:</strong> Enter username <code style={{ background: 'rgba(0,0,0,0.3)', padding: '1px 5px', borderRadius: 3 }}>attacker</code> or <code style={{ background: 'rgba(0,0,0,0.3)', padding: '1px 5px', borderRadius: 3 }}>hacker</code>, or fail login 3+ times.
          </span>
        </div>
      </div>

      {/* Feature pills */}
      <div className="lp-features">
        <div className="lp-feat-pill"><Shield /> IDS-Protected</div>
        <div className="lp-feat-pill"><Upload /> Easy Upload</div>
        <div className="lp-feat-pill"><Star /> Starred Files</div>
      </div>
    </div>
  );
}
