import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/behavioral_service.dart';
import '../models/prediction_result.dart';
import '../theme.dart';

class SecurityCheckScreen extends StatefulWidget {
  final String username;
  final String email;
  final Map<String, dynamic> behaviorPayload;

  const SecurityCheckScreen({
    super.key,
    required this.username,
    required this.behaviorPayload,
    this.email = '',
  });

  @override
  State<SecurityCheckScreen> createState() => _SecurityCheckScreenState();
}

class _SecurityCheckScreenState extends State<SecurityCheckScreen> {
  int _doneCount = 0;
  final List<String> _checks = [
    'Verifying credentials...',
    'Analyzing device fingerprint...',
    'Checking login time pattern...',
    'Fetching IP reputation...',
    'Running Global Threat Model (RF)...',
    'Comparing Personal Profile (IF)...',
  ];

  @override
  void initState() {
    super.initState();
    _runCheck();
  }

  Future<void> _runCheck() async {
    // Animate first 4 steps
    for (int i = 1; i <= 4; i++) {
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      setState(() => _doneCount = i);
    }

    try {
      // Main Hybrid IDS Call
      final result = await ApiService.checkIntrusion(widget.behaviorPayload, widget.username);

      // Animate last 2 steps
      for (int i = 5; i <= _checks.length; i++) {
        await Future.delayed(const Duration(milliseconds: 400));
        if (!mounted) return;
        setState(() => _doneCount = i);
      }

      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;

      // ── Routing Decision ─────────────────────────────────────────────────
      // Backend is SOLE authority (spec §7 — Flutter only displays).
      // result.requireOtp  → true = OTP required (step_up)
      // result.action      → 'block' = hard deny (future use)
      if (result.action == 'block') {
        Navigator.pushReplacementNamed(context, '/alert', arguments: {
          'username': widget.username,
          'result':   result,
        });
      } else if (result.requireOtp) {
        // Step-up: backend decided OTP is required (behavioral anomaly or high RF risk)
        try {
          final meta = await ApiService.requestOtpWithMeta(
            widget.username,
            widget.email,
            result.triggerReason,
            loginData: widget.behaviorPayload,
            action: 'login',   // backend will classify as step_up
          );
          if (!mounted) return;
          Navigator.pushReplacementNamed(context, '/otp', arguments: {
            'username':        widget.username,
            'email':           widget.email,
            'session_id':      meta['session_id'],
            'ttl_seconds':     meta['ttl_seconds'] ?? result.ttlSeconds,
            'is_critical':     meta['is_critical'] ?? false,
            'reason':          result.triggerReason,
            'result':          result,
            'behavior_payload': widget.behaviorPayload,
          });
        } catch (e) {
          print('[OTP] Request failed: $e — failing open to dashboard');
          if (!mounted) return;
          Navigator.pushReplacementNamed(context, '/dashboard', arguments: {
            'username': widget.username,
            'result':   result,
          });
        }

      } else {
        // Normal — allow direct access
        // --- 1. ADAPTATION: Store this session ---
        try {
          final now = ApiService.getNow();
          final session = SessionData(
            hour: widget.behaviorPayload['_hour'] ?? now.hour,
            minute: widget.behaviorPayload['_minute'] ?? now.minute,
            day: widget.behaviorPayload['_day'] ?? now.weekday,
            browserType: widget.behaviorPayload['_browser'] ?? 1,
            ipReputation: (widget.behaviorPayload['_ip_rep'] ?? 0.9).toDouble(),
            timestamp: now.millisecondsSinceEpoch,
            isAnomaly: false, // it was normal
          );
          await BehavioralService.saveSession(widget.username, session);
          print('[IDS] Behavioral profile updated for ${widget.username}');
        } catch (e) {
          print('[IDS] Failed to save session: $e');
        }

        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/dashboard', arguments: {
          'username': widget.username,
          'result': result,
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('IDS Error: $e')));
      Navigator.pushReplacementNamed(context, '/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.bgBase, AppTheme.bgSurface],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: 48),
              
              // Spinning shield
              TweenAnimationBuilder(
                tween: Tween<double>(begin: 0, end: 1),
                duration: const Duration(seconds: 20),
                builder: (context, value, child) {
                  return Transform.rotate(
                    angle: value * 20 * 3.14159,
                    child: Icon(Icons.security, size: 80, color: AppTheme.primaryLight.withOpacity(0.4)),
                  );
                },
              ),
              
              const SizedBox(height: 32),
              const Text('Security Check', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.primaryLight)),
              const SizedBox(height: 8),
              const Text('Running Dual-Layer AI Detection...', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textMuted)),
              
              const SizedBox(height: 40),
              
              // Progress bar
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: _doneCount / _checks.length,
                  backgroundColor: AppTheme.border,
                  color: AppTheme.primary,
                  minHeight: 6,
                ),
              ),
              
              const SizedBox(height: 32),
              
              // Checks list
              Expanded(
                child: ListView.builder(
                  itemCount: _checks.length,
                  itemBuilder: (context, i) {
                    final isDone = _doneCount > i;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            isDone ? Icons.check_circle : Icons.radio_button_unchecked,
                            size: 18,
                            color: isDone ? AppTheme.success : AppTheme.border,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _checks[i],
                            style: TextStyle(
                              color: isDone ? AppTheme.textMain : AppTheme.textMuted,
                              fontWeight: isDone ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
