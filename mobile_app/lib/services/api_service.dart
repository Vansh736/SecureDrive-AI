/// api_service.dart
///
/// Flutter's ONLY job: send data to backend, receive decisions, display UI.
/// Backend decides EVERYTHING: anomaly status, OTP need, reason_type, TTL.
/// Client MUST NOT override backend anomaly decisions.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/prediction_result.dart';
import 'behavioral_service.dart';
import 'firebase_service.dart';

class ApiService {
  static String backendIp = '172.24.50.115'; // Change via the ⚙️ settings in the login screen
  static String get baseUrl  => 'http://$backendIp:8002';
  static String get rfApiUrl => '$baseUrl/predict';

  // Learning safety: don't learn from extreme night hours locally
  static const List<int> extremeHours = [1, 2, 3, 4, 5];

  // ─────────────────────────────────────────────────────────────────────────
  // TEST OFFSET MODE (Instant Time Simulation)
  // ─────────────────────────────────────────────────────────────────────────
  static int testOffsetMinutes = 0;

  /// Returns the current simulated time (real time + testOffsetMinutes)
  static DateTime getNow() {
    return DateTime.now().add(Duration(minutes: testOffsetMinutes));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HYBRID IDS ENTRY POINT
  // Backend is the sole authority for anomaly and OTP decisions.
  // ─────────────────────────────────────────────────────────────────────────

  static Future<PredictionResult> checkIntrusion(
    Map<String, dynamic> payload,
    String username,
  ) async {
    final now = getNow();
    final currentSession = SessionData(
      hour:         payload['_hour']    ?? now.hour,
      minute:       payload['_minute']  ?? now.minute,
      day:          payload['_day']     ?? now.weekday,
      browserType:  payload['_browser'] ?? 1,
      ipReputation: (payload['_ip_rep'] ?? payload['ip_reputation_score'] ?? 0.0).toDouble(),
      timestamp:    now.millisecondsSinceEpoch,
    );

    // Strip private keys before sending to API
    final apiPayload = Map<String, dynamic>.from(payload)
      ..removeWhere((k, _) => k.startsWith('_'));

    apiPayload['local_hour']        = currentSession.hour;
    apiPayload['local_minute']      = currentSession.minute;
    apiPayload['local_day_of_week'] = currentSession.day - 1;
    apiPayload['username']          = username;

    try {
      final res = await http.post(
        Uri.parse(rfApiUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(apiPayload),
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;

        // ── DEBUG: print full backend response ──
        print('\n==== FLUTTER PREDICT RESPONSE ====');
        print('  require_otp   : ${data['require_otp']}');
        print('  is_anomaly    : ${data['is_anomaly']}');
        print('  risk_level    : ${data['risk_level']}');
        print('  user_type     : ${data['user_type']}');
        print('  minDiff       : ${data['if_time_min_dist']}');
        print('  tolerance     : ${data['if_tolerance_used']}');
        print('  session_count : ${data['if_session_count']}');
        print('  message       : ${data['if_message']}');
        print('==================================\n');

        // ── BACKEND IS AUTHORITY — do NOT override require_otp or is_anomaly ──
        return PredictionResult.fromJson(data);
      } else {
        throw HttpException('API status ${res.statusCode}');
      }
    } catch (e) {
      print('[IDS] Backend unreachable: $e');
      rethrow;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // IP REPUTATION
  // ─────────────────────────────────────────────────────────────────────────

  static Future<double> fetchIPReputation() async {
    try {
      final res = await http.get(
        Uri.parse('https://ipapi.co/json/'),
      ).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final d   = jsonDecode(res.body);
        final org = (d['org'] ?? '').toString().toLowerCase();
        const vpn = ['vpn', 'hosting', 'cloud', 'server', 'datacenter',
                     'digitalocean', 'linode', 'aws', 'azure'];
        if (vpn.any((k) => org.contains(k))) return 0.05;
        return 0.9;
      }
    } catch (_) {}
    return 0.85;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // OTP — REQUEST
  //
  // [action] must be one of:
  //   'login' | 'password_change' | 'delete_account' | 'email_change' | 'device_change'
  //
  // Backend decides reason_type and is_critical — Flutter reads them from
  // the response, never computes them locally.
  // ─────────────────────────────────────────────────────────────────────────

  /// Request OTP — returns full metadata map
  /// { 'session_id', 'ttl_seconds', 'is_critical', 'reason_type', 'max_attempts' }
  static Future<Map<String, dynamic>> requestOtpWithMeta(
    String username,
    String email,
    String reason, {
    Map<String, dynamic>? loginData,
    String action = 'login',
  }) async {
    try {
      final enhancedLoginData = loginData != null ? Map<String, dynamic>.from(loginData) : <String, dynamic>{};
      if (enhancedLoginData.isNotEmpty) {
        final now = getNow();
        enhancedLoginData['local_hour'] ??= enhancedLoginData['_hour'] ?? now.hour;
        enhancedLoginData['local_minute'] ??= enhancedLoginData['_minute'] ?? now.minute;
        enhancedLoginData['local_day_of_week'] ??= (enhancedLoginData['_day'] ?? now.weekday) - 1;
      }

      final res = await http.post(
        Uri.parse('$baseUrl/otp/generate'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username':   username,
          'email':      email,
          'action':     action,
          'login_data': enhancedLoginData,
          'reason':     reason,
        }),
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data      = jsonDecode(res.body) as Map<String, dynamic>;
        final sessionId = data['session_id'] as String?;
        if (sessionId == null || sessionId.isEmpty) {
          throw Exception('Invalid OTP response from server.');
        }
        return {
          'session_id':   sessionId,
          'ttl_seconds':  data['ttl_seconds']  ?? 300,
          'is_critical':  data['is_critical']  ?? false,
          'reason_type':  data['reason_type']  ?? 'step_up',
          'max_attempts': data['max_attempts'] ?? 3,
        };
      } else if (res.statusCode == 429) {
        // Rate limited by backend
        final data = jsonDecode(res.body);
        throw Exception('Rate limited: ${data['detail'] ?? 'Too many OTP requests.'}');
      } else {
        throw Exception('OTP server error: ${res.statusCode}');
      }
    } on TimeoutException {
      throw Exception('OTP request timed out. Is the backend reachable at $baseUrl?');
    } on SocketException catch (e) {
      throw Exception('Cannot reach backend at $baseUrl ($e)');
    }
  }

  /// Legacy wrapper — returns only session_id string
  static Future<String> requestOtp(
    String username,
    String email,
    String reason, {
    Map<String, dynamic>? loginData,
    String action = 'login',
  }) async {
    final meta = await requestOtpWithMeta(
      username, email, reason,
      loginData: loginData,
      action: action,
    );
    return meta['session_id'] as String;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // OTP — VERIFY
  // ─────────────────────────────────────────────────────────────────────────

  /// Verify OTP. Optionally pass [expectedAction] to enforce binding.
  static Future<Map<String, dynamic>> verifyOtp(
    String sessionId,
    String code, {
    String? expectedAction,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/otp/verify'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'session_id':      sessionId,
        'code':            code,
        'expected_action': expectedAction,
      }),
    ).timeout(const Duration(seconds: 8));
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HISTORY / RESET
  // ─────────────────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> fetchUserHistory(String username) async {
    return await FirebaseService().fetchFilesMetadata(username);
  }

  static Future<List<SessionData>> fetchAllSessions(String username) async {
    try {
      // 1. Try to fetch from server (authoritative)
      final res = await http.get(Uri.parse('$baseUrl/behavioral/history/$username'))
          .timeout(const Duration(seconds: 5));
      
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final List<dynamic> history = data['history'] ?? [];
        
        // Convert fractional hours back to SessionData (approximation for UI)
        return history.map((h) {
          final hour = h.toInt();
          final min  = ((h - hour) * 60).toInt();
          return SessionData(
            hour: hour,
            minute: min,
            day: DateTime.now().weekday,
            browserType: 1,
            ipReputation: 0.9,
            timestamp: DateTime.now().millisecondsSinceEpoch,
          );
        }).toList();
      }
    } catch (e) {
      print('[API] Server history fetch failed, using local: $e');
    }

    try {
      // 2. Fallback to local cache
      final local = await BehavioralService.getSessions(username);
      print('[API] Local data: ${local.length} sessions for $username');
      return local;
    } catch (e) {
      print('[API] Error loading sessions: $e');
      return [];
    }
  }

  static Future<bool> resetUserBaseline(String username) async {
    try {
      await BehavioralService.clearSessions(username);
      // Also reset on backend
      await http.post(Uri.parse('$baseUrl/user/$username/reset'))
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (e) {
      print('[API] Reset failed: $e');
      return false;
    }
  }
}
