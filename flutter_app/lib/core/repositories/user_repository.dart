import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../database/database_helper.dart';
import '../models/user.dart';

/// User Repository - Handles user CRUD and authentication
class UserRepository {
  final DatabaseHelper _db = DatabaseHelper();

  /// Hash password using SHA-256
  String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Create a new user (register)
  Future<User> createUser({
    required String name,
    required String email,
    required String password,
    String role = 'doctor',
  }) async {
    // Check if email already exists
    final existing = await _db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email],
    );

    if (existing.isNotEmpty) {
      throw Exception('البريد الإلكتروني مستخدم بالفعل');
    }

    final user = User(
      name: name,
      email: email,
      passwordHash: _hashPassword(password),
      role: role,
    );

    await _db.insert('users', user.toMap());
    return user;
  }

  /// Login user
  Future<User?> login(String email, String password) async {
    final results = await _db.query(
      'users',
      where: 'email = ? AND password_hash = ?',
      whereArgs: [email, _hashPassword(password)],
    );

    if (results.isEmpty) return null;

    final user = User.fromMap(results.first);
    
    // Update last login
    await _db.update(
      'users',
      {'last_login': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [user.id],
    );

    return user;
  }

  /// Get user by ID
  Future<User?> getUserById(String id) async {
    final results = await _db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (results.isEmpty) return null;
    return User.fromMap(results.first);
  }

  /// Get all users
  Future<List<User>> getAllUsers() async {
    final results = await _db.query('users', orderBy: 'name ASC');
    return results.map((map) => User.fromMap(map)).toList();
  }

  /// Update user
  Future<void> updateUser(User user) async {
    await _db.update(
      'users',
      user.toMap(),
      where: 'id = ?',
      whereArgs: [user.id],
    );
  }

  /// Delete user
  Future<void> deleteUser(String id) async {
    await _db.delete('users', where: 'id = ?', whereArgs: [id]);
  }

  /// Change password
  Future<bool> changePassword(String userId, String oldPassword, String newPassword) async {
    final user = await getUserById(userId);
    if (user == null) return false;

    if (user.passwordHash != _hashPassword(oldPassword)) {
      return false;
    }

    await _db.update(
      'users',
      {'password_hash': _hashPassword(newPassword)},
      where: 'id = ?',
      whereArgs: [userId],
    );

    return true;
  }
}
