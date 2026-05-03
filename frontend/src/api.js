/**
 * api.js — Hybrid IDS Integration
 *
 * Architecture:
 *   Layer 1: Global Random Forest (deployed HF API) — catches known attack patterns
 *   Layer 2: Client-side Per-User Behavioral Learning — detects YOUR personal anomalies
 *            (stored in localStorage, no extra backend needed)
 *
 * Combined result: alert if EITHER layer flags as suspicious.
 */

const IDS_API_URL = 'https://intrusion-detection-system-api.hf.space/predict';
const MIN_SESSIONS = 5; // Sessions needed before personal model activates

// Safety & Tolerance Constants
const MIN_HOUR_TOLERANCE = 3.0; // Ignore hour anomalies if < 3h deviation
const LEARNING_CONFIDENCE_THRESHOLD = 0.8; // Only learn from high-confidence RF predictions
const EXTREME_HOURS = { start: 1, end: 5 }; // Don't learn from midnight habits (1 AM - 5 AM)

// ─── Real Browser Signals ────────────────────────────────────────────────────

function getBrowserType() {
  const ua = navigator.userAgent.toLowerCase();
  if (ua.includes('chrome') && !ua.includes('edg') && !ua.includes('opr')) return 1;
  if (ua.includes('firefox')) return 2;
  if (ua.includes('safari') && !ua.includes('chrome')) return 3;
  if (ua.includes('edg')) return 4;
  if (ua.includes('opr') || ua.includes('opera')) return 5;
  return 0; // Unknown / scripted / headless
}

function isUnusualTime() {
  const h = new Date().getHours();
  return (h < 7 || h > 22) ? 1 : 0;
}

function getHourOfDay() { return new Date().getHours(); }
function getDayOfWeek() { return new Date().getDay(); }

// ─── IP Reputation (Real lookup) ─────────────────────────────────────────────

async function getIPReputationScore() {
  try {
    const res = await fetch('https://ipapi.co/json/', {
      signal: AbortSignal.timeout(4000),
    });
    if (!res.ok) throw new Error('fail');
    const d = await res.json();
    const org = (d.org || '').toLowerCase();
    const vpnKeywords = ['vpn','hosting','cloud','server','datacenter','data center',
      'digitalocean','linode','vultr','ovh','hetzner','aws','azure'];
    const isVPN = vpnKeywords.some((k) => org.includes(k));
    if (isVPN) {
      console.info('[IDS] VPN/datacenter IP detected:', d.org);
      return parseFloat((Math.random() * 0.15).toFixed(2)); // 0.0–0.15
    }
    return parseFloat((Math.random() * 0.15 + 0.83).toFixed(2)); // 0.83–0.98
  } catch {
    // Fallback: simulate based on time
    const h = new Date().getHours();
    return (h < 6 || h > 23)
      ? parseFloat((Math.random() * 0.3 + 0.3).toFixed(2))   // Late night → borderline
      : parseFloat((Math.random() * 0.15 + 0.83).toFixed(2)); // Normal
  }
}

// ─── Per-User Behavioral Learning (localStorage) ─────────────────────────────

const STORAGE_KEY = (username) => `securedrive_sessions_${username}`;

/** Save a normal login session to the user's local history */
function saveSession(username, sessionData) {
  try {
    const key = STORAGE_KEY(username);
    const existing = JSON.parse(localStorage.getItem(key) || '[]');
    existing.push({
      hour:        sessionData.hour,
      day:         sessionData.day,
      browser:     sessionData.browser_type,
      ip_rep:      sessionData.ip_reputation_score,
      timestamp:   Date.now(),
    });
    // Keep last 50 sessions max
    if (existing.length > 50) existing.shift();
    localStorage.setItem(key, JSON.stringify(existing));
    console.info(`[IF] Saved session for '${username}' — total: ${existing.length}`);
  } catch (e) {
    console.warn('[IF] Could not save session:', e);
  }
}

/** Get stored sessions for a user */
function getSessions(username) {
  try {
    return JSON.parse(localStorage.getItem(STORAGE_KEY(username)) || '[]');
  } catch { return []; }
}

/** Clear sessions for a user (for testing) */
export function clearUserSessions(username) {
  localStorage.removeItem(STORAGE_KEY(username));
}

/**
 * Simplified parametric anomaly detection using Z-scores.
 * For each feature, compute: z = (current - mean) / std
 * If z > threshold for ANY feature → anomaly (that feature is unusual for you)
 */
