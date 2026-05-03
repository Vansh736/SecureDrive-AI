import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

class User {
  final String username;
  final String hashedPassword;
  final String email;

  final String lastLogin;
  final String previousLogin;
  
  User({required this.username, required this.hashedPassword, this.email = '', this.lastLogin = '', this.previousLogin = ''});

  Map<String, dynamic> toJson() => {
    'username': username,
    'password': hashedPassword,
    'email': email,
    'lastLogin': lastLogin,
    'previousLogin': previousLogin,
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    username: json['username'],
    hashedPassword: json['password'],
    email: json['email'] ?? '',
    lastLogin: json['lastLogin'] ?? '',
    previousLogin: json['previousLogin'] ?? '',
  );
}

class AuthService {
  static const String _usersKey = 'securedrive_users';

  static String _hashPassword(String password) {
    return sha256.convert(utf8.encode(password)).toString();
  }

  /// Register a new user
  static Future<bool> register(String username, String password, {String email = ''}) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    
    // Check if user already exists
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();
    if (users.any((u) => u.username.toLowerCase() == username.toLowerCase())) {
      return false; // User already exists
    }

    // Add new user
    final newUser = User(username: username, hashedPassword: _hashPassword(password), email: email);
    usersJson.add(jsonEncode(newUser.toJson()));
    await prefs.setStringList(_usersKey, usersJson);
    return true;
  }

  /// Login validation — returns the User object or null
  static Future<User?> loginUser(String username, String password) async {
    // Demo attacker accounts (bypass for testing)
    final DEMO_ATTACKERS = ['attacker', 'hacker', 'test-alert', 'intruder'];
    if (DEMO_ATTACKERS.contains(username.toLowerCase())) {
      return User(username: username, hashedPassword: '', email: '');
    }

    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();

    final targetHashed = _hashPassword(password);
    try {
      final user = users.firstWhere((u) =>
        u.username.toLowerCase() == username.toLowerCase() &&
        u.hashedPassword == targetHashed);
      
      // Update last login & previous login
      final updatedUser = User(
        username: user.username,
        hashedPassword: user.hashedPassword,
        email: user.email,
        previousLogin: user.lastLogin, // Move current lastLogin to previous
        lastLogin: DateTime.now().toIso8601String(), // Set new current login
      );
      
      final index = users.indexOf(user);
      usersJson[index] = jsonEncode(updatedUser.toJson());
      await prefs.setStringList(_usersKey, usersJson);
      
      return updatedUser;
    } catch (_) {
      return null;
    }
  }

  /// Get specific user info from storage
  static Future<User?> getUserData(String username) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();

    try {
      return users.firstWhere((u) => u.username.toLowerCase() == username.toLowerCase());
    } catch (_) {
      return null;
    }
  }

  /// Verify current password
  static Future<bool> verifyPassword(String username, String password) async {
    final user = await getUserData(username);
    if (user == null) return false;
    return user.hashedPassword == _hashPassword(password);
  }

  /// Update Username
  static Future<bool> updateUsername(String oldUsername, String newUsername) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();

    try {
      final index = users.indexWhere((u) => u.username.toLowerCase() == oldUsername.toLowerCase());
      if (index == -1) return false;

      // Ensure new name is unique
      if (users.any((u) => u.username.toLowerCase() == newUsername.toLowerCase())) return false;

      final oldUser = users[index];
      final updatedUser = User(
        username: newUsername,
        hashedPassword: oldUser.hashedPassword,
        email: oldUser.email,
        lastLogin: oldUser.lastLogin,
        previousLogin: oldUser.previousLogin,
      );

      usersJson[index] = jsonEncode(updatedUser.toJson());
      await prefs.setStringList(_usersKey, usersJson);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Update Password
  static Future<bool> updatePassword(String username, String newPassword) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();

    try {
      final index = users.indexWhere((u) => u.username.toLowerCase() == username.toLowerCase());
      if (index == -1) return false;

      final oldUser = users[index];
      final updatedUser = User(
        username: oldUser.username,
        hashedPassword: _hashPassword(newPassword),
        email: oldUser.email,
        lastLogin: oldUser.lastLogin,
        previousLogin: oldUser.previousLogin,
      );

      usersJson[index] = jsonEncode(updatedUser.toJson());
      await prefs.setStringList(_usersKey, usersJson);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Delete account from storage
  static Future<bool> deleteUser(String username) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    
    final updated = usersJson.where((u) {
      final user = User.fromJson(jsonDecode(u));
      return user.username.toLowerCase() != username.toLowerCase();
    }).toList();

    if (updated.length == usersJson.length) return false;

    await prefs.setStringList(_usersKey, updated);
    return true;
  }

  /// Update Email
  static Future<bool> updateEmail(String username, String newEmail) async {
    final prefs = await SharedPreferences.getInstance();
    final usersJson = prefs.getStringList(_usersKey) ?? [];
    final users = usersJson.map((u) => User.fromJson(jsonDecode(u))).toList();

    try {
      final index = users.indexWhere((u) => u.username.toLowerCase() == username.toLowerCase());
      if (index == -1) return false;

      final oldUser = users[index];
      final updatedUser = User(
        username:       oldUser.username,
        hashedPassword: oldUser.hashedPassword,
        email:          newEmail.trim(),
        lastLogin:      oldUser.lastLogin,
        previousLogin:  oldUser.previousLogin,
      );

      usersJson[index] = jsonEncode(updatedUser.toJson());
      await prefs.setStringList(_usersKey, usersJson);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Legacy bool login (kept for compatibility)
  static Future<bool> login(String username, String password) async {
    return (await loginUser(username, password)) != null;
  }
}
