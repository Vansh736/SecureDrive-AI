import 'package:flutter/material.dart';
import '../models/prediction_result.dart';
import '../services/api_service.dart';
import '../widgets/sync_status_indicator.dart';
import '../services/behavioral_service.dart';
import '../services/file_service.dart';
import '../theme.dart';

class DashboardScreen extends StatefulWidget {
  final String username;
  final PredictionResult idsResult;

  const DashboardScreen({
    super.key,
    required this.username,
    required this.idsResult,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late int _sessionCount;
  late String _currentUsername;
  List<DriveFile> _files = [];
  bool _isLoadingFiles = true;

  @override
  void initState() {
    super.initState();
    _currentUsername = widget.username;
    _sessionCount = widget.idsResult.ifSessionCount;
    _loadFiles(isSilent: true);
    _checkSafeLearning();
    
    // If count is 0, double check with the server history
    if (_sessionCount == 0) {
      _fetchUpdatedSessionCount();
    }

    // Fetch latest sessions from backend
    _fetchUpdatedSessionCount();

    FileService.syncFilesWithCloud(_currentUsername).then((_) {
      if (mounted) _loadFiles();
    });
  }

  Future<void> _refreshData() async {
     await _loadFiles(isSilent: false);
     final sessions = await BehavioralService.getSessions(_currentUsername);
     if (mounted) {
       setState(() {
         _sessionCount = sessions.length;
       });
     }
  }

  Future<void> _fetchUpdatedSessionCount() async {
    try {
      final sessions = await ApiService.fetchAllSessions(_currentUsername);
      if (mounted) {
        setState(() => _sessionCount = sessions.length);
      }
    } catch (e) {
      print('Failed to fetch updated session count: $e');
    }
  }

  Future<void> _loadFiles({bool isSilent = false}) async {
    if (!mounted) return;
    setState(() => _isLoadingFiles = true);
    
    try {
      final files = await FileService.getFiles(_currentUsername);
      if (!mounted) return;
      setState(() {
        _files = files;
        _isLoadingFiles = false;
      });
      if (!isSilent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Files updated successfully'), duration: Duration(seconds: 1)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingFiles = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to fetch files: $e'), backgroundColor: AppTheme.danger),
      );
    }
  }



