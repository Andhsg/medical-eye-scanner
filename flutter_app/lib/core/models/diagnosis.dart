import 'dart:convert';
import 'package:uuid/uuid.dart';

/// Diagnosis Model - Represents a single diagnosis result
class Diagnosis {
  final String id;
  final String patientId;
  final String userId; // Doctor who performed the diagnosis
  final DateTime timestamp;

  // AI Results
  final String prediction; // anemia, jaundice, conjunctivitis, normal
  final double confidence;
  final List<double>? probabilities;

  // Sensor Data
  final double? hemoglobin;
  final double? spo2;
  final double? heartRate;
  final List<double>? sensorVector; // 7 elements: [Hb, R, G, B, SpO2, SkinTone, Age]

  // Images
  final String? imagePath;
  final String? gradcamPath;

  // Metadata
  final bool wasOverridden;
  final String? overrideReason;
  final String? doctorNotes;
  final String appMode; // 'doctor' or 'personal'

  Diagnosis({
    String? id,
    required this.patientId,
    required this.userId,
    DateTime? timestamp,
    required this.prediction,
    required this.confidence,
    this.probabilities,
    this.hemoglobin,
    this.spo2,
    this.heartRate,
    this.sensorVector,
    this.imagePath,
    this.gradcamPath,
    this.wasOverridden = false,
    this.overrideReason,
    this.doctorNotes,
    this.appMode = 'doctor',
  })  : id = id ?? const Uuid().v4(),
        timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patient_id': patientId,
      'user_id': userId,
      'timestamp': timestamp.toIso8601String(),
      'prediction': prediction,
      'confidence': confidence,
      'probabilities': probabilities != null ? jsonEncode(probabilities) : null,
      'hemoglobin': hemoglobin,
      'spo2': spo2,
      'heart_rate': heartRate,
      'sensor_vector': sensorVector != null ? jsonEncode(sensorVector) : null,
      'image_path': imagePath,
      'gradcam_path': gradcamPath,
      'was_overridden': wasOverridden ? 1 : 0,
      'override_reason': overrideReason,
      'doctor_notes': doctorNotes,
      'app_mode': appMode,
    };
  }

  factory Diagnosis.fromMap(Map<String, dynamic> map) {
    return Diagnosis(
      id: map['id'],
      patientId: map['patient_id'],
      userId: map['user_id'],
      timestamp: DateTime.parse(map['timestamp']),
      prediction: map['prediction'],
      confidence: map['confidence'],
      probabilities: map['probabilities'] != null
          ? List<double>.from(jsonDecode(map['probabilities']))
          : null,
      hemoglobin: map['hemoglobin'],
      spo2: map['spo2'],
      heartRate: map['heart_rate'],
      sensorVector: map['sensor_vector'] != null
          ? List<double>.from(jsonDecode(map['sensor_vector']))
          : null,
      imagePath: map['image_path'],
      gradcamPath: map['gradcam_path'],
      wasOverridden: map['was_overridden'] == 1,
      overrideReason: map['override_reason'],
      doctorNotes: map['doctor_notes'],
      appMode: map['app_mode'] ?? 'doctor',
    );
  }

  /// Get Arabic prediction name
  String get predictionArabic {
    switch (prediction.toLowerCase()) {
      case 'anemia':
        return 'فقر الدم';
      case 'jaundice':
        return 'اليرقان';
      case 'conjunctivitis':
        return 'التهاب الملتحمة';
      case 'normal':
      case 'healthy':
        return 'سليم';
      default:
        return prediction;
    }
  }

  /// Check if result is healthy
  bool get isHealthy =>
      prediction.toLowerCase() == 'normal' ||
      prediction.toLowerCase() == 'healthy';

  /// Get severity color
  String get severityLevel {
    if (isHealthy) return 'green';
    if (confidence > 0.8) return 'red';
    if (confidence > 0.5) return 'orange';
    return 'yellow';
  }
}
