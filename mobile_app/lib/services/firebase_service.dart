import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';

class FirebaseService {
  static final FirebaseService _instance = FirebaseService._internal();
  factory FirebaseService() => _instance;
  FirebaseService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  // ── Behavioral Sync ───────────────────────────────────────────

  /// Generates a unique, deterministic ID for a session to prevent duplicates.
  String _generateSessionId(String username, double hour, String timestamp) {
    final bytes = utf8.encode('$username-$hour-$timestamp');
    return sha256.convert(bytes).toString();
  }

  /// Pushes a login session to Firestore in the background.
  Future<void> syncSessionToCloud(String username, double hour) async {
    try {
      final timestamp = DateTime.now().toIso8601String();
      final sessionId = _generateSessionId(username, hour, timestamp);
      
      await _firestore
          .collection('users')
          .doc(username)
          .collection('sessions')
          .doc(sessionId)
          .set({
        'hour': hour,
        'timestamp': timestamp,
        'syncedAt': FieldValue.serverTimestamp(),
      });
      
      print('[CLOUD] Session synced to Firestore: $hour');
    } catch (e) {
      print('[CLOUD] Failed to sync session: $e');
      // No rethrow - non-blocking as per requirements
    }
  }

  /// Fetches all sessions from Firestore for a specific user.
  Future<List<double>> fetchSessionsFromCloud(String username) async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(username)
          .collection('sessions')
          .orderBy('timestamp', descending: true)
          .get();
          
      return snapshot.docs.map((doc) => (doc.data()['hour'] as num).toDouble()).toList();
    } catch (e) {
      print('[CLOUD] Failed to fetch sessions: $e');
      return [];
    }
  }

  // ── File Storage ──────────────────────────────────────────────

  /// Uploads a file to Firebase Storage and stores metadata in Firestore.
  Future<void> uploadFile(String username, File file, String fileName) async {
    try {
      final fileId = DateTime.now().millisecondsSinceEpoch.toString();
      final ref = _storage.ref().child('users/$username/files/$fileId-$fileName');
      
      // 1. Upload to Storage
      final uploadTask = ref.putFile(file);
      print('[CLOUD] File upload started: $fileName');
      
      final snapshot = await uploadTask;
      final url = await snapshot.ref.getDownloadURL();
      
      // 2. Store metadata in Firestore
      await _firestore
          .collection('users')
          .doc(username)
          .collection('files')
          .doc(fileId)
          .set({
        'fileId': fileId,
        'fileName': fileName,
        'url': url,
        'timestamp': DateTime.now().toIso8601String(),
        'size': await file.length(),
      });
      
      print('[CLOUD] File synced successfully: $fileName');
    } catch (e) {
      print('[CLOUD] File upload failed: $e');
    }
  }

  /// Fetches file metadata from Firestore.
  Future<List<Map<String, dynamic>>> fetchFilesMetadata(String username) async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(username)
          .collection('files')
          .orderBy('timestamp', descending: true)
          .get();
          
      return snapshot.docs.map((doc) => doc.data()).toList();
    } catch (e) {
      print('[CLOUD] Failed to fetch file metadata: $e');
      return [];
    }
  }

  /// Deletes file metadata from Firestore (keeps Storage intact as per requirements).
  Future<void> deleteFileMetadata(String username, String fileId) async {
    try {
      await _firestore
          .collection('users')
          .doc(username)
          .collection('files')
          .doc(fileId)
          .delete();
      print('[CLOUD] File metadata deleted: $fileId');
    } catch (e) {
      print('[CLOUD] Failed to delete file metadata: $e');
    }
  }

  /// Full account reset: Wipes Firestore data for the user using Batch for speed.
  Future<void> resetUserCloudData(String username) async {
    try {
      final batch = _firestore.batch();
      
      // Wipe sessions
      final sessionSnaps = await _firestore.collection('users').doc(username).collection('sessions').get();
      for (var doc in sessionSnaps.docs) {
        batch.delete(doc.reference);
      }
      
      // Wipe file metadata
      final fileSnaps = await _firestore.collection('users').doc(username).collection('files').get();
      for (var doc in fileSnaps.docs) {
        batch.delete(doc.reference);
      }
      
      await batch.commit();
      print('[CLOUD] Cloud data reset completed (Batch) for: $username');
    } catch (e) {
      print('[CLOUD] Failed to reset cloud data: $e');
    }
  }
}
