import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/file_service.dart';
import '../models/prediction_result.dart';
import '../theme.dart';
import '../services/behavioral_service.dart';
// import '../models/session_data.dart'; <-- Removed (SessionData is in behavioral_service.dart)

class OtpScreen extends StatefulWidget {
final String username;
final String email;
final String sessionId;
final String reason;
final PredictionResult idsResult;
final String actionType;   // 'login' | 'password_change' | 'account_delete' | 'email_change' | 'device_change'
final dynamic actionPayload;
final Map<String, dynamic> behaviorPayload;
final int ttlSeconds;      // OTP validity window in seconds (from backend)
final bool isCritical;     // True for critical security actions

const OtpScreen({
  super.key,
  required this.username,
  required this.email,
  required this.sessionId,
  required this.reason,
  required this.idsResult,
  this.actionType = 'login',
  this.actionPayload,
  required this.behaviorPayload,
  this.ttlSeconds  = 300,
  this.isCritical  = false,
});

@override
State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> with SingleTickerProviderStateMixin {
final List<TextEditingController> _digitControllers =
  List.generate(6, (_) => TextEditingController());
final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

int _secondsLeft   = 90;
int _attemptsLeft  = 3;
bool _isVerifying  = false;
bool _isExpired    = false;
bool _isBlocked    = false;
String _errorMessage = '';
String _currentSessionId = '';

late AnimationController _shakeController;
late Animation<double>    _shakeAnimation;
Timer? _timer;

@override
void initState() {
  super.initState();
  _currentSessionId = widget.sessionId;
  _startTimer();

  _shakeController = AnimationController(
    duration: const Duration(milliseconds: 500),
    vsync: this,
  );
  _shakeAnimation = Tween<double>(begin: 0, end: 12).chain(
    CurveTween(curve: Curves.elasticIn),
  ).animate(_shakeController);
}

void _startTimer() {
  _timer?.cancel();
  setState(() { _secondsLeft = widget.ttlSeconds; _isExpired = false; });
  _timer = Timer.periodic(const Duration(seconds: 1), (t) {
    if (!mounted) { t.cancel(); return; }
    setState(() {
      if (_secondsLeft > 0) {
        _secondsLeft--;
      } else {
        _isExpired = true;
        t.cancel();
        _redirectToAlert('VerificationExpired');
      }
    });
  });
}

@override
void dispose() {
  _timer?.cancel();
  _shakeController.dispose();
  for (final c in _digitControllers) c.dispose();
  for (final f in _focusNodes) f.dispose();
  super.dispose();
}

String get _enteredCode =>
  _digitControllers.map((c) => c.text).join();

void _redirectToAlert(String status) {
if (!mounted) return;
Navigator.pushReplacementNamed(context, '/alert', arguments: {
'username': widget.username,
'result': widget.idsResult,
'alertStatus': status,
});
}

Future<void> _verify() async {
if (_enteredCode.length < 6) {
setState(() => _errorMessage = 'Please enter all 6 digits.');
return;
}
if (_isExpired) {
setState(() => _errorMessage = 'OTP has expired.');
_redirectToAlert('VerificationExpired');
return;
}

setState(() { _isVerifying = true; _errorMessage = ''; });

try {
  // Pass expectedAction so backend enforces OTP binding (spec §4)
  // For login OTPs, expectedAction is 'login'; for critical actions it's the action name
  final expectedAction = widget.actionType == 'login' ? 'login' : widget.actionType;
  final res = await ApiService.verifyOtp(
    _currentSessionId,
    _enteredCode,
    expectedAction: expectedAction,
  );  

  if (res['ok'] == true) {  
    if (!mounted) return;  
      
    // ── Handle Custom Success Actions ──────────────────────────  
    if (widget.actionType == 'password_change') {
      final newPass = widget.actionPayload as String;
      final ok = await AuthService.updatePassword(widget.username, newPass);
      if (mounted) {
        if (ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ Password updated successfully!')));
          Navigator.pushReplacementNamed(context, '/');
        } else {
          setState(() => _errorMessage = 'Failed to update password locally.');
        }
      }

    } else if (widget.actionType == 'email_change') {
      // New: OTP-gated email change
      final newEmail = widget.actionPayload as String;
      final ok = await AuthService.updateEmail(widget.username, newEmail);
      if (mounted) {
        if (ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('✅ Email updated to $newEmail')));
          Navigator.pop(context); // Return to profile
        } else {
          setState(() => _errorMessage = 'Failed to update email.');
        }
      }

    } else if (widget.actionType == 'delete_account') {
      // Wipe files, behavioral history, and user registration
      await FileService.wipeUserFiles(widget.username);
      await ApiService.resetUserBaseline(widget.username);
      await AuthService.deleteUser(widget.username);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Account permanently deleted.')));
        Navigator.pushReplacementNamed(context, '/');
      }  
    } else {  
      // --- 1. ADAPTATION: Store this session after OTP success ---  
      try {  
        final now = ApiService.getNow();  
        final session = SessionData(  
          hour: widget.behaviorPayload['_hour'] ?? now.hour,  
          minute: widget.behaviorPayload['_minute'] ?? now.minute,  
          day: widget.behaviorPayload['_day'] ?? now.weekday,  
          browserType: widget.behaviorPayload['_browser'] ?? 1,  
          ipReputation: (widget.behaviorPayload['_ip_rep'] ?? 0.9).toDouble(),  
          timestamp: now.millisecondsSinceEpoch,  
          isAnomaly: true, // It was an anomaly, but now it's verified/learned  
        );  
          
        await BehavioralService.saveSession(widget.username, session);  
        // Redundant log for emphasis as requested  
        final updated = await BehavioralService.getSessions(widget.username);  
        print('[IDS] Behavioral profile updated AFTER OTP success for ${widget.username} (Count: ${updated.length})');  
      } catch (e) {  
        print('[IDS] Failed to save session after OTP: $e');  
      }  

      // Default: Login success  
      if (mounted) {  
        Navigator.pushReplacementNamed(context, '/dashboard', arguments: {  
          'username': widget.username,  
          'result':   widget.idsResult,  
        });  
      }  
    }  
  } else {  
    _shakeController.forward(from: 0);  
    for (final c in _digitControllers) c.clear();  
    _focusNodes[0].requestFocus();  

    final remaining = res['attempts_remaining'] ?? 0;  
    if (res['expired'] == true || remaining <= 0) {  
      _redirectToAlert('VerificationFailed');  
    } else {  
      setState(() {  
        _attemptsLeft = remaining;  
        _errorMessage = res['message'] ?? 'Incorrect OTP.';  
      });  
    }  
  }  
} catch (e) {  
  setState(() => _errorMessage = 'Network error: $e');  
} finally {  
  if (mounted) setState(() => _isVerifying = false);  
}

}