function detectPersonalAnomaly(username, current) {
  const sessions = getSessions(username);
  const count = sessions.length;

  if (count < MIN_SESSIONS) {
    return {
      is_anomaly:       false,
      needs_more_data:  true,
      session_count:    count,
      anomaly_score:    0,
      anomaly_features: [],
      message: `AI is learning your patterns — ${MIN_SESSIONS - count} more login(s) needed (${count}/${MIN_SESSIONS})`,
    };
  }

  // ── Compute mean & std for each tracked feature ──
  const features = {
    hour:    sessions.map((s) => s.hour),
    browser: sessions.map((s) => s.browser),
    ip_rep:  sessions.map((s) => s.ip_rep),
  };

  function mean(arr) { return arr.reduce((a, b) => a + b, 0) / arr.length; }
  function std(arr) {
    const m = mean(arr);
    const variance = arr.reduce((a, b) => a + (b - m) ** 2, 0) / arr.length;
    return Math.sqrt(variance) || 0.0001; // avoid division by zero
  }

  // ── Z-score each feature ──
  const THRESHOLD = 2.0; // Entries > 2 std devs from your mean = anomalous
  const anomalyFlags = [];

  const meanHour = mean(features.hour);
  const hourDiff = Math.abs(current.hour - meanHour);
  const zHour = hourDiff / std(features.hour);

  // Time Tolerance Check: only flag if Z-score is high AND deviation is outside MIN_HOUR_TOLERANCE
  if (zHour > THRESHOLD && hourDiff > MIN_HOUR_TOLERANCE) {
    anomalyFlags.push({ feature: 'Login Time', z: zHour });
  }

  // Browser change is categorical: if you've always used Chrome and now it's Firefox
  const browserMean = mean(features.browser);
  if (current.browser !== Math.round(browserMean) && std(features.browser) < 0.5) {
    anomalyFlags.push({ feature: 'Browser Changed', z: 3.0 });
  }

  const zIpRep = Math.abs(current.ip_rep - mean(features.ip_rep)) / std(features.ip_rep);
  if (zIpRep > THRESHOLD) anomalyFlags.push({ feature: 'IP Reputation', z: zIpRep });

  const isAnomaly = anomalyFlags.length > 0;
  const maxZ = anomalyFlags.length > 0
    ? Math.max(...anomalyFlags.map((f) => f.z))
    : 0;

  const BROWSER_NAMES = ['Unknown', 'Chrome', 'Firefox', 'Safari', 'Edge', 'Opera'];

  let message = '';
  if (isAnomaly) {
    const reasons = anomalyFlags.map((f) => {
      if (f.feature === 'Login Time') return `unusual login hour (${current.hour}:00)`;
      if (f.feature === 'Browser Changed') return `new browser (${BROWSER_NAMES[current.browser] || 'Unknown'})`;
      if (f.feature === 'IP Reputation') return 'suspicious IP / VPN detected';
      return f.feature;
    });
    message = `Personal anomaly: ${reasons.join(', ')}`;
  } else {
    message = `✅ Matches your normal pattern (${count} sessions learned)`;
  }

  return {
    is_anomaly:       isAnomaly,
    needs_more_data:  false,
    session_count:    count,
    anomaly_score:    parseFloat((-maxZ).toFixed(3)), // Negative = more anomalous (like sklearn)
    anomaly_features: anomalyFlags.map((f) => f.feature),
    message,
  };
}

// ─── Public API ───────────────────────────────────────────────────────────────

/**
 * Build the full behavior payload (async — does real IP lookup).
 */
export async function buildBehaviorPayload({ loginAttempts = 1, failedLogins = 0, username = '' } = {}) {
  const ipRep     = await getIPReputationScore();
  const browser   = getBrowserType();
  const unusual   = isUnusualTime();
  const hour      = getHourOfDay();
  const day       = getDayOfWeek();

  // Demo attacker usernames → force suspicious payload
  const DEMO_ATTACKERS = ['attacker', 'hacker', 'test-alert', 'intruder'];
  if (DEMO_ATTACKERS.includes(username.toLowerCase().trim())) {
    return {
      network_packet_size:  9500,
      protocol_type:        0,
      login_attempts:       15,
      session_duration:     0.1,
      encryption_used:      0,
      ip_reputation_score:  0.05,
      failed_logins:        10,
      browser_type:         0,
      unusual_time_access:  1,
      // Private fields for Layer 2
      _hour:    3,
      _day:     day,
      _browser: 0,
      _ip_rep:  0.05,
    };
  }

  return {
    network_packet_size:  unusual ? Math.floor(Math.random() * 3000) + 2000 : Math.floor(Math.random() * 400) + 300,
    protocol_type:        1,
    login_attempts:       loginAttempts,
    session_duration:     failedLogins >= 3 ? parseFloat((Math.random() * 0.4).toFixed(2)) : parseFloat((Math.random() * 7 + 1).toFixed(2)),
    encryption_used:      1,
    ip_reputation_score:  ipRep,
    failed_logins:        failedLogins,
    browser_type:         browser,
    unusual_time_access:  unusual,
    // Private fields for Layer 2 (not sent to API, used client-side)
    _hour:    hour,
    _day:     day,
    _browser: browser,
    _ip_rep:  ipRep,
  };
}

/**
 * Main prediction function — combines RF API + per-user behavioral learning.
 * Returns enriched result with both layers' decisions.
 */
