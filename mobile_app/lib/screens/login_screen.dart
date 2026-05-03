import 'package:flutter/material.dart';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  bool _isLoading = false;
  bool _isRegisterMode = false;

  void _toggleMode() {
    setState(() => _isRegisterMode = !_isRegisterMode);
  }

  void _showIpConfig() {
    final ipController = TextEditingController(text: ApiService.backendIp);
    double currentOffset = ApiService.testOffsetMinutes.toDouble();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: AppTheme.bgElevated,
              title: const Text('Backend & Test Config'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Enter local IP address:', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ipController,
                    decoration: const InputDecoration(
                      labelText: 'IPv4 Address',
                      hintText: 'e.g. 192.168.1.10',
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text('Test Time Offset (Minutes):', style: TextStyle(fontSize: 14)),
                  Text(
                    '+${currentOffset.toInt()} min (Simulated: ${ApiService.getNow().add(Duration(minutes: (currentOffset - ApiService.testOffsetMinutes).toInt())).hour.toString().padLeft(2, '0')}:${ApiService.getNow().add(Duration(minutes: (currentOffset - ApiService.testOffsetMinutes).toInt())).minute.toString().padLeft(2, '0')})',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
                  ),
                  Slider(
                    value: currentOffset,
                    min: 0,
                    max: 120,
                    divisions: 120,
                    label: currentOffset.round().toString(),
                    onChanged: (val) {
                      setStateDialog(() => currentOffset = val);
                    },
                  ),
                  const Text('Use this to instantly simulate future logins for anomaly testing without waiting.', style: TextStyle(fontSize: 10, color: Colors.grey)),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      ApiService.backendIp = ipController.text.trim();
                      ApiService.testOffsetMinutes = currentOffset.toInt();
                    });
                    Navigator.pop(context);
                    _testConnection();
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          }
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    // Verify connection on startup
    _testConnection();
  }

  Future<void> _testConnection() async {
    try {
      final res = await http.get(Uri.parse(ApiService.baseUrl)).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        print('[CONFIG] Backend is ONLINE at ${ApiService.baseUrl}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ Backend Unreachable at ${ApiService.backendIp}'),
            backgroundColor: Colors.orange.shade900,
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'SETUP', onPressed: _showIpConfig),
          ),
        );
      }
    }
  }

  Future<void> _handleAuth() async {
    final user  = _userController.text.trim();
    final pass  = _passController.text.trim();
    final email = _emailController.text.trim();
    if (user.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter all details')));
      return;
    }

    setState(() => _isLoading = true);

    try {
      if (_isRegisterMode) {
        if (email.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email is required for registration')));
          return;
        }
        // --- Registration ---
        final success = await AuthService.register(user, pass, email: email);
        if (!success) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User already exists')));
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Registration successful! Please login.')));
        setState(() => _isRegisterMode = false);
      } else {
        // --- Login ---
        final loggedInUser = await AuthService.loginUser(user, pass);
        if (loggedInUser == null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid username or password')));
          return;
        }

        // 1. Fetch real-time IP reputation
        final ipRep = await ApiService.fetchIPReputation();
        
        // 2. Build full behavior payload using Simulated Time
        final simulatedTime = ApiService.getNow();
        final hour = simulatedTime.hour;
        final unusual = (hour < 7 || hour > 22) ? 1 : 0;
        
        final DEMO_ATTACKERS = ['attacker', 'hacker', 'test-alert', 'intruder'];
        Map<String, dynamic> payload;

        if (DEMO_ATTACKERS.contains(user.toLowerCase())) {
          payload = {
            'network_packet_size': 9500, 'protocol_type': 0, 'login_attempts': 15,
            'session_duration': 0.1, 'encryption_used': 0, 'ip_reputation_score': 0.05,
            'failed_logins': 10, 'browser_type': 0, 'unusual_time_access': 1,
            '_hour': 3, '_day': simulatedTime.weekday, '_browser': 0, '_ip_rep': 0.05,
          };
        } else {
          payload = {
            'network_packet_size': unusual == 1 ? Random().nextInt(3000) + 2000 : Random().nextInt(400) + 300,
            'protocol_type': 1, 'login_attempts': 1, 'session_duration': Random().nextDouble() * 7 + 1,
            'encryption_used': 1, 'ip_reputation_score': ipRep, 'failed_logins': 0,
            'browser_type': 1, 'unusual_time_access': unusual,
            '_hour': hour, '_minute': simulatedTime.minute, '_day': simulatedTime.weekday, '_browser': 1, '_ip_rep': ipRep,
          };
        }

        if (!mounted) return;
        print('[AUTH] Navigating to Security Check for $user with payload: $payload');
        Navigator.pushReplacementNamed(context, '/security_check', arguments: {
          'username': user,
          'email': loggedInUser.email,   // pass email for OTP
          'payload': payload,
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Auth Error: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, color: AppTheme.primaryLight),
            onPressed: _showIpConfig,
          ),
          const SizedBox(width: 8),
        ],
      ),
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
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 48),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.12),
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
                  ),
                  child: Icon(Icons.cloud, size: 48, color: AppTheme.primary),
                ),
                const SizedBox(height: 24),
                Text('SecureDrive', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 8),
                Text(_isRegisterMode ? 'Create your secure account' : 'AI-Protected Cloud Storage', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 12),
                
                // IP Configuration - CRITICAL for physical device
                TextButton.icon(
                  onPressed: _showIpConfig, 
                  icon: const Icon(Icons.settings, size: 16, color: AppTheme.primaryLight),
                  label: Text('Server: ${ApiService.backendIp}', style: const TextStyle(fontSize: 12, color: AppTheme.primaryLight)),
                ),

                const SizedBox(height: 28),
                
                TextField(
                  controller: _userController,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    prefixIcon: const Icon(Icons.person),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _passController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (_isRegisterMode) ...[  
                  const SizedBox(height: 16),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'Email (for OTP verification)',
                      prefixIcon: const Icon(Icons.email),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
                
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _handleAuth,
                    child: _isLoading 
                      ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2)
                      : Text(_isRegisterMode ? 'Create Account' : 'Sign In Securely'),
                  ),
                ),
                
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _isLoading ? null : _toggleMode,
                  child: Text(_isRegisterMode ? 'Already have an account? Login' : 'Need an account? Register Now', 
                    style: const TextStyle(color: AppTheme.primaryLight)),
                ),
                
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.security, color: AppTheme.primaryLight, size: 16),
                    const SizedBox(width: 8),
                    Text('Two-Layer Hybrid IDS Active', style: TextStyle(color: AppTheme.primaryLight, fontWeight: FontWeight.w600, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
