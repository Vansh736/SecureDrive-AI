/// behavioral_service.dart
///
/// Local behavioral learning engine (client-side mirror of the backend logic).
/// Stores session history in SharedPreferences so the app can:
///   1. Enforce local anomaly detection as a defence-in-depth layer
///   2. Visualize the user's behavioral profile
///   3. Cache session data for continuity when the backend is offline
///
/// The backend is the authoritative source — this is a local cache / UI layer.

import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SessionData model
// ─────────────────────────────────────────────────────────────────────────────

class SessionData {
  final int    hour;           // 0–23 (local time)
  final int    minute;         // 0–59
  final int    day;            // 1=Mon … 7=Sun (Dart weekday)
  final int    browserType;    // 1=Mobile, 2=Desktop, 3=Other
  final double ipReputation;   // 0.0–1.0
  final int    timestamp;      // millisecondsSinceEpoch
  final bool   isAnomaly;      // was this session anomalous?

  SessionData({
    required this.hour,
    required this.minute,
    required this.day,
    required this.browserType,
    required this.ipReputation,
    required this.timestamp,
    this.isAnomaly = false,
  });

  /// Fractional hour (e.g. 13:30 → 13.5)
  double get fractionalHour => hour + minute / 60.0;

  Map<String, dynamic> toJson() => {
    'hour':          hour,
    'minute':        minute,
    'day':           day,
    'browserType':   browserType,
    'ipReputation':  ipReputation,
    'timestamp':     timestamp,
    'isAnomaly':     isAnomaly,
  };

