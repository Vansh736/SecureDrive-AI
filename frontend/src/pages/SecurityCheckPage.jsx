import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ShieldCheck } from 'lucide-react';
import { useAuth } from '../App.jsx';
import { checkIntrusion } from '../api.js';
import './SecurityCheckPage.css';

const CHECKS = [
  'Verifying credentials…',
  'Analyzing browser fingerprint…',
  'Checking login time pattern…',
  'Fetching IP reputation…',
  'Running global threat model (RF)…',
  'Comparing with your personal profile (IF)…',
];

export default function SecurityCheckPage() {
  const navigate = useNavigate();
  const { authState, setAuthState } = useAuth();
  const [doneCount, setDoneCount] = useState(0);

  useEffect(() => {
    if (!authState?.behaviorPayload) {
      navigate('/login', { replace: true });
      return;
    }

    let cancelled = false;

    async function run() {
      // Animate first 4 steps quickly
      for (let i = 1; i <= 4; i++) {
        await new Promise((r) => setTimeout(r, 450));
        if (!cancelled) setDoneCount(i);
      }

      try {
        const username = authState.user?.username ?? 'anonymous';
        const result = await checkIntrusion(authState.behaviorPayload, username);

        // Animate last 2 steps after API returns
        for (let i = 5; i <= CHECKS.length; i++) {
          await new Promise((r) => setTimeout(r, 300));
          if (!cancelled) setDoneCount(i);
        }

        if (!cancelled) {
          setAuthState((prev) => ({ ...prev, idsResult: result }));
          await new Promise((r) => setTimeout(r, 400));
          navigate(result.prediction === 1 ? '/alert' : '/drive', { replace: true });
        }
      } catch (err) {
        console.error('IDS check failed:', err);
        if (!cancelled) navigate('/drive', { replace: true });
      }
    }

    run();
    return () => { cancelled = true; };
  }, []); // eslint-disable-line

  return (
    <div className="sc-root">
      <div className="glass sc-card">
        <div className="sc-ring">
          <ShieldCheck />
        </div>

        <h1 className="sc-title">Security Check</h1>
        <p className="sc-sub">
          Running two-layer AI analysis: global threat detection + your personal behavioral baseline.
        </p>

        <div className="sc-bar-wrap">
          <div className="sc-bar" />
        </div>

        <div className="sc-checks">
          {CHECKS.map((label, i) => (
            <div key={i} className={`sc-check ${doneCount > i ? 'done' : ''}`}>
              <span className="sc-dot" />
              {label}
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
