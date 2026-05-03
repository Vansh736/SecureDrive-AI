import 'package:flutter/material.dart';
import 'theme.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/security_check_screen.dart';
import 'screens/alert_screen.dart';
import 'screens/otp_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/behavior_insights_screen.dart';
import 'models/prediction_result.dart';

import 'package:firebase_core/firebase_core.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const SecureDriveApp());
}

class SecureDriveApp extends StatelessWidget {
  const SecureDriveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SecureDrive',
      theme: AppTheme.dark,
      initialRoute: '/',
      onGenerateRoute: (settings) {
        if (settings.name == '/') {
          return MaterialPageRoute(builder: (_) => const LoginScreen());
        }
        if (settings.name == '/security_check') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => SecurityCheckScreen(
              username: args['username'],
              email: args['email'] ?? '',
              behaviorPayload: args['payload'],
            ),
          );
        }
        if (settings.name == '/dashboard') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => DashboardScreen(
              username: args['username'],
              idsResult: args['result'],
            ),
          );
        }
        if (settings.name == '/alert') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => AlertScreen(
              username: args['username'],
              idsResult: args['result'],
              alertStatus: args['alertStatus'] ?? 'DirectBlock', // default
            ),
          );
        }
        if (settings.name == '/otp') {
          final args = settings.arguments as Map<String, dynamic>;
          final behaviorPayload = (args['behavior_payload'] ?? args['behaviorPayload'] ?? <String, dynamic>{}) as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => OtpScreen(
              username:        args['username'],
              email:           args['email'] ?? '',
              sessionId:       args['session_id'],
              reason:          args['reason'] ?? 'Verification required',
              idsResult:       args['result'],
              actionType:      args['actionType'] ?? 'login',
              actionPayload:   args['actionPayload'],
              behaviorPayload: behaviorPayload,
              ttlSeconds:      args['ttl_seconds'] ?? 300,
              isCritical:      args['is_critical'] ?? false,
            ),
          );
        }

        if (settings.name == '/behavior_insights') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => BehaviorInsightsScreen(
              username: args['username'],
            ),
          );
        }
        if (settings.name == '/profile') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder: (_) => ProfileScreen(
              username: args['username'],
              idsResult: args['result'],
            ),
          );
        }
        return null;
      },
    );
  }
}