  factory SessionData.fromJson(Map<String, dynamic> json) => SessionData(
    hour:         json['hour'] ?? 0,
    minute:       json['minute'] ?? 0,
    day:          json['day'] ?? 1,
    browserType:  json['browserType'] ?? 1,
    ipReputation: (json['ipReputation'] ?? 0.9).toDouble(),
    timestamp:    json['timestamp'] ?? 0,
    isAnomaly:    json['isAnomaly'] ?? false,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// AnomalyResult model
// ─────────────────────────────────────────────────────────────────────────────

class AnomalyResult {
  final bool   isAnomaly;
  final bool   needsMoreData;
  final double anomalyScore;   // negative = more anomalous
  final int    sessionCount;
  final String message;
  final List<String> anomalyFeatures;

  const AnomalyResult({
    required this.isAnomaly,
    required this.needsMoreData,
    required this.anomalyScore,
    required this.sessionCount,
    required this.message,
    this.anomalyFeatures = const [],
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// BehavioralService
// ─────────────────────────────────────────────────────────────────────────────

class BehavioralService {
  static const String _sessionsKeyPrefix = 'behavioral_sessions_';

  // ── Configuration (mirrors backend) ─────────────────────────────────────
  static const int    minSessions          = 5;     // learning phase threshold
  static const int    maxSessions          = 20;    // rolling window
  static const double toleranceStable      = 0.75;  // ±45 min
  static const double toleranceUnstable    = 0.42;  // ±25 min
  static const double stdUnstableThreshold = 4.0;   // hourStd threshold (hours)
  static const double nightStart           = 1.0;   // 1 AM
  static const double nightEnd             = 5.0;   // 5 AM

  static String _key(String username) => '$_sessionsKeyPrefix$username';

  // ── Persistence ──────────────────────────────────────────────────────────

  /// Load all stored sessions for [username].
  static Future<List<SessionData>> getSessions(String username) async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getStringList(_key(username)) ?? [];
    return raw
        .map((s) => SessionData.fromJson(jsonDecode(s)))
        .toList();
  }

  /// Save a single session. Enforces rolling window of [maxSessions].
  static Future<void> saveSession(String username, SessionData session) async {
    final prefs    = await SharedPreferences.getInstance();
    final sessions = await getSessions(username);

    // --- 1. DUPLICATE PROTECTION ---
    // If we have sessions, check if the last one was within 10 seconds (timestamp in ms)
    if (sessions.isNotEmpty) {
      final last = sessions.last;
      final diff = (session.timestamp - last.timestamp).abs();
      if (diff < 1000) { // 1 second
        print('[IDS] Ignored duplicate local session for $username (diff: ${diff}ms)');
        return;
      }
    }

    sessions.add(session);

    // Keep only the latest N sessions
    final trimmed = sessions.length > maxSessions
        ? sessions.sublist(sessions.length - maxSessions)
        : sessions;

    await prefs.setStringList(
      _key(username),
      trimmed.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  /// Wipe all sessions for [username] (local only).
  static Future<void> clearSessions(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(username));
  }

  // ── Anomaly Detection ────────────────────────────────────────────────────

  /// Cyclical distance between two fractional hours (wraps at 24 h).
  static double _cyclicDist(double a, double b) {
    final d = (a - b).abs() % 24.0;
    return d > 12.0 ? 24.0 - d : d;
  }

  /// Standard deviation of a list of doubles.
  static double _std(List<double> values) {
    if (values.length < 2) return 0.0;
    final mean = values.reduce((a, b) => a + b) / values.length;
    final variance = values.map((v) => pow(v - mean, 2)).reduce((a, b) => a + b) / values.length;
    return sqrt(variance);
  }

  /// Lightweight local anomaly check (mirrors backend `score_login_anomaly`).
  ///
  /// This is used as a defence-in-depth layer:
  ///   - If backend says anomaly but local says normal → trust local (false-positive prevention)
  ///   - If local says anomaly → also flag even if backend missed it
  static Future<AnomalyResult> detectAnomaly(
    String username,
    SessionData current,
  ) async {
    final sessions     = await getSessions(username);
    final sessionCount = sessions.length;
    final fracHour     = current.fractionalHour;

    // Night rule (1 AM – 5 AM)
    if (fracHour >= nightStart && fracHour < nightEnd) {
      return AnomalyResult(
        isAnomaly:       true,
        needsMoreData:   false,
        anomalyScore:    -1.0,
        sessionCount:    sessionCount,
        message:         'High Risk: Login between 1 AM and 5 AM',
        anomalyFeatures: ['Night Rule', 'Login Time'],
      );
    }

    // Learning phase
    if (sessionCount < minSessions) {
      return AnomalyResult(
        isAnomaly:     false,
        needsMoreData: true,
        anomalyScore:  0.0,
        sessionCount:  sessionCount,
        message:       'Learning: ${minSessions - sessionCount} more session(s) needed',
      );
    }

    // Active detection
    final normalSessions = sessions.where((s) => !s.isAnomaly).toList();
    final hours = normalSessions.map((s) => s.fractionalHour).toList();

    if (hours.isEmpty) {
      return AnomalyResult(
        isAnomaly:     false,
        needsMoreData: true,
        anomalyScore:  0.0,
        sessionCount:  sessionCount,
        message:       'No normal sessions to compare against yet',
      );
    }

    final minDist    = hours.map((h) => _cyclicDist(fracHour, h)).reduce(min);
    final hourStd    = _std(hours);
    final tolerance  = hourStd > stdUnstableThreshold ? toleranceUnstable : toleranceStable;
    final isAnomaly  = minDist > tolerance;
    final features   = <String>[];
    if (isAnomaly) features.add('Login Time');

    final score = -minDist / 24.0 * 2;

    return AnomalyResult(
      isAnomaly:       isAnomaly,
      needsMoreData:   false,
      anomalyScore:    score,
      sessionCount:    sessionCount,
      message:         isAnomaly
          ? 'ANOMALY: Login time deviates ${minDist.toStringAsFixed(2)}h from nearest pattern (tol=${tolerance.toStringAsFixed(2)}h)'
          : 'Normal: Login matches behavioral profile',
      anomalyFeatures: features,
    );
  }
}