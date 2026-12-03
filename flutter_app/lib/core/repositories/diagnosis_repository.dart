import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import '../database/database_helper.dart';
import '../models/diagnosis.dart';

/// Diagnosis Repository - Handles diagnosis CRUD and image storage
class DiagnosisRepository {
  final DatabaseHelper _db = DatabaseHelper();

  /// Save image to local storage and return path
  Future<String> _saveImage(Uint8List imageData, String filename) async {
    final appDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(path.join(appDir.path, 'diagnosis_images'));
    
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }

    final filePath = path.join(imagesDir.path, filename);
    final file = File(filePath);
    await file.writeAsBytes(imageData);
    
    return filePath;
  }

  /// Create a new diagnosis with optional images
  Future<Diagnosis> createDiagnosis(
    Diagnosis diagnosis, {
    Uint8List? imageData,
    Uint8List? gradcamData,
  }) async {
    String? imagePath;
    String? gradcamPath;

    // Save images if provided
    if (imageData != null) {
      imagePath = await _saveImage(
        imageData,
        '${diagnosis.id}_original.jpg',
      );
    }

    if (gradcamData != null) {
      gradcamPath = await _saveImage(
        gradcamData,
        '${diagnosis.id}_gradcam.jpg',
      );
    }

    // Create diagnosis with image paths
    final diagnosisWithPaths = Diagnosis(
      id: diagnosis.id,
      patientId: diagnosis.patientId,
      userId: diagnosis.userId,
      timestamp: diagnosis.timestamp,
      prediction: diagnosis.prediction,
      confidence: diagnosis.confidence,
      probabilities: diagnosis.probabilities,
      hemoglobin: diagnosis.hemoglobin,
      spo2: diagnosis.spo2,
      heartRate: diagnosis.heartRate,
      sensorVector: diagnosis.sensorVector,
      imagePath: imagePath ?? diagnosis.imagePath,
      gradcamPath: gradcamPath ?? diagnosis.gradcamPath,
      wasOverridden: diagnosis.wasOverridden,
      overrideReason: diagnosis.overrideReason,
      doctorNotes: diagnosis.doctorNotes,
      appMode: diagnosis.appMode,
    );
    
    // DEBUG: Log repository operations
    debugPrint('📥 [REPO DEBUG] ========================');
    debugPrint('📥 [REPO DEBUG] Saving diagnosis');
    debugPrint('📥 [REPO DEBUG] appMode: ${diagnosis.appMode}');
    debugPrint('📥 [REPO DEBUG] patientId: ${diagnosis.patientId}');
    debugPrint('📥 [REPO DEBUG] userId: ${diagnosis.userId}');

    // If Personal Mode, ensure patient record exists
    if (diagnosis.appMode == 'personal') {
      debugPrint('📥 [REPO DEBUG] Personal mode - checking patient...');
      final patientCheck = await _db.query(
        'patients', 
        where: 'id = ?', 
        whereArgs: [diagnosis.patientId]
      );
      
      if (patientCheck.isEmpty) {
        debugPrint('📥 [REPO DEBUG] Creating personal profile patient...');
        // Create auto-profile for user
        await _db.insert('patients', {
          'id': diagnosis.patientId,
          'user_id': diagnosis.userId,
          'name': 'الملف الشخصي',
          'age': 25, // Default
          'gender': 'male',
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
        debugPrint('📥 [REPO DEBUG] ✓ Personal profile created');
      } else {
        debugPrint('📥 [REPO DEBUG] Personal profile already exists');
      }
    }

    debugPrint('📥 [REPO DEBUG] Inserting diagnosis to DB...');
    await _db.insert('diagnoses', diagnosisWithPaths.toMap());
    debugPrint('📥 [REPO DEBUG] ✓ Diagnosis saved successfully');
    return diagnosisWithPaths;
  }

  /// Get diagnosis by ID
  Future<Diagnosis?> getDiagnosisById(String id) async {
    final results = await _db.query(
      'diagnoses',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (results.isEmpty) return null;
    return Diagnosis.fromMap(results.first);
  }

  /// Get all diagnoses for a patient
  Future<List<Diagnosis>> getDiagnosesByPatientId(String patientId) async {
    final results = await _db.query(
      'diagnoses',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'timestamp DESC',
    );

    return results.map((map) => Diagnosis.fromMap(map)).toList();
  }

  /// Get all diagnoses for a user (doctor or personal)
  /// If appMode is provided, filters by mode
  Future<List<Diagnosis>> getDiagnosesByUserId(String userId, {int? limit, String? appMode}) async {
    String whereClause = 'user_id = ?';
    List<dynamic> whereArgs = [userId];

    if (appMode != null) {
      whereClause += ' AND app_mode = ?';
      whereArgs.add(appMode);
    }
    
    debugPrint('🔎 [QUERY DEBUG] whereClause: $whereClause');
    debugPrint('🔎 [QUERY DEBUG] whereArgs: $whereArgs');

    final results = await _db.query(
      'diagnoses',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    
    debugPrint('🔎 [QUERY DEBUG] Found ${results.length} results');

    return results.map((map) => Diagnosis.fromMap(map)).toList();
  }

  /// Get diagnosis count for a patient
  Future<int> getDiagnosisCount(String patientId) async {
    final results = await _db.query(
      'diagnoses',
      where: 'patient_id = ?',
      whereArgs: [patientId],
    );
    return results.length;
  }

  /// Get latest diagnosis for a patient
  Future<Diagnosis?> getLatestDiagnosis(String patientId) async {
    final results = await _db.query(
      'diagnoses',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );

    if (results.isEmpty) return null;
    return Diagnosis.fromMap(results.first);
  }

  /// Update diagnosis notes
  Future<void> updateDoctorNotes(String id, String notes) async {
    await _db.update(
      'diagnoses',
      {'doctor_notes': notes},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Delete diagnosis and its images
  Future<void> deleteDiagnosis(String id) async {
    final diagnosis = await getDiagnosisById(id);
    
    if (diagnosis != null) {
      // Delete images if they exist
      if (diagnosis.imagePath != null) {
        final imageFile = File(diagnosis.imagePath!);
        if (await imageFile.exists()) await imageFile.delete();
      }
      if (diagnosis.gradcamPath != null) {
        final gradcamFile = File(diagnosis.gradcamPath!);
        if (await gradcamFile.exists()) await gradcamFile.delete();
      }
    }

    await _db.delete('diagnoses', where: 'id = ?', whereArgs: [id]);
  }

  /// Get statistics for a user
  Future<Map<String, dynamic>> getStatistics(String userId) async {
    final diagnoses = await getDiagnosesByUserId(userId);
    
    int totalDiagnoses = diagnoses.length;
    int healthyCount = 0;
    int anemiaCount = 0;
    int jaundiceCount = 0;
    int conjunctivitisCount = 0;

    for (final d in diagnoses) {
      switch (d.prediction.toLowerCase()) {
        case 'normal':
        case 'healthy':
          healthyCount++;
          break;
        case 'anemia':
          anemiaCount++;
          break;
        case 'jaundice':
          jaundiceCount++;
          break;
        case 'conjunctivitis':
          conjunctivitisCount++;
          break;
      }
    }

    return {
      'total': totalDiagnoses,
      'healthy': healthyCount,
      'anemia': anemiaCount,
      'jaundice': jaundiceCount,
      'conjunctivitis': conjunctivitisCount,
    };
  }

  /// Get hemoglobin trend for a patient
  Future<List<Map<String, dynamic>>> getHemoglobinTrend(String patientId) async {
    final diagnoses = await getDiagnosesByPatientId(patientId);
    
    return diagnoses
        .where((d) => d.hemoglobin != null)
        .map((d) => {
              'date': d.timestamp,
              'value': d.hemoglobin,
            })
        .toList()
        .reversed
        .toList(); // Oldest first for charts
  }
}
