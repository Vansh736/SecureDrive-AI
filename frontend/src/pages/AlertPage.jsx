import React from 'react';
import { useNavigate } from 'react-router-dom';
import {
  ShieldAlert, AlertTriangle, ArrowLeft, Mail,
  Cpu, Brain, Clock, Globe, Monitor
} from 'lucide-react';
import { useAuth } from '../App.jsx';
import './AlertPage.css';

const BROWSER_NAMES = ['Unknown/Script', 'Chrome', 'Firefox', 'Safari', 'Edge', 'Opera'];

export default function AlertPage() {
  const navigate = useNavigate();
  const { authState, setAuthState } = useAuth();

  const now      = new Date();
  const result   = authState?.idsResult;
  const username = authState?.user?.username ?? 'Unknown';

  const handleBack = () => {
    setAuthState({ user: null, behaviorPayload: null, idsResult: null });
    navigate('/login', { replace: true });
  };

  const handleContact = () => {
    const body = [
      `Username: ${username}`,
      `Time: ${now.toLocaleString()}`,
      `Risk Level: ${result?.risk_level ?? 'Unknown'}`,
      `Trigger: ${result?.trigger_reason ?? 'Unknown'}`,
    ].join('\n');
    window.open(`mailto:admin@securedrive.io?subject=IDS%20Alert&body=${encodeURIComponent(body)}`, '_blank');
  };

  // Which layer triggered the alert?
  const rfTriggered = result?.rf_prediction === 1;
  const ifTriggered = result?.if_is_anomaly && !result?.if_needs_data;

  const riskColors = {
    Critical: '#ef4444',
    High:     '#f87171',
    Medium:   '#fb923c',
    Low:      '#34d399',
  };
  const riskColor = riskColors[result?.risk_level] ?? '#ef4444';

  return (
    <div className="al-root">
      <div className="glass al-card">

        {/* Top badge */}
        <div className="al-badge">
          <AlertTriangle size={11} />
          Intrusion Detected — {result?.risk_level ?? 'High'} Risk
        </div>

        {/* Icon */}
        <div className="al-ring">
          <ShieldAlert />
        </div>

        <h1 className="al-title">Access Denied</h1>

        <p className="al-desc">
          {result?.trigger_reason ?? 'Our AI flagged this login as suspicious. Access has been blocked.'}
        </p>

        {/* ── Detail grid ── */}
        <div className="al-grid">
          <div className="al-cell">
            <div className="al-cell-label">User</div>
            <div className="al-cell-value">{username}</div>
          </div>
          <div className="al-cell">
            <div className="al-cell-label">Time</div>
            <div className="al-cell-value">
              {now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}
            </div>
          </div>
          <div className="al-cell">
            <div className="al-cell-label">Risk Level</div>
            <div className="al-cell-value" style={{ color: riskColor }}>{result?.risk_level ?? 'High'}</div>
          </div>
          <div className="al-cell">
            <div className="al-cell-label">Confidence</div>
            <div className="al-cell-value danger">
              {result?.confidence != null ? `${(result.confidence * 100).toFixed(0)}%` : 'N/A'}
            </div>
          </div>
        </div>

        {/* ── Two-Layer breakdown ── */}
        <div className="al-layers">
          {/* Layer 1: RF */}
          <div className={`al-layer ${rfTriggered ? 'triggered' : 'clean'}`}>
            <div className="al-layer-header">
              <Cpu size={14} />
              <span>Layer 1 — Global Threat Model (RF)</span>
              <span className={`al-layer-badge ${rfTriggered ? 'bad' : 'ok'}`}>
                {rfTriggered ? 'FLAGGED' : 'CLEAN'}
              </span>
            </div>
            <div className="al-layer-detail">
              Result: {result?.rf_result ?? 'Normal Traffic'} ·
              Confidence: {result?.rf_confidence != null ? `${(result.rf_confidence * 100).toFixed(0)}%` : 'N/A'}
            </div>
          </div>

          {/* Layer 2: IF */}
          <div className={`al-layer ${ifTriggered ? 'triggered' : result?.if_needs_data ? 'learning' : 'clean'}`}>
            <div className="al-layer-header">
              <Brain size={14} />
              <span>Layer 2 — Personal Behavior AI (IF)</span>
              <span className={`al-layer-badge ${ifTriggered ? 'bad' : result?.if_needs_data ? 'info' : 'ok'}`}>
                {ifTriggered ? 'ANOMALY' : result?.if_needs_data ? 'LEARNING' : 'NORMAL'}
              </span>
            </div>
            <div className="al-layer-detail">
              {result?.if_message ?? '—'}
              {result?.if_anomaly_features?.length > 0 && (
                <div className="al-anomaly-features">
                  {result.if_anomaly_features.map((f, i) => (
                    <span key={i} className="al-feature-chip">
                      {f === 'Login Time' && <Clock size={10} />}
                      {f === 'Browser Changed' && <Monitor size={10} />}
                      {f === 'IP Reputation' && <Globe size={10} />}
                      {f}
                    </span>
                  ))}
                </div>
              )}
              {!result?.if_needs_data && (
                <span className="al-sessions">
                  ({result?.if_session_count ?? 0} sessions in profile)
                </span>
              )}
            </div>
          </div>
        </div>

        {/* Actions */}
        <div className="al-actions">
          <button className="al-btn-ghost" onClick={handleBack}>
            <ArrowLeft size={15} style={{ display: 'inline', marginRight: 5 }} />
            Try Again
          </button>
          <button className="al-btn-danger" onClick={handleContact}>
            <Mail size={15} style={{ display: 'inline', marginRight: 5 }} />
            Contact Admin
          </button>
        </div>
      </div>
    </div>
  );
}