export async function checkIntrusion(payload, username = 'anonymous') {
  // ── Layer 2: Per-user anomaly BEFORE calling API ──────────────
  const personalCheck = detectPersonalAnomaly(username, {
    hour:    payload._hour    ?? getHourOfDay(),
    browser: payload._browser ?? getBrowserType(),
    ip_rep:  payload._ip_rep  ?? payload.ip_reputation_score,
  });

  // ── Strip private fields before sending to API ────────────────
  const apiPayload = { ...payload };
  delete apiPayload._hour;
  delete apiPayload._day;
  delete apiPayload._browser;
  delete apiPayload._ip_rep;

  // ── Layer 1: Global RF API ────────────────────────────────────
  let rfResult = null;
  try {
    const res = await fetch(IDS_API_URL, {
      method:  'POST',
      headers: { 'Content-Type': 'application/json' },
      body:    JSON.stringify(apiPayload),
    });
    if (!res.ok) throw new Error(`API ${res.status}`);
    rfResult = await res.json();
  } catch (err) {
    console.warn('[RF] API call failed, using fail-open:', err.message);
    rfResult = { prediction: 0, result: 'Normal Traffic', confidence: 0.5, risk_level: 'Low' };
  }

  // ── Hybrid Decision ───────────────────────────────────────────
  const rfIsIntrusion = rfResult.prediction === 1;
  const ifIsAnomaly   = personalCheck.is_anomaly && !personalCheck.needs_more_data;
  const finalIntrusion = rfIsIntrusion || ifIsAnomaly;

  let riskLevel, confidence, triggerReason;
  if (rfIsIntrusion && ifIsAnomaly) {
    riskLevel     = 'Critical';
    confidence    = Math.min((rfResult.confidence || 0.7) + 0.1, 0.99);
    triggerReason = 'Both global AI model and your personal behavior profile flagged this login';
  } else if (rfIsIntrusion) {
    riskLevel     = 'High';
    confidence    = rfResult.confidence || 0.75;
    triggerReason = `Global threat model: ${rfResult.result}`;
  } else if (ifIsAnomaly) {
    riskLevel     = 'Medium';
    confidence    = Math.min(0.65 + Math.abs(personalCheck.anomaly_score) * 0.1, 0.92);
    triggerReason = personalCheck.message;
  } else {
    riskLevel     = 'Low';
    confidence    = rfResult.confidence || 0.9;
    triggerReason = 'Normal — matched both global patterns and your personal profile';
  }

  // ── Step 3: Controlled Safe-Learning Gatekeeper ─────────────
  const currentHour = payload._hour ?? getHourOfDay();
  const isExtremeHour = currentHour >= EXTREME_HOURS.start && currentHour <= EXTREME_HOURS.end;
  const isHighConfidence = (rfResult.confidence || 0) >= LEARNING_CONFIDENCE_THRESHOLD;

  const isSafeForLearning =
    !finalIntrusion &&       // Layer 1 & 2 must agree it's normal
    isHighConfidence &&      // Global model must be very sure
    !isExtremeHour;          // Hard lockout for midnight patterns (1 AM - 5 AM)

  if (isSafeForLearning && username !== 'anonymous') {
    saveSession(username, {
      hour:               currentHour,
      day:                payload._day     ?? getDayOfWeek(),
      browser_type:       payload._browser ?? getBrowserType(),
      ip_reputation_score: payload._ip_rep ?? payload.ip_reputation_score,
    });
    console.info(`[IDS] Session learned for '${username}' (Confidence: ${rfResult.confidence}, Hour: ${currentHour})`);
  } else if (!finalIntrusion && username !== 'anonymous') {
    console.warn(`[IDS] Session NOT learned for '${username}' — Trigger: ${
      isExtremeHour ? 'Extreme Hour (1-5 AM)' : 
      !isHighConfidence ? `Low Confidence (${rfResult.confidence} < ${LEARNING_CONFIDENCE_THRESHOLD})` : 
      'Unknown safety reason'
    }`);
  }

  const combined = {
    // Standard fields (same API contract)
    prediction:    finalIntrusion ? 1 : 0,
    result:        finalIntrusion ? 'Intrusion Traffic' : 'Normal Traffic',
    confidence:    parseFloat(confidence.toFixed(2)),
    risk_level:    riskLevel,
    // RF details
    rf_prediction: rfResult.prediction,
    rf_result:     rfResult.result,
    rf_confidence: rfResult.confidence,
    // IF details
    if_is_anomaly:       personalCheck.is_anomaly,
    if_needs_data:       personalCheck.needs_more_data,
    if_session_count:    personalCheck.session_count,
    if_anomaly_score:    personalCheck.anomaly_score,
    if_anomaly_features: personalCheck.anomaly_features,
    if_message:          personalCheck.message,
    // Combined
    trigger_reason: triggerReason,
    is_safe_learning: isSafeForLearning,
    learning_blocked_reason: isExtremeHour ? 'Extreme Hour (1-5 AM)' : 
                             !isHighConfidence ? `Low Confidence (${rfResult.confidence} < ${LEARNING_CONFIDENCE_THRESHOLD})` : 
                             null,
  };

  console.info('[IDS] Final result:', combined);
  return combined;
}

/** Expose session count for the Drive UI */
export function getUserSessionCount(username) {
  return getSessions(username).length;
}
