import 'package:flutter/material.dart';
import '../models/prediction_result.dart';
import '../theme.dart';

class AlertScreen extends StatelessWidget {
  final String username;
  final PredictionResult idsResult;
  final String alertStatus; // DirectBlock | VerificationFailed | VerificationExpired

  const AlertScreen({
    super.key,
    required this.username,
    required this.idsResult,
    this.alertStatus = 'DirectBlock',
  });

  @override
  Widget build(BuildContext context) {
    final bool isFailure = alertStatus != 'DirectBlock';
    final Color mainColor = isFailure ? Colors.orange : AppTheme.danger;
    final Color lightColor = isFailure ? Colors.orange[300]! : AppTheme.dangerLight;
    final String title = isFailure ? 'Access Restricted' : 'Access Denied';
    final String badgeText = isFailure ? 'VERIFICATION FAILED — ${idsResult.riskLevel} RISK' : 'INTRUSION DETECTED — ${idsResult.riskLevel} RISK';
    final IconData mainIcon = isFailure ? Icons.lock_clock : Icons.security;

    final rfTriggered = idsResult.rfResult.contains('Intrusion');
    final ifTriggered = idsResult.ifIsAnomaly && !idsResult.ifNeedsData;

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
              // Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: mainColor.withOpacity(0.12),
                  border: Border.all(color: mainColor.withOpacity(0.3)),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(isFailure ? Icons.warning_amber : Icons.report_problem, size: 12, color: lightColor),
                    const SizedBox(width: 6),
                    Text(badgeText, 
                      style: TextStyle(color: lightColor, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              
              // Icon Ring
              Container(
                width: 100, height: 100,
                decoration: BoxDecoration(
                  color: mainColor.withOpacity(0.08),
                  shape: BoxShape.circle,
                  border: Border.all(color: mainColor.withOpacity(0.2), width: 2),
                ),
                child: Center(child: Icon(mainIcon, size: 48, color: mainColor)),
              ),
              
              const SizedBox(height: 24),
              Text(title, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: mainColor)),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  alertStatus == 'VerificationExpired' 
                      ? 'Step-up verification timed out. For your security, access has been restricted.'
                      : (alertStatus == 'VerificationFailed' 
                          ? 'Multiple incorrect OTP attempts detected. Access to your account is temporarily restricted.'
                          : idsResult.triggerReason),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textMuted, height: 1.5),
                ),
              ),
              
              const SizedBox(height: 40),
              
              // Hybrid Breakdown Tags
              Row(
                children: [
                  _buildLayerCard(
                    title: 'Layer 1: Global AI',
                    status: rfTriggered ? 'FLAGGED' : 'CLEAN',
                    detail: idsResult.rfResult,
                    isBad: rfTriggered,
                  ),
                  const SizedBox(width: 12),
                  _buildLayerCard(
                    title: 'Layer 2: Personal',
                    status: ifTriggered ? 'ANOMALY' : (idsResult.ifNeedsData ? 'LEARNING' : 'NORMAL'),
                    detail: idsResult.ifMessage,
                    isBad: ifTriggered,
                    isInfo: idsResult.ifNeedsData,
                  ),
                ],
              ),
              
              const SizedBox(height: 48),
              
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pushReplacementNamed(context, '/'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.bgElevated),
                  child: const Text('Return to Login'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) => AlertDialog(
                        backgroundColor: AppTheme.bgElevated,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        title: const Row(
                          children: [
                            Icon(Icons.support_agent, color: AppTheme.primaryLight),
                            SizedBox(width: 8),
                            Text('Contact Administrator', style: TextStyle(fontSize: 16, color: AppTheme.textMain)),
                          ],
                        ),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Your account has been flagged by the AI security system.',
                              style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                            const SizedBox(height: 16),
                            _infoRow(Icons.person, 'User', username),
                            _infoRow(Icons.warning_amber, 'Risk Level', idsResult.riskLevel),
                            _infoRow(Icons.info_outline, 'Reason', idsResult.triggerReason),
                            const SizedBox(height: 16),
                            const Text('Please share this information with your system administrator to restore access.',
                              style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Text('Contact Administrator', style: TextStyle(color: AppTheme.dangerLight)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLayerCard({required String title, required String status, required String detail, required bool isBad, bool isInfo = false}) {
    final color = isBad ? AppTheme.dangerLight : (isInfo ? AppTheme.primaryLight : AppTheme.success);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(status, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 4),
            Text(detail, style: const TextStyle(fontSize: 9, color: AppTheme.textMuted), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppTheme.textMuted),
          const SizedBox(width: 8),
          Text('$label: ', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          Expanded(
            child: Text(value,
              style: const TextStyle(color: AppTheme.textMain, fontSize: 12, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
