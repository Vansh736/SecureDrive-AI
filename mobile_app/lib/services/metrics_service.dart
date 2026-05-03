import 'dart:math';

class MetricsService {
  // Simulates capturing system/device metrics
  static int getUnusualTimeAccess() {
    final hour = DateTime.now().hour;
    // Condition: Risk = 1 if outside 9 AM to 5 PM
    if (hour < 9 || hour > 17) {
      return 1;
    }
    return 0;
  }

  static int generateIpReputationScore() {
    // Generate a random mock score between 0 and 100
    return Random().nextInt(101);
  }

  static int getDeviceTrustScore() {
    // Random mock trust score (1 for known device, 0 for unknown)
    return Random().nextBool() ? 1 : 0;
  }

  static int getSessionDuration(DateTime startTime) {
    return DateTime.now().difference(startTime).inSeconds;
  }
}
