import 'package:uuid/uuid.dart';

/// Patient Model - Represents a patient in the system
class Patient {
  final String id;
  final String userId; // Doctor who created this patient
  final String name;
  final int age;
  final String? gender; // 'male', 'female'
  final String? phone;
  final int skinTone; // 1-6 Fitzpatrick scale
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  Patient({
    String? id,
    required this.userId,
    required this.name,
    required this.age,
    this.gender,
    this.phone,
    this.skinTone = 3,
    this.notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'user_id': userId,
      'name': name,
      'age': age,
      'gender': gender,
      'phone': phone,
      'skin_tone': skinTone,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Patient.fromMap(Map<String, dynamic> map) {
    return Patient(
      id: map['id'],
      userId: map['user_id'],
      name: map['name'],
      age: map['age'],
      gender: map['gender'],
      phone: map['phone'],
      skinTone: map['skin_tone'] ?? 3,
      notes: map['notes'],
      createdAt: DateTime.parse(map['created_at']),
      updatedAt: DateTime.parse(map['updated_at']),
    );
  }

  Patient copyWith({
    String? name,
    int? age,
    String? gender,
    String? phone,
    int? skinTone,
    String? notes,
  }) {
    return Patient(
      id: id,
      userId: userId,
      name: name ?? this.name,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      phone: phone ?? this.phone,
      skinTone: skinTone ?? this.skinTone,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }
}
