import 'package:flutter/material.dart';
import '../models/prediction_result.dart';
import '../services/auth_service.dart';
import '../services/behavioral_service.dart';
import '../services/file_service.dart';
import '../theme.dart';
import '../services/api_service.dart';
import 'package:intl/intl.dart';

class ProfileScreen extends StatefulWidget {
  final String username;
  final PredictionResult idsResult;

  const ProfileScreen({
    super.key,
    required this.username,
    required this.idsResult,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  User? _user;
  bool _isLoading = true;

  // ── Form Controllers ──────────────────────────────────
  final TextEditingController _usernameController      = TextEditingController();
  final TextEditingController _currentPassController   = TextEditingController();
  final TextEditingController _newPassController       = TextEditingController();
  final TextEditingController _confirmPassController   = TextEditingController();
  final TextEditingController _deleteConfirmController = TextEditingController();
  final TextEditingController _newEmailController      = TextEditingController();
  final TextEditingController _currentPassForEmailController = TextEditingController();

  String _currentUsername = '';

  @override
  void initState() {
    super.initState();
    _currentUsername = widget.username;
    _loadUser();
  }

  Future<void> _loadUser() async {
    final userData = await AuthService.getUserData(_currentUsername);
    if (mounted) {
      setState(() {
        _user = userData;
        _isLoading = false;
        _usernameController.text = _currentUsername;
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _currentPassController.dispose();
    _newPassController.dispose();
    _confirmPassController.dispose();
    _deleteConfirmController.dispose();
    _newEmailController.dispose();
    _currentPassForEmailController.dispose();
    super.dispose();
  }

  String _formatDate(String iso) {
    if (iso.isEmpty) return 'First Session';
    try {
      final dt = DateTime.parse(iso);
      return DateFormat('MMM dd, yyyy - hh:mm a').format(dt);
    } catch (_) {
      return 'First Session';
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionCount = widget.idsResult.ifSessionCount;
    final isActive = sessionCount >= BehavioralService.minSessions;
    final progress = (sessionCount / BehavioralService.minSessions).clamp(0.0, 1.0);
    final initials = _currentUsername.isNotEmpty ? _currentUsername[0].toUpperCase() : '?';

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (bool didPop, dynamic result) {
        if (didPop) return;
        Navigator.pop(context, _currentUsername);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context, _currentUsername),
          ),
          title: const Text('Account Settings', style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Avatar & Identity ─────────────────────────────
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 90, height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [AppTheme.primary, AppTheme.primaryLight],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(color: AppTheme.primary.withOpacity(0.3), blurRadius: 20, spreadRadius: 2),
                          ],
                        ),
                        child: Center(
                          child: Text(initials,
                            style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: Colors.white)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(_currentUsername,
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textMain)),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20, color: AppTheme.primaryLight),
                            onPressed: _showEditUsername,
                          ),
                        ],
                      ),
                      Text(_user?.email ?? 'No email bound',
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                    ],
                  ),
                ),
                
                const SizedBox(height: 32),
                const Text('SECURITY STATUS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textMuted, letterSpacing: 1)),
                const SizedBox(height: 12),
                _buildInfoCard(
                  icon: isActive ? Icons.verified_user : Icons.pending_actions,
                  label: 'Identity Risk Baseline',
                  value: isActive ? 'FULL PROTECTION ACTIVE' : 'LEARNING MODE',
                  valueColor: isActive ? AppTheme.success : Colors.orange,
                ),

                const SizedBox(height: 32),
                const Text('ACCOUNT MANAGEMENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textMuted, letterSpacing: 1)),
                const SizedBox(height: 12),

                _buildActionTile(
                  icon: Icons.lock_outline,
                  title: 'Change Password',
                  subtitle: 'Update your security credentials — OTP required',
                  onTap: _showChangePassword,
                ),
                const SizedBox(height: 12),
                _buildActionTile(
                  icon: Icons.email_outlined,
                  title: 'Change Email',
                  subtitle: 'Update OTP delivery address — OTP required',
                  onTap: _showChangeEmail,
                ),
                const SizedBox(height: 12),
                _buildActionTile(
                  icon: Icons.refresh,
                  title: 'Reset AI Baseline',
                  subtitle: 'Fix timezone & schedule anomalies',
                  onTap: () => _confirmReset(context),
                ),
                const SizedBox(height: 12),
                _buildActionTile(
                  icon: Icons.delete_forever,
                  title: 'Delete Account',
                  subtitle: 'Permanently wipe all cloud data — OTP required',
                  color: AppTheme.dangerLight,
                  onTap: _showDeleteAccount,
                ),

                const SizedBox(height: 40),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () => Navigator.pushReplacementNamed(context, '/'),
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Logout Session'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                      foregroundColor: AppTheme.textMuted,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
      ), // close Scaffold
    ); // close PopScope
  }

  Widget _buildActionTile({required IconData icon, required String title, required String subtitle, required VoidCallback onTap, Color? color}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.bgElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: (color ?? AppTheme.primary).withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: color ?? AppTheme.primaryLight, size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: color ?? AppTheme.textMain)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  // ── Username Edit ──────────────────────────────────────────────
  void _showEditUsername() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.bgSurface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 24, right: 24, top: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Change Username', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Updating your name will also move your cloud file directory. No files will be lost.', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 24),
            TextField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: 'New Username',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _handleUpdateUsername,
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16), backgroundColor: AppTheme.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                child: const Text('Update Identity', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Future<void> _handleUpdateUsername() async {
    final newName = _usernameController.text.trim();
    if (newName.isEmpty || newName == _currentUsername) {
      Navigator.pop(context);
      return;
    }

    setState(() => _isLoading = true);
    Navigator.pop(context);

    // 1. Rename physical directory & metadata
    final dirOk = await FileService.renameUserDirectory(_currentUsername, newName);
    if (!dirOk) {
       _showError('Failed to migrate cloud files. Operation aborted.');
       setState(() => _isLoading = false);
       return;
    }

    // 2. Update Auth service
    final authOk = await AuthService.updateUsername(_currentUsername, newName);
    if (!authOk) {
       _showError('Username change failed. Please try a different name.');
       setState(() => _isLoading = false);
       return;
    }

    setState(() {
      _currentUsername = newName;
      _isLoading = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile updated successfully!')));
  }

  // ── Password Change ───────────────────────────────────────────
  void _showChangePassword() {
    _currentPassController.clear();
    _newPassController.clear();
    _confirmPassController.clear();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.bgSurface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 24, right: 24, top: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Security Update', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Changing your password requires current-pass verification and a final OTP check.', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 24),
            TextField(
              controller: _currentPassController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Current Password',
                prefixIcon: Icon(Icons.lock_outline),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _newPassController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New Password',
                prefixIcon: Icon(Icons.vpn_key_outlined),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _confirmPassController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm New Password',
                prefixIcon: Icon(Icons.done_all),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _handlePasswordOtpRequest,
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16), backgroundColor: Colors.orange, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                child: const Text('Verify & Request OTP', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Future<void> _handlePasswordOtpRequest() async {
    final current = _currentPassController.text;
    final next    = _newPassController.text;
    final confirm = _confirmPassController.text;

    if (next.length < 6)    { _showError('New password must be at least 6 characters.'); return; }
    if (next != confirm)    { _showError('Passwords do not match.'); return; }

    final verify = await AuthService.verifyPassword(_currentUsername, current);
    if (!verify) { _showError('Current password incorrect.'); return; }

    Navigator.pop(context);
    setState(() => _isLoading = true);

    try {
      final meta = await ApiService.requestOtpWithMeta(
        _currentUsername, _user?.email ?? '',
        'Request to change account password',
        action: 'password_change',   // backend maps → reason_type: 'critical'
      );
      if (!mounted) return;

      Navigator.pushNamed(context, '/otp', arguments: {
        'username':      _currentUsername,
        'email':         _user?.email ?? '',
        'session_id':    meta['session_id'],
        'ttl_seconds':   meta['ttl_seconds'] ?? 300,
        'is_critical':   meta['is_critical'] ?? true,  // backend decided
        'reason':        'Final authorization for password update',
        'result':        widget.idsResult,
        'actionType':    'password_change',
        'actionPayload': next,
      });
    } catch (e) {
      _showError('OTP error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Email Change ────────────────────────────────────────
  void _showChangeEmail() {
    _newEmailController.clear();
    _currentPassForEmailController.clear();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.bgSurface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 24, right: 24, top: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: AppTheme.dangerLight, size: 20),
                const SizedBox(width: 8),
                const Text('Change Email', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Changing your email updates where OTPs are delivered. Your current password is required, followed by an OTP to confirm.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _newEmailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'New Email Address',
                prefixIcon: Icon(Icons.email_outlined),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _currentPassForEmailController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm with Current Password',
                prefixIcon: Icon(Icons.lock_outline),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(color: AppTheme.textMain),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _handleEmailOtpRequest,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                  backgroundColor: AppTheme.dangerLight,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Verify & Request OTP', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Future<void> _handleEmailOtpRequest() async {
    final newEmail = _newEmailController.text.trim();
    final password = _currentPassForEmailController.text;

    if (newEmail.isEmpty || !newEmail.contains('@')) {
      _showError('Please enter a valid email address.');
      return;
    }
    final verify = await AuthService.verifyPassword(_currentUsername, password);
    if (!verify) { _showError('Current password incorrect.'); return; }

    Navigator.pop(context);
    setState(() => _isLoading = true);

    try {
      final meta = await ApiService.requestOtpWithMeta(
        _currentUsername,
        _user?.email ?? '',
        'Email address change to: $newEmail',
        action: 'email_change',   // backend maps → reason_type: 'critical'
      );
      if (!mounted) return;

      Navigator.pushNamed(context, '/otp', arguments: {
        'username':      _currentUsername,
        'email':         _user?.email ?? '',
        'session_id':    meta['session_id'],
        'ttl_seconds':   meta['ttl_seconds'] ?? 300,
        'is_critical':   meta['is_critical'] ?? true,  // backend decided
        'reason':        'Authorize email change to $newEmail',
        'result':        widget.idsResult,
        'actionType':    'email_change',
        'actionPayload': newEmail,
      });
    } catch (e) {
      _showError('OTP error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Account Deletion ──────────────────────────────────────────
  void _showDeleteAccount() {
    _deleteConfirmController.clear();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.bgSurface,
        title: const Text('Delete Your Account?', style: TextStyle(color: AppTheme.dangerLight, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('This will permanently delete your identity, all cloud files, and behavioral baseline. This cannot be undone.', style: TextStyle(color: AppTheme.textMuted)),
            const SizedBox(height: 16),
            const Text('Type "DELETE" below to proceed to OTP verification.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: _deleteConfirmController,
              decoration: const InputDecoration(
                labelText: 'Type DELETE',
                prefixIcon: Icon(Icons.warning_amber),
                border: OutlineInputBorder(),
              ),
              style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.dangerLight),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep My Account')),
          ElevatedButton(
            onPressed: () {
              if (_deleteConfirmController.text.toUpperCase() == 'DELETE') {
                Navigator.pop(ctx);
                _handleDeleteOtpRequest();
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            child: const Text('Identify & Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleDeleteOtpRequest() async {
    setState(() => _isLoading = true);
    try {
      final meta = await ApiService.requestOtpWithMeta(
        _currentUsername,
        _user?.email ?? '',
        'CRITICAL: Permanent Account Deletion Request',
        action: 'delete_account',  // backend maps → reason_type: 'critical'
      );
      if (!mounted) return;

      Navigator.pushNamed(context, '/otp', arguments: {
        'username':    _currentUsername,
        'email':       _user?.email ?? '',
        'session_id':  meta['session_id'],
        'ttl_seconds': meta['ttl_seconds'] ?? 300,
        'is_critical': meta['is_critical'] ?? true,  // backend decided
        'reason':      'Final proof of ownership before permanent account wipe',
        'result':      widget.idsResult,
        'actionType':  'delete_account',  // CORRECT — matches backend CRITICAL_ACTIONS
      });
    } catch (e) {
      _showError('OTP error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: AppTheme.danger));
  }

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.bgSurface,
        title: const Text('Reset AI Learning?', style: TextStyle(color: AppTheme.textMain)),
        content: const Text('This will wipe your current behavioral baseline so the AI can relearn your schedule using your phone\'s local time. Recommended to fix timezone issues.', style: TextStyle(color: AppTheme.textMuted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true), 
            child: const Text('Reset Now', style: TextStyle(color: AppTheme.dangerLight))
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (!mounted) return;
      setState(() => _isLoading = true);
      // Single call to wipe everything (Local + Cloud)
      final ok = await ApiService.resetUserBaseline(widget.username);
      
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ok ? 'AI Baseline Reset Successfully!' : 'Failed to reach server, but local history cleared.'))
        );
        // Return to login to start "Learning Phase" fresh
        Navigator.pushReplacementNamed(context, '/');
      }
    }
  }

  Widget _buildInfoCard({required IconData icon, required String label, required String value, Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.textMuted, size: 20),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted, letterSpacing: 0.5)),
                const SizedBox(height: 4),
                Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: valueColor ?? AppTheme.textMain)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
