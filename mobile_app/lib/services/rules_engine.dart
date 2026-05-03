import '../models/prediction_result.dart';

class RulesEngine {
  static String calculateBehaviorRisk(int unusualTime, int failedLogins, int ipReputation, int deviceTrust) {
    if (ipReputation < 40 && failedLogins >= 2) {
      return "High";
    }
    if (unusualTime == 1 || deviceTrust == 0 || ipReputation < 70) {
      return "Medium";
    }
    return "Low";
  }

  static PredictionResult evaluate(String mlResult, String behaviorRisk) {
    String finalDecision = "✅ Normal Activity";

    if (mlResult == "Intrusion" || behaviorRisk == "High") {
      finalDecision = "🚨 Intrusion Detected";
    } else if (mlResult == "Suspicious" && behaviorRisk == "Low") {
      finalDecision = "⚠️ Suspicious";
    } else if (mlResult == "Normal" && behaviorRisk == "Medium") {
      finalDecision = "⚠️ Suspicious";
    } else if (mlResult == "Suspicious" && behaviorRisk == "Medium") {
      finalDecision = "⚠️ Suspicious";
    }
    
    // Hard overrides
    if (mlResult == "Normal" && behaviorRisk == "Low") {
      finalDecision = "✅ Normal Activity";
    } else if (mlResult == "Normal" && behaviorRisk == "High") {
        finalDecision = "🚨 Intrusion Detected";
    }

    return PredictionResult(
      mlResult: mlResult,
      behaviorRisk: behaviorRisk,
      finalDecision: finalDecision,
    );
  }
}
