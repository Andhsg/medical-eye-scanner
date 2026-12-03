import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';

import '../repositories/patient_repository.dart';
import '../repositories/diagnosis_repository.dart';
import '../models/patient.dart';
import '../models/diagnosis.dart';
import 'auth_service.dart';
import 'pdf_service.dart';

/// Comprehensive Export Service - JSON and PDF export for all data
/// خدمة التصدير الشامل - تصدير JSON و PDF لجميع البيانات
class ExportService {
  final PatientRepository _patientRepo = PatientRepository();
  final DiagnosisRepository _diagnosisRepo = DiagnosisRepository();
  final PdfService _pdfService = PdfService();

  /// Get all patients with their diagnoses
  Future<Map<String, dynamic>> getAllDataForExport() async {
    final userId = AuthService().currentUserId ?? '';
    
    debugPrint('📤 [EXPORT] Fetching all data for user: $userId');
    
    // Get all patients
    final patients = await _patientRepo.getPatientsByUserId(userId);
    
    // Get diagnoses for each patient
    final patientsWithDiagnoses = <Map<String, dynamic>>[];
    int totalDiagnoses = 0;
    
    for (final patient in patients) {
      final diagnoses = await _diagnosisRepo.getDiagnosesByPatientId(patient.id);
      totalDiagnoses += diagnoses.length;
      
      patientsWithDiagnoses.add({
        'patient': patient.toMap(),
        'diagnosesCount': diagnoses.length,
        'diagnoses': diagnoses.map((d) => d.toMap()).toList(),
      });
    }
    
    debugPrint('📤 [EXPORT] Found ${patients.length} patients, $totalDiagnoses diagnoses');
    
    return {
      'exportDate': DateTime.now().toIso8601String(),
      'exportedBy': userId,
      'totalPatients': patients.length,
      'totalDiagnoses': totalDiagnoses,
      'patients': patientsWithDiagnoses,
    };
  }

  /// Export all data as JSON file
  Future<String> exportAsJson() async {
    debugPrint('📤 [EXPORT] Starting JSON export...');
    
    final data = await getAllDataForExport();
    final jsonString = const JsonEncoder.withIndent('  ').convert(data);
    
    // Save to file
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final fileName = 'medical_report_$timestamp.json';
    final filePath = '${directory.path}/$fileName';
    
    final file = File(filePath);
    await file.writeAsString(jsonString);
    
    debugPrint('📤 [EXPORT] ✓ JSON saved to: $filePath');
    
    return filePath;
  }

  /// Share JSON file
  Future<void> shareJson() async {
    final filePath = await exportAsJson();
    await Share.shareXFiles([XFile(filePath)], text: 'تقرير طبي شامل');
  }

  /// Export all data as multi-page PDF
  Future<Uint8List> exportAsPdf() async {
    debugPrint('📤 [EXPORT] Starting PDF export...');
    
    final data = await getAllDataForExport();
    final pdfBytes = await _pdfService.generateComprehensiveReport(data);
    
    debugPrint('📤 [EXPORT] ✓ PDF generated (${pdfBytes.length} bytes)');
    
    return pdfBytes;
  }

  /// Save PDF to file and return path
  Future<String> savePdf() async {
    final pdfBytes = await exportAsPdf();
    
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final fileName = 'medical_report_$timestamp.pdf';
    final filePath = '${directory.path}/$fileName';
    
    final file = File(filePath);
    await file.writeAsBytes(pdfBytes);
    
    debugPrint('📤 [EXPORT] ✓ PDF saved to: $filePath');
    
    return filePath;
  }

  /// Share PDF file
  Future<void> sharePdf() async {
    final filePath = await savePdf();
    await Share.shareXFiles([XFile(filePath)], text: 'تقرير طبي شامل');
  }

  /// Get summary statistics for display
  Future<Map<String, int>> getSummaryStats() async {
    final userId = AuthService().currentUserId ?? '';
    final patients = await _patientRepo.getPatientsByUserId(userId);
    
    int totalDiagnoses = 0;
    int normalCount = 0;
    int anemiaCount = 0;
    int jaundiceCount = 0;
    int conjunctivitisCount = 0;
    
    for (final patient in patients) {
      final diagnoses = await _diagnosisRepo.getDiagnosesByPatientId(patient.id);
      totalDiagnoses += diagnoses.length;
      
      for (final d in diagnoses) {
        switch (d.prediction.toLowerCase()) {
          case 'normal':
          case 'healthy':
            normalCount++;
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
    }
    
    return {
      'patients': patients.length,
      'diagnoses': totalDiagnoses,
      'normal': normalCount,
      'anemia': anemiaCount,
      'jaundice': jaundiceCount,
      'conjunctivitis': conjunctivitisCount,
    };
  }
}