  Future<void> _handleUpload() async {
    final success = await FileService.uploadFile(_currentUsername);
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('File uploaded successfully!')));
      _loadFiles();
    }
  }

  Future<void> _handleDelete(DriveFile file) async {
    final success = await FileService.deleteFile(_currentUsername, file.path);
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Local copy deleted. Still available in Cloud.')));
      _loadFiles();
    }
  }

  void _checkSafeLearning() {
    if (!widget.idsResult.isSafeLearning) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.bgElevated,
            content: Text(
              'Safe-Learning: Session not added to profile — Reason: ${widget.idsResult.learningBlockedReason ?? "Unknown"}',
              style: const TextStyle(color: AppTheme.primaryLight, fontSize: 13),
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0, 
        title: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            children: [
              const Icon(Icons.cloud, color: AppTheme.primaryLight, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(_currentUsername, 
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textMain),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1),
              ),
              const SizedBox(width: 4),
              SyncStatusIndicator(username: _currentUsername),
              const SizedBox(width: 4),
            ],
          ),
        ),
        actions: [
          IconButton(
            constraints: const BoxConstraints(), 
            icon: _isLoadingFiles 
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryLight)) 
              : const Icon(Icons.refresh, size: 20), 
            onPressed: _isLoadingFiles ? null : _refreshData,
          ),
          IconButton(
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.person_outline, size: 22),
            onPressed: () async {
              final updatedName = await Navigator.pushNamed(context, '/profile', arguments: {
                'username': _currentUsername,
                'result': widget.idsResult,
              });
              if (updatedName != null && updatedName is String && updatedName != _currentUsername) {
                setState(() => _currentUsername = updatedName);
                _loadFiles(isSilent: true);
              }
            },
          ),
          const SizedBox(width: 4),
          IconButton(
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.logout, size: 20), 
            onPressed: () => Navigator.pushReplacementNamed(context, '/'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // AI Learning Widget
            _buildAIWidget(),
            
            const SizedBox(height: 32),
            const Text('Your Files', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            
            if (_isLoadingFiles)
              const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
            else if (_files.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(40),
                  child: Column(
                    children: [
                      Icon(Icons.folder_open, size: 48, color: AppTheme.border),
                      const SizedBox(height: 16),
                      const Text('No files yet. Tap + to upload.', style: TextStyle(color: AppTheme.textMuted)),
                    ],
                  ),
                ),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _files.length,
                itemBuilder: (context, index) {
                  final file = _files[index];
                  return _buildFileItem(file);
                },
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _handleUpload,
        backgroundColor: AppTheme.primary,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildAIWidget() {
    final isActive = _sessionCount > 0;
    final isFullyTrained = _sessionCount >= BehavioralService.minSessions;
    final progress = (_sessionCount / BehavioralService.minSessions).clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive ? AppTheme.primary.withOpacity(0.08) : Colors.orange.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: (isActive ? AppTheme.primary : Colors.orange).withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(isActive ? Icons.psychology : Icons.bolt, size: 22, color: isActive ? AppTheme.primaryLight : Colors.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Personal Behavior AI', 
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.textMain)),
                    const SizedBox(height: 2),
                    _statusBadge(isFullyTrained),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isFullyTrained 
              ? 'Your AI has learned your patterns from $_sessionCount sessions. It will now alert you if your behavior changes.'
              : 'AI is learning your patterns ($_sessionCount/${BehavioralService.minSessions}). Insights are now available.',
            style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
          ),
          const SizedBox(height: 12),
          if (!isFullyTrained) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: AppTheme.border,
                color: isActive ? AppTheme.primary : Colors.orange,
                minHeight: 4,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (isActive) ...[
            Wrap(
              spacing: 8,
              children: [
                _buildTag(Icons.access_time, 'Login Hours'),
                _buildTag(Icons.public, 'Location'),
                _buildTag(Icons.devices, 'Device'),
              ],
            ),
          ] else ...[
             const Text('No behavioral data yet. Log in to start training.', style: TextStyle(fontSize: 11, color: Colors.orange)),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/behavior_insights', arguments: {'username': _currentUsername}),
              icon: const Icon(Icons.analytics_outlined, size: 16),
              label: const Text('View Insights', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 8),
                side: BorderSide(color: (isActive ? AppTheme.primary : Colors.orange).withOpacity(0.4)),
                foregroundColor: isActive ? AppTheme.primaryLight : Colors.orange,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTag(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: AppTheme.primary.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AppTheme.primaryLight),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.primaryLight, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildFileItem(DriveFile file) {
    IconData icon = Icons.insert_drive_file;
    Color color = Colors.blueGrey;
    
    if (file.name.endsWith('.pdf')) { icon = Icons.picture_as_pdf; color = Colors.red; }
    else if (file.name.endsWith('.jpg') || file.name.endsWith('.png')) { icon = Icons.image; color = Colors.green; }
    else if (file.name.endsWith('.mp4')) { icon = Icons.movie; color = Colors.blue; }

    final isCloudOnly = file.path.isEmpty && file.url != null;

    return Stack(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          onTap: () => _handleOpenFile(file),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(isCloudOnly ? Icons.cloud_queue : icon, color: color),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(file.name, 
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppTheme.textMain),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              ),
              if (isCloudOnly)
                const Icon(Icons.cloud_done_outlined, size: 12, color: AppTheme.success),
            ],
          ),
          subtitle: Text(file.size, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
          trailing: PopupMenuButton(
            icon: const Icon(Icons.more_vert, size: 20, color: AppTheme.textMuted),
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'open', child: Text('Open File')),
              const PopupMenuItem(value: 'delete', child: Text('Delete Local Copy', style: TextStyle(color: Colors.red))),
            ],
            onSelected: (val) {
              if (val == 'open') _handleOpenFile(file);
              if (val == 'delete') _handleDelete(file);
            },
          ),
        ),
        if (_isOpeningFile && _openingFileName == file.name)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.bgBase.withOpacity(0.4),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: SizedBox(
                   width: 20, height: 20,
                   child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryLight),
                ),
              ),
            ),
          ),
      ],
    );
  }

  bool _isOpeningFile = false;
  String _openingFileName = '';

  Future<void> _handleOpenFile(DriveFile file) async {
    if (_isOpeningFile) return;
    
    setState(() {
      _isOpeningFile = true;
      _openingFileName = file.name;
    });

    try {
      await FileService.openFile(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isOpeningFile = false;
          _openingFileName = '';
        });
      }
    }
  }

  Widget _statusBadge(bool isFullyTrained) {
    final color = isFullyTrained ? AppTheme.primary : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Text(
        isFullyTrained ? 'ACTIVE' : 'LEARNING',
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5),
      ),
    );
  }
}
