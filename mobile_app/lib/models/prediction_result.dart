/// prediction_result.dart
///
/// Maps the standardized /predict response from backend.
/// Backend-controlled fields (require_otp, reason_type, user_type, tolerance_used)
/// are authoritative — Flutter MUST NOT recompute or override these.

class PredictionResult {
  // ── Core ──────────────────────────────────────────────────────────────────
  final int    prediction;   // 0 = Normal, 1 = Intrusion
  final String result;       // "Normal Traffic" | "Intrusion Traffic"
  final double confidence;
  final String riskLevel;    // Low | Medium | High | Critical
  final String triggerReason;

  // ── Standardized OTP Decision Fields (§6 spec) ────────────────────────────
  final bool   requireOtp;       // Backend sole authority — do not override
  final String reasonType;       // "step_up" | "critical"
  final int    ttlSeconds;       // OTP validity from backend
  final bool   isAnomaly;        // Behavioral engine result
  final String userType;         // "stable" | "unstable" | "learning" | "night_rule"
  final double? toleranceUsed;   // hours tolerance applied (null during learning)

  // ── RF Layer ──────────────────────────────────────────────────────────────
  final int    rfPrediction;
  final String rfResult;
  final double rfConfidence;

  // ── Behavioral (IF) Layer ─────────────────────────────────────────────────
  final bool   ifIsAnomaly;
  final bool   ifNeedsData;
  final int    ifSessionCount;
  final double ifAnomalyScore;
  final String ifMessage;

  // ── Backward-compat fields ────────────────────────────────────────────────
  final bool   otpRequired;   // same as requireOtp — kept for existing screens
  final String action;        // "allow" | "otp_required"
  final bool   isSafeLearning;
  final String? learningBlockedReason;

  PredictionResult({
    required this.prediction,
    required this.result,
    required this.confidence,
    required this.riskLevel,
    required this.triggerReason,
    required this.requireOtp,
    required this.reasonType,
    required this.ttlSeconds,
    required this.isAnomaly,
    required this.userType,
    this.toleranceUsed,
    required this.rfPrediction,
    required this.rfResult,
    required this.rfConfidence,
    required this.ifIsAnomaly,
    required this.ifNeedsData,
    required this.ifSessionCount,
    required this.ifAnomalyScore,
    required this.ifMessage,
    this.isSafeLearning = false,
    this.learningBlockedReason,
    bool? otpRequired,
    String? action,
  })  : otpRequired = otpRequired ?? requireOtp,
        action      = action ?? (requireOtp ? 'otp_required' : 'allow');

  factory PredictionResult.fromJson(Map<String, dynamic> json) {
    final requireOtp = json['require_otp'] ?? json['otp_required'] ?? false;
    return PredictionResult(
      // Core
      prediction:    json['prediction']    ?? 0,
      result:        json['result']        ?? 'Normal Traffic',
      confidence:    (json['confidence']   ?? 0.0).toDouble(),
      riskLevel:     json['risk_level']    ?? 'Low',
      triggerReason: json['trigger_reason'] ?? 'Normal',

      // Standardized OTP fields (backend-controlled)
      requireOtp:     requireOtp as bool,
      reasonType:     json['reason_type']   ?? 'step_up',
      ttlSeconds:     json['ttl_seconds']   ?? 300,
      isAnomaly:      json['is_anomaly']    ?? json['if_is_anomaly'] ?? false,
      userType:       json['user_type']     ?? json['if_user_type'] ?? 'learning',
      toleranceUsed:  json['tolerance_used'] != null
                        ? (json['tolerance_used'] as num).toDouble()
                        : null,

      // RF layer
      rfPrediction: json['rf_prediction'] ?? 0,
      rfResult:     json['rf_result']     ?? 'Normal Traffic',
      rfConfidence: (json['rf_confidence'] ?? 0.0).toDouble(),

      // Behavioral layer
      ifIsAnomaly:    json['if_is_anomaly']    ?? false,
      ifNeedsData:    json['if_needs_data']    ?? true,
      ifSessionCount: json['if_session_count'] ?? 0,
      ifAnomalyScore: (json['if_score']        ?? 0.0).toDouble(),
      ifMessage:      json['if_message']       ?? '',

      isSafeLearning: json['is_safe_learning'] ?? false,
      learningBlockedReason: json['learning_blocked_reason'],

      // Backward compat
      otpRequired: requireOtp as bool,
      action:      json['action'] ?? (requireOtp ? 'otp_required' : 'allow'),
    );
  }

  Map<String, dynamic> toJson() => {
    'prediction':    prediction,
    'result':        result,
    'confidence':    confidence,
    'risk_level':    riskLevel,
    'trigger_reason':triggerReason,
    'require_otp':   requireOtp,
    'reason_type':   reasonType,
    'ttl_seconds':   ttlSeconds,
    'is_anomaly':    isAnomaly,
    'user_type':     userType,
    'tolerance_used':toleranceUsed,
    'rf_prediction': rfPrediction,
    'rf_result':     rfResult,
    'rf_confidence': rfConfidence,
    'if_is_anomaly': ifIsAnomaly,
    'if_needs_data': ifNeedsData,
    'if_session_count': ifSessionCount,
    'if_score':      ifAnomalyScore,
    'if_message':    ifMessage,
    'is_safe_learning': isSafeLearning,
    'learning_blocked_reason': learningBlockedReason,
    'otp_required':  otpRequired,
    'action':        action,
  };
}
