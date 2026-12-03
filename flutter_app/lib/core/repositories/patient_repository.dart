import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/patient.dart';

/// Patient Repository - Handles patient CRUD operations
class PatientRepository {
  final DatabaseHelper _db = DatabaseHelper();

  /// Create a new patient
  Future<Patient> createPatient(Patient patient) async {
    debugPrint('💾 [REPO] Creating patient: ${patient.name} (userId: ${patient.userId})');
    try {
      await _db.insert('patients', patient.toMap());
      debugPrint('💾 [REPO] ✓ Patient inserted into DB');
      return patient;
    } catch (e) {
      debugPrint('💾 [REPO] ❌ DB Error: $e');
      rethrow;
    }
  }

  /// Get patient by ID
  Future<Patient?> getPatientById(String id) async {
    final results = await _db.query(
      'patients',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (results.isEmpty) return null;
    return Patient.fromMap(results.first);
  }

  /// Get all patients for a user (doctor)
  /// Excludes "personal profile" patients (where patient.id == user_id)
  Future<List<Patient>> getPatientsByUserId(String userId) async {
    final results = await _db.query(
      'patients',
      where: 'user_id = ? AND id != ?',  // Exclude personal profile
      whereArgs: [userId, userId],
      orderBy: 'updated_at DESC',
    );

    return results.map((map) => Patient.fromMap(map)).toList();
  }

  /// Search patients by name
  Future<List<Patient>> searchPatients(String userId, String query) async {
    final results = await _db.query(
      'patients',
      where: 'user_id = ? AND name LIKE ?',
      whereArgs: [userId, '%$query%'],
      orderBy: 'name ASC',
    );

    return results.map((map) => Patient.fromMap(map)).toList();
  }

  /// Update patient
  Future<void> updatePatient(Patient patient) async {
    final updatedPatient = patient.copyWith(); // Updates updated_at
    await _db.update(
      'patients',
      updatedPatient.toMap(),
      where: 'id = ?',
      whereArgs: [patient.id],
    );
  }

  /// Delete patient
  Future<void> deletePatient(String id) async {
    // First delete all diagnoses for this patient
    await _db.delete('diagnoses', where: 'patient_id = ?', whereArgs: [id]);
    // Then delete the patient
    await _db.delete('patients', where: 'id = ?', whereArgs: [id]);
  }

  /// Get patient count for a user
  Future<int> getPatientCount(String userId) async {
    final results = await _db.query(
      'patients',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return results.length;
  }

  /// Get recently updated patients
  Future<List<Patient>> getRecentPatients(String userId, {int limit = 5}) async {
    final results = await _db.query(
      'patients',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'updated_at DESC',
      limit: limit,
    );

    return results.map((map) => Patient.fromMap(map)).toList();
  }
}
