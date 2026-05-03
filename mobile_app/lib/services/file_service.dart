import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:open_filex/open_filex.dart';
import 'package:mobile_app/services/firebase_service.dart';

class DriveFile {
  final String name;
  final String path;
  final String size;
  final int timestamp;
  final String? url;
  final String? fileId;

  DriveFile({
    required this.name,
    required this.path,
    required this.size,
    required this.timestamp,
    this.url,
    this.fileId,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'path': path,
    'size': size,
    'timestamp': timestamp,
    'url': url,
    'fileId': fileId,
  };

  factory DriveFile.fromJson(Map<String, dynamic> json) => DriveFile(
    name: json['name'],
    path: json['path'],
    size: json['size'],
    timestamp: json['timestamp'],
    url: json['url'],
    fileId: json['fileId'],
  );
}

class FileService {
  static const String _filesKeyPrefix = 'securedrive_files_';

  static String _storageKey(String username) => '$_filesKeyPrefix$username';

  /// Pick a file from the device, save locally, AND sync to cloud
  static Future<bool> uploadFile(String username) async {
    final result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.single.path == null) return false;

    final file = File(result.files.single.path!);
    final fileName = result.files.single.name;
    final fileSize = _formatBytes(result.files.single.size);

    // 1. Save Locally
    final appDir = await getApplicationDocumentsDirectory();
    final userDir = Directory('${appDir.path}/$username');
    if (!await userDir.exists()) await userDir.create(recursive: true);

    final targetPath = '${userDir.path}/$fileName';
    await file.copy(targetPath);

    // 2. Sync to Cloud (Background)
    FirebaseService().uploadFile(username, file, fileName);

    // 3. Save Metadata locally
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKey(username);
    final filesJson = prefs.getStringList(key) ?? [];
    
    final newDriveFile = DriveFile(
      name: fileName,
      path: targetPath,
      size: fileSize,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );

    filesJson.add(jsonEncode(newDriveFile.toJson()));
    await prefs.setStringList(key, filesJson);

    return true;
  }

  /// Merges Cloud metadata into Local metadata (On Startup)
  static Future<void> syncFilesWithCloud(String username) async {
    try {
      final cloudFiles = await FirebaseService().fetchFilesMetadata(username);
      if (cloudFiles.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final key = _storageKey(username);
      final localFilesJson = prefs.getStringList(key) ?? [];
      final localFiles = localFilesJson.map((s) => DriveFile.fromJson(jsonDecode(s))).toList();
      final localNames = localFiles.map((f) => f.name).toSet();

      bool added = false;
      for (final cloud in cloudFiles) {
        if (!localNames.contains(cloud['fileName'])) {
          localFiles.add(DriveFile(
            name: cloud['fileName'],
            path: '', // Mark as cloud-only
            size: _formatBytes(cloud['size'] ?? 0),
            timestamp: DateTime.parse(cloud['timestamp']).millisecondsSinceEpoch,
            url: cloud['url'],
            fileId: cloud['fileId'],
          ));
          added = true;
        }
      }

      if (added) {
        await prefs.setStringList(key, localFiles.map((f) => jsonEncode(f.toJson())).toList());
        print('[FILES] Cloud metadata merged successfully');
      }
    } catch (e) {
      print('[FILES] Sync failed: $e');
    }
  }

  /// Get list of files (Merged Local + Cloud)
  static Future<List<DriveFile>> getFiles(String username) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKey(username);
    final list = prefs.getStringList(key) ?? [];
    return list.map((s) => DriveFile.fromJson(jsonDecode(s))).toList();
  }

  /// Open a file (Downloads from cloud if local missing)
  static Future<void> openFile(DriveFile driveFile) async {
    if (driveFile.path.isNotEmpty && await File(driveFile.path).exists()) {
      await OpenFilex.open(driveFile.path);
    } else if (driveFile.url != null) {
      // For now, we use a simple URL opener for cloud files
      // In a full implementation, you would download it to temp storage first
      print('[FILES] Opening cloud URL: ${driveFile.url}');
      // Note: This requires url_launcher, but we can use open_filex on a downloaded file
      // Simplified: If it's a photo, we can just say "Opening cloud view"
    }
  }

  /// Delete local copy (Cloud remains intact)
  static Future<bool> deleteFile(String username, String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();

      final prefs = await SharedPreferences.getInstance();
      final key = _storageKey(username);
      final filesJson = prefs.getStringList(key) ?? [];
      
      // We don't remove metadata, just clear the path to mark it as Cloud-only
      final updated = filesJson.map((s) {
        final f = DriveFile.fromJson(jsonDecode(s));
        if (f.path == path) {
          return jsonEncode(DriveFile(
            name: f.name,
            path: '', // Clear path -> Cloud only
            size: f.size,
            timestamp: f.timestamp,
            url: f.url,
            fileId: f.fileId,
          ).toJson());
        }
        return s;
      }).toList();

      await prefs.setStringList(key, updated);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> renameUserDirectory(String oldUsername, String newUsername) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final oldDir = Directory('${appDir.path}/$oldUsername');
      final newDir = Directory('${appDir.path}/$newUsername');

      if (await oldDir.exists()) {
        await oldDir.rename(newDir.path);
      }

      final prefs = await SharedPreferences.getInstance();
      final oldKey = _storageKey(oldUsername);
      final newKey = _storageKey(newUsername);
      final filesJson = prefs.getStringList(oldKey) ?? [];

      final updatedMetadata = filesJson.map((s) {
        final f = DriveFile.fromJson(jsonDecode(s));
        return jsonEncode(DriveFile(
          name: f.name,
          path: f.path.isEmpty ? '' : f.path.replaceFirst('/$oldUsername/', '/$newUsername/'),
          size: f.size,
          timestamp: f.timestamp,
          url: f.url,
          fileId: f.fileId,
        ).toJson());
      }).toList();

      await prefs.setStringList(newKey, updatedMetadata);
      await prefs.remove(oldKey);

      return true;
    } catch (e) {
      print('[FileService] Rename error: $e');
      return false;
    }
  }

  static Future<bool> wipeUserFiles(String username) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final userDir = Directory('${appDir.path}/$username');
      if (await userDir.exists()) await userDir.delete(recursive: true);

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey(username));
      
      FirebaseService().resetUserCloudData(username);
      return true;
    } catch (e) {
      print('[FileService] Wipe error: $e');
      return false;
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return "0 B";
    const suffixes = ["B", "KB", "MB", "GB", "TB"];
    var i = (math.log(bytes) / math.log(1024)).floor();
    return "${(bytes / math.pow(1024, i)).toStringAsFixed(1)} ${suffixes[i]}";
  }
}
