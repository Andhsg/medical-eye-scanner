import 'package:uuid/uuid.dart';

/// User Model - Represents doctors/operators using the system
class User {
  final String id;
  final String name;
  final String email;
  final String passwordHash;
  final String role; // 'admin', 'doctor', 'nurse'
  final DateTime createdAt;
  final DateTime? lastLogin;

  User({
    String? id,
    required this.name,
    required this.email,
    required this.passwordHash,
    this.role = 'doctor',
    DateTime? createdAt,
    this.lastLogin,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'password_hash': passwordHash,
      'role': role,
      'created_at': createdAt.toIso8601String(),
      'last_login': lastLogin?.toIso8601String(),
    };
  }

  factory User.fromMap(Map<String, dynamic> map) {
    return User(
      id: map['id'],
      name: map['name'],
      email: map['email'],
      passwordHash: map['password_hash'],
      role: map['role'] ?? 'doctor',
      createdAt: DateTime.parse(map['created_at']),
      lastLogin: map['last_login'] != null ? DateTime.parse(map['last_login']) : null,
    );
  }

  User copyWith({
    String? name,
    String? email,
    String? passwordHash,
    String? role,
    DateTime? lastLogin,
  }) {
    return User(
      id: id,
      name: name ?? this.name,
      email: email ?? this.email,
      passwordHash: passwordHash ?? this.passwordHash,
      role: role ?? this.role,
      createdAt: createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
    );
  }
}