Future<void> _resendOtp() async {
if (!_isExpired) return;
setState(() { _errorMessage = ''; _isBlocked = false; _attemptsLeft = 3; });
for (final c in _digitControllers) c.clear();
_focusNodes[0].requestFocus();

try {  
  final newSession = await ApiService.requestOtp(  
    widget.username,  
    widget.email,  
    widget.reason,  
    loginData: widget.behaviorPayload,  
  );  
  setState(() => _currentSessionId = newSession);  
  _startTimer();  
} catch (e) {  
  setState(() => _errorMessage = 'Could not resend OTP: $e');  
}

}

Color get _timerColor {
  if (_secondsLeft <= widget.ttlSeconds * 0.22) return AppTheme.danger;   // last ~22%
  if (_secondsLeft <= widget.ttlSeconds * 0.50) return Colors.orange;    // last 50%
  return AppTheme.success;
}

@override
Widget build(BuildContext context) {
return Scaffold(
body: Container(
decoration: const BoxDecoration(
gradient: LinearGradient(
begin: Alignment.topCenter,
end: Alignment.bottomCenter,
colors: [AppTheme.bgBase, AppTheme.bgSurface],
),
),
child: SafeArea(
child: Center(
child: SingleChildScrollView(
padding: const EdgeInsets.all(24),
child: Column(
mainAxisAlignment: MainAxisAlignment.center,
children: [
              // ── Header Badge ──────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: (widget.isCritical ? AppTheme.danger : Colors.orange).withOpacity(0.12),
                  border: Border.all(color: (widget.isCritical ? AppTheme.danger : Colors.orange).withOpacity(0.3)),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.isCritical ? Icons.warning_amber_rounded : Icons.verified_user,
                      size: 13,
                      color: widget.isCritical ? AppTheme.dangerLight : Colors.orange,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.isCritical ? 'CRITICAL SECURITY ACTION' : 'STEP-UP AUTHENTICATION REQUIRED',
                      style: TextStyle(
                        color: widget.isCritical ? AppTheme.dangerLight : Colors.orange,
                        fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
const SizedBox(height: 24),

              // ── Shield Icon ───────────────────────────────
              Container(
                width: 90, height: 90,
                decoration: BoxDecoration(
                  color: (widget.isCritical ? AppTheme.danger : Colors.orange).withOpacity(0.08),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: (widget.isCritical ? AppTheme.danger : Colors.orange).withOpacity(0.25),
                    width: 2,
                  ),
                ),
                child: Center(
                  child: Icon(
                    widget.isCritical ? Icons.gpp_bad_rounded : Icons.lock_clock,
                    size: 44,
                    color: widget.isCritical ? AppTheme.dangerLight : Colors.orange,
                  ),
                ),
              ),  
              const SizedBox(height: 20),  

              const Text('Verification Required',  
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textMain)),  
              const SizedBox(height: 8),  

              // ── Security Alert Card ────────────────────────  
              Container(  
                width: double.infinity,  
                padding: const EdgeInsets.all(16),  
                decoration: BoxDecoration(  
                  color: Colors.orange.withOpacity(0.1),  
                  borderRadius: BorderRadius.circular(16),  
                  border: Border.all(color: Colors.orange.withOpacity(0.3)),  
                ),  
                child: Column(  
                  children: [  
                    Row(  
                      children: [  
                        const Icon(Icons.security_update_warning, color: Colors.orange, size: 20),  
                        const SizedBox(width: 12),  
                        Expanded(  
                          child: Column(  
                            crossAxisAlignment: CrossAxisAlignment.start,  
                            children: [  
                              const Text('SUSPICIOUS LOGIN DETECTED',   
                                style: TextStyle(color: Colors.orange, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1)),  
                              Text('${widget.idsResult.riskLevel} Risk Activity',   
                                style: TextStyle(color: Colors.orange[300], fontSize: 13, fontWeight: FontWeight.w600)),  
                            ],  
                          ),  
                        ),  
                      ],  
                    ),  
                    const Divider(color: Colors.orange, height: 24, thickness: 0.1),  
                    Row(  
                      children: [  
                        const Icon(Icons.info_outline, color: AppTheme.textMuted, size: 14),  
                        const SizedBox(width: 8),  
                        Expanded(child: Text(widget.reason, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12))),  
                      ],  
                    ),  
                  ],  
                ),  
              ),  


              if (widget.email.isNotEmpty)  
                Padding(  
                  padding: const EdgeInsets.only(top: 4, bottom: 12),  
                  child: Text(  
                    'OTP sent to ${widget.email.replaceRange(2, widget.email.indexOf('@'), '****')}',  
                    style: const TextStyle(color: AppTheme.primaryLight, fontSize: 12),  
                  ),  
                ),  

              const SizedBox(height: 4),  

              // ── Timer ─────────────────────────────────────  
              AnimatedSwitcher(  
                duration: const Duration(milliseconds: 300),  
                child: _isExpired  
                    ? const Text('OTP Expired', key: ValueKey('expired'),  
                        style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.bold))  
                    : Text('Expires in $_secondsLeft s', key: ValueKey(_secondsLeft),  
                        style: TextStyle(color: _timerColor, fontWeight: FontWeight.w600, fontSize: 16)),  
              ),  
              const SizedBox(height: 8),  

                            // Linear progress timer
              SizedBox(
                height: 6,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _secondsLeft / widget.ttlSeconds,
                    backgroundColor: AppTheme.border,
                    color: _timerColor,
                  ),
                ),
              ),  
              const SizedBox(height: 28),  

                            // ── OTP Digit Boxes ───────────────────────────
              AnimatedBuilder(
                animation: _shakeAnimation,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(_shakeAnimation.value *
                        ((_shakeController.value < 0.5) ? 1 : -1), 0),
                    child: child,
                  );
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(6, (i) => _buildDigitBox(i)),
                ),
              ),  
              const SizedBox(height: 16),  

              // ── Attempts & Error ──────────────────────────  
              if (!_isBlocked)  
                Row(  
                  mainAxisAlignment: MainAxisAlignment.center,  
                  children: List.generate(3, (i) => Padding(  
                    padding: const EdgeInsets.symmetric(horizontal: 3),  
                    child: Icon(  
                      i < _attemptsLeft ? Icons.circle : Icons.circle_outlined,  
                      size: 10,  
                      color: i < _attemptsLeft ? AppTheme.success : AppTheme.border,  
                    ),  
                  )),  
                ),  
              if (_errorMessage.isNotEmpty) ...[  
                const SizedBox(height: 10),  
                Text(_errorMessage,  
                  textAlign: TextAlign.center,  
                  style: const TextStyle(color: AppTheme.dangerLight, fontSize: 13)),  
              ],  

              const SizedBox(height: 28),  

                            // ── Verify Button ──────────────────────────────
              if (!_isBlocked)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: (_isVerifying || _isExpired) ? null : _verify,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: widget.isCritical ? AppTheme.danger : Colors.orange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _isVerifying
                        ? const SizedBox(height: 18, width: 18,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Text(
                            widget.isCritical ? 'Authorize & Proceed' : 'Verify OTP',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
                ),  

              const SizedBox(height: 12),  

              // ── Resend / Return ───────────────────────────  
              Row(  
                children: [  
                  Expanded(  
                    child: TextButton(  
                      onPressed: _isExpired && !_isBlocked ? _resendOtp : null,  
                      child: Text('Resend OTP',  
                        style: TextStyle(  
                            color: _isExpired ? AppTheme.primaryLight : AppTheme.textMuted)),  
                    ),  
                  ),  
                  Expanded(  
                    child: TextButton(  
                      onPressed: () => Navigator.pushReplacementNamed(context, '/'),  
                      child: const Text('Return to Login',  
                        style: TextStyle(color: AppTheme.textMuted)),  
                    ),  
                  ),  
                ],  
              ),  

              if (_isBlocked) ...[  
                const SizedBox(height: 16),  
                SizedBox(  
                  width: double.infinity,  
                  child: ElevatedButton(  
                    onPressed: () => Navigator.pushReplacementNamed(context, '/'),  
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.bgElevated),  
                    child: const Text('Return to Login'),  
                  ),  
                ),  
              ],  
            ],  
          ),  
        ),  
      ),  
    ),  
  ),  
);

}

Widget _buildDigitBox(int index) {
  return Flexible(
    child: Container(
      height: 56,
      constraints: const BoxConstraints(maxWidth: 46),
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _focusNodes[index].hasFocus
              ? (widget.isCritical ? AppTheme.dangerLight : Colors.orange)
              : AppTheme.border,
          width: _focusNodes[index].hasFocus ? 2 : 1,
        ),
      ),
      child: TextField(
        controller: _digitControllers[index],
        focusNode: _focusNodes[index],
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        maxLength: 1,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.textMain),
        decoration: const InputDecoration(counterText: '', border: InputBorder.none),
        onChanged: (val) {
          if (val.isNotEmpty && index < 5) {
            _focusNodes[index + 1].requestFocus();
          } else if (val.isEmpty && index > 0) {
            _focusNodes[index - 1].requestFocus();
          }
          if (index == 5 && val.isNotEmpty) _verify();
        },
      ),
    ),
  );
}
}