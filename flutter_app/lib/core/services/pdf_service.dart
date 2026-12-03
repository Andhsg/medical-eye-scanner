import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import 'package:bidi/bidi.dart' as bidi;

import '../models/patient.dart';
import '../models/diagnosis.dart';

/// Medical Report PDF Service with proper Arabic RTL support
class PdfService {
  static final PdfService _instance = PdfService._internal();
  factory PdfService() => _instance;
  PdfService._internal();

  pw.Font? _latinFont;
  pw.Font? _latinBoldFont;
  pw.Font? _arabicFont;
  pw.Font? _arabicBoldFont;

  // Colors
  static const _primary = PdfColor.fromInt(0xFF1A237E);
  static const _accent = PdfColor.fromInt(0xFF3F51B5);
  static const _gray = PdfColor.fromInt(0xFF757575);
  static const _lightGray = PdfColor.fromInt(0xFFF5F5F5);
  static const _border = PdfColor.fromInt(0xFFE0E0E0);
  static const _green = PdfColor.fromInt(0xFF2E7D32);
  static const _red = PdfColor.fromInt(0xFFC62828);

  Future<void> _loadFonts() async {
    if (_latinFont != null) return;
    debugPrint('📄 [PDF] Loading fonts...');
    try {
      _latinFont = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
      _latinBoldFont = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
      _arabicFont = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'));
      _arabicBoldFont = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansArabic-Bold.ttf'));
      debugPrint('📄 [PDF] ✓ All fonts loaded');
    } catch (e) {
      debugPrint('📄 [PDF] ❌ Font error: $e');
      _latinFont = pw.Font.helvetica();
      _latinBoldFont = pw.Font.helveticaBold();
    }
  }

  /// Process Arabic text for proper RTL display using bidi algorithm
  String _processArabic(String text) {
    try {
      // logicalToVisual converts logical order to visual order for RTL text
      final visualCodeUnits = bidi.logicalToVisual(text);
      return String.fromCharCodes(visualCodeUnits);
    } catch (e) {
      debugPrint('📄 [PDF] Bidi error: $e');
      return text;
    }
  }

  Future<Uint8List> generateDiagnosisReport({
    required Diagnosis diagnosis,
    required Patient patient,
    String? doctorName,
    Uint8List? eyeImage,
    Uint8List? gradcamImage,
    bool isPersonalMode = false,  // Hide sensors in Personal Mode
  }) async {
    await _loadFonts();
    
    debugPrint('📄 [PDF] Building report...');
    debugPrint('📄 [PDF] eyeImage: ${eyeImage?.length ?? 0} bytes');
    debugPrint('📄 [PDF] gradcamImage: ${gradcamImage?.length ?? 0} bytes');
    
    final pdf = pw.Document();
    final now = diagnosis.timestamp;
    final dateStr = DateFormat('dd/MM/yyyy').format(now);
    final timeStr = DateFormat('HH:mm').format(now);

    // Create image providers first
    pw.MemoryImage? eyeMemImage;
    pw.MemoryImage? gradcamMemImage;
    
    if (eyeImage != null && eyeImage.isNotEmpty) {
      eyeMemImage = pw.MemoryImage(eyeImage);
      debugPrint('📄 [PDF] ✓ Eye image memory created');
    }
    if (gradcamImage != null && gradcamImage.isNotEmpty) {
      gradcamMemImage = pw.MemoryImage(gradcamImage);
      debugPrint('📄 [PDF] ✓ GradCAM image memory created');
    }

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: pw.ThemeData.withFont(
          // Use Arabic font as base for better Arabic text support
          base: _arabicFont ?? _latinFont,
          bold: _arabicBoldFont ?? _latinBoldFont,
          // Include Latin fonts as fallback for numbers/symbols
          fontFallback: [_latinFont!, if (_latinBoldFont != null) _latinBoldFont!],
        ),
        build: (context) {
          final widgets = <pw.Widget>[];
          
          // Header
          widgets.add(_buildHeader());
          widgets.add(pw.SizedBox(height: 20));
          
          // Patient Info
          widgets.add(_buildPatientInfo(patient, dateStr, timeStr));
          widgets.add(pw.SizedBox(height: 16));
          
          // Diagnosis
          widgets.add(_buildDiagnosis(diagnosis));
          widgets.add(pw.SizedBox(height: 16));
          
          // Sensors - only show in Doctor Mode (not Personal Mode)
          if (!isPersonalMode) {
            widgets.add(_buildSensors(diagnosis));
            widgets.add(pw.SizedBox(height: 16));
          }
          
          // Images section with proper styling
          if (eyeMemImage != null) {
            debugPrint('📄 [PDF] Adding images to PDF...');
            widgets.add(
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _border),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  children: [
                    // Header
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                      decoration: const pw.BoxDecoration(
                        color: _lightGray,
                        borderRadius: pw.BorderRadius.only(
                          topLeft: pw.Radius.circular(7),
                          topRight: pw.Radius.circular(7),
                        ),
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Examination Images', style: pw.TextStyle(font: _latinBoldFont, fontSize: 9, color: _primary)),
                          pw.Text(_processArabic('صور الفحص'), style: pw.TextStyle(font: _arabicBoldFont, fontSize: 9, color: _primary)),
                        ],
                      ),
                    ),
                    // Images
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(12),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.center,
                        children: [
                          pw.Column(
                            children: [
                              pw.Container(
                                width: 100,
                                height: 75,
                                decoration: pw.BoxDecoration(
                                  border: pw.Border.all(color: _accent, width: 1),
                                  borderRadius: pw.BorderRadius.circular(4),
                                ),
                                child: pw.ClipRRect(
                                  horizontalRadius: 4,
                                  verticalRadius: 4,
                                  child: pw.Image(eyeMemImage, fit: pw.BoxFit.cover),
                                ),
                              ),
                              pw.SizedBox(height: 4),
                              pw.Text('Original Eye', style: pw.TextStyle(font: _latinFont, fontSize: 7, color: _gray)),
                            ],
                          ),
                          if (gradcamMemImage != null) ...[
                            pw.SizedBox(width: 16),
                            pw.Column(
                              children: [
                                pw.Container(
                                  width: 100,
                                  height: 75,
                                  decoration: pw.BoxDecoration(
                                    border: pw.Border.all(color: _accent, width: 1),
                                    borderRadius: pw.BorderRadius.circular(4),
                                  ),
                                  child: pw.ClipRRect(
                                    horizontalRadius: 4,
                                    verticalRadius: 4,
                                    child: pw.Image(gradcamMemImage, fit: pw.BoxFit.cover),
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text('AI Analysis', style: pw.TextStyle(font: _latinFont, fontSize: 7, color: _gray)),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
            debugPrint('📄 [PDF] ✓ Images added to widgets list');
          }
          
          widgets.add(pw.Spacer());
          
          // Footer
          widgets.add(_buildFooter(doctorName));
          
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: widgets,
          );
        },
      ),
    );

    final bytes = await pdf.save();
    debugPrint('📄 [PDF] Final size: ${bytes.length} bytes');
    return bytes;
  }

  pw.Widget _buildHeader() {
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: const pw.BoxDecoration(
        color: _primary,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('MEDICAL EYE SCANNER', 
                style: pw.TextStyle(font: _latinFont, fontSize: 8, color: PdfColor.fromInt(0xFFB3E5FC))),
              pw.Text('Eye Examination Report', 
                style: pw.TextStyle(font: _latinBoldFont, fontSize: 16, color: PdfColors.white)),
            ],
          ),
          pw.Container(
            width: 44, height: 44,
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              borderRadius: pw.BorderRadius.circular(22),
            ),
            child: pw.Center(
              child: pw.Text('AI', style: pw.TextStyle(font: _latinBoldFont, fontSize: 16, color: _primary)),
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(_processArabic('تقرير فحص العين'), 
                style: pw.TextStyle(font: _arabicBoldFont, fontSize: 14, color: PdfColors.white)),
              pw.Text(_processArabic('ماسح العين الطبي'), 
                style: pw.TextStyle(font: _arabicFont, fontSize: 8, color: PdfColor.fromInt(0xFFB3E5FC))),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPatientInfo(Patient patient, String date, String time) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          // Header
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: const pw.BoxDecoration(
              color: _lightGray,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(7),
                topRight: pw.Radius.circular(7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Patient Information', style: pw.TextStyle(font: _latinBoldFont, fontSize: 10, color: _primary)),
                pw.Text('معلومات المريض', style: pw.TextStyle(font: _arabicBoldFont, fontSize: 10, color: _primary), textDirection: pw.TextDirection.rtl),
              ],
            ),
          ),
          // Content - simple layout without RTL for English
          pw.Padding(
            padding: const pw.EdgeInsets.all(12),
            child: pw.Column(
              children: [
                _infoRow('Name', patient.name, 'الاسم'),
                _infoRow('Age', '${patient.age} years', 'العمر'),
                _infoRow('Gender', patient.gender == 'male' ? 'Male' : 'Female', 'الجنس'),
                _infoRow('Skin Tone', 'Level ${patient.skinTone}', 'لون البشرة'),
                _infoRow('Date', date, 'التاريخ'),
                _infoRow('Time', time, 'الوقت'),
              ],
            ),
          ),
        ],
      ),
    );
  }
  // Layout: English left | Value center | Arabic right
  pw.Widget _infoRow(String enLabel, String value, String arLabel) {
    // Check if value contains Arabic characters
    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(value);
    
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.5)),
      ),
      child: pw.Row(
        children: [
          // English label on LEFT
          pw.SizedBox(width: 70, child: pw.Text(enLabel, 
            style: pw.TextStyle(font: _latinFont, fontSize: 8, color: _gray))),
          // Value in CENTER - use appropriate font based on content
          pw.Expanded(child: pw.Center(child: pw.Text(value, 
            style: pw.TextStyle(
              font: hasArabic ? _arabicFont : _latinBoldFont, 
              fontSize: 9),
            // Only use RTL for pure Arabic names, not for mixed content
            textDirection: hasArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr))),
          // Arabic label on RIGHT
          pw.SizedBox(width: 70, child: pw.Text(arLabel, 
            style: pw.TextStyle(font: _arabicFont, fontSize: 8, color: _gray),
            textDirection: pw.TextDirection.rtl,
            textAlign: pw.TextAlign.right)),
        ],
      ),
    );
  }

  pw.Widget _buildDiagnosis(Diagnosis diagnosis) {
    final isHealthy = diagnosis.isHealthy;
    final color = isHealthy ? _green : _red;
    final bg = isHealthy ? PdfColor.fromInt(0xFFE8F5E9) : PdfColor.fromInt(0xFFFFEBEE);
    final percent = (diagnosis.confidence * 100).toStringAsFixed(1);
    
    String enDiag;
    switch (diagnosis.prediction.toLowerCase()) {
      case 'anemia': enDiag = 'Anemia'; break;
      case 'jaundice': enDiag = 'Jaundice'; break;
      case 'conjunctivitis': enDiag = 'Conjunctivitis'; break;
      default: enDiag = 'Normal';
    }

    return pw.Container(
      decoration: pw.BoxDecoration(
        color: bg,
        border: pw.Border.all(color: color, width: 1.5),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      child: pw.Row(
        children: [
          // Left - Result
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('DIAGNOSIS', 
                  style: pw.TextStyle(font: _latinBoldFont, fontSize: 7, color: _gray)),
                pw.SizedBox(height: 4),
                pw.Text(diagnosis.predictionArabic, 
                  style: pw.TextStyle(font: _arabicBoldFont, fontSize: 20, color: color),
                  textDirection: pw.TextDirection.rtl),
                pw.Text(enDiag, style: pw.TextStyle(font: _latinFont, fontSize: 10, color: color)),
              ],
            ),
          ),
          // Right - Confidence
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Column(
              children: [
                pw.Text('$percent%', style: pw.TextStyle(font: _latinBoldFont, fontSize: 18, color: PdfColors.white)),
                pw.Text('Confidence', style: pw.TextStyle(font: _latinFont, fontSize: 7, color: PdfColors.white)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildSensors(Diagnosis diagnosis) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: const pw.BoxDecoration(
              color: _lightGray,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(7),
                topRight: pw.Radius.circular(7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Clinical Measurements', style: pw.TextStyle(font: _latinBoldFont, fontSize: 10, color: _primary)),
                pw.Text(_processArabic('القياسات السريرية'), style: pw.TextStyle(font: _arabicBoldFont, fontSize: 10, color: _primary)),
              ],
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.all(16),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: [
                _sensorBox('Hb', diagnosis.hemoglobin?.toStringAsFixed(1) ?? '-', 'g/dL', _red),
                _sensorBox('HR', diagnosis.heartRate?.toStringAsFixed(0) ?? '-', 'BPM', PdfColor.fromInt(0xFFE91E63)),
                _sensorBox('SpO2', diagnosis.spo2?.toStringAsFixed(0) ?? '-', '%', _accent),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _sensorBox(String label, String value, String unit, PdfColor color) {
    return pw.Container(
      width: 80,
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: color, width: 1.5),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Text(label, style: pw.TextStyle(font: _latinFont, fontSize: 8, color: _gray)),
          pw.SizedBox(height: 4),
          pw.Text(value, style: pw.TextStyle(font: _latinBoldFont, fontSize: 18, color: color)),
          pw.Text(unit, style: pw.TextStyle(font: _latinFont, fontSize: 7, color: _gray)),
        ],
      ),
    );
  }

  pw.Widget _buildImagesSection(pw.MemoryImage eyeImage, pw.MemoryImage? gradcamImage) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: const pw.BoxDecoration(
              color: _lightGray,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(7),
                topRight: pw.Radius.circular(7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Examination Images', style: pw.TextStyle(font: _latinBoldFont, fontSize: 10, color: _primary)),
                pw.Text(_processArabic('صور الفحص'), style: pw.TextStyle(font: _arabicBoldFont, fontSize: 10, color: _primary)),
              ],
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.all(16),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Column(
                  children: [
                    pw.Container(
                      width: 100,
                      height: 75,
                      decoration: pw.BoxDecoration(border: pw.Border.all(color: _border)),
                      child: pw.Image(eyeImage, fit: pw.BoxFit.cover),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text('Original', style: pw.TextStyle(font: _latinFont, fontSize: 8, color: _gray)),
                  ],
                ),
                if (gradcamImage != null) ...[
                  pw.SizedBox(width: 24),
                  pw.Column(
                    children: [
                      pw.Container(
                        width: 100,
                        height: 75,
                        decoration: pw.BoxDecoration(border: pw.Border.all(color: _border)),
                        child: pw.Image(gradcamImage, fit: pw.BoxFit.cover),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text('AI Analysis', style: pw.TextStyle(font: _latinFont, fontSize: 8, color: _gray)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter(String? doctorName) {
    return pw.Column(
      children: [
        pw.Divider(color: _border),
        pw.SizedBox(height: 8),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            if (doctorName != null)
              pw.Text('Dr. $doctorName', style: pw.TextStyle(font: _latinBoldFont, fontSize: 9))
            else
              pw.SizedBox(),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('Signature', style: pw.TextStyle(font: _latinFont, fontSize: 7, color: _gray)),
                pw.Container(width: 80, height: 1, color: _gray),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromInt(0xFFFFF8E1),
            border: pw.Border.all(color: PdfColor.fromInt(0xFFFFB300)),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(
            'AI-Assisted Diagnosis | For Medical Reference Only',
            style: pw.TextStyle(font: _latinFont, fontSize: 7, color: PdfColor.fromInt(0xFFE65100)),
            textAlign: pw.TextAlign.center,
          ),
        ),
      ],
    );
  }

  Future<void> previewReport({
    required Diagnosis diagnosis,
    required Patient patient,
    String? doctorName,
    Uint8List? eyeImage,
    Uint8List? gradcamImage,
    bool isPersonalMode = false,
  }) async {
    debugPrint('📄 [PDF] Generating preview...');
    final pdfData = await generateDiagnosisReport(
      diagnosis: diagnosis,
      patient: patient,
      doctorName: doctorName,
      eyeImage: eyeImage,
      gradcamImage: gradcamImage,
      isPersonalMode: isPersonalMode,
    );
    debugPrint('📄 [PDF] ✓ PDF generated (${pdfData.length} bytes)');

    await Printing.layoutPdf(
      onLayout: (_) async => pdfData,
      name: 'Eye_Report_${patient.name}_${DateFormat('yyyyMMdd').format(diagnosis.timestamp)}',
    );
  }

  Future<void> shareReport({
    required Diagnosis diagnosis,
    required Patient patient,
    String? doctorName,
    Uint8List? eyeImage,
    Uint8List? gradcamImage,
    bool isPersonalMode = false,
  }) async {
    final pdfData = await generateDiagnosisReport(
      diagnosis: diagnosis,
      patient: patient,
      doctorName: doctorName,
      eyeImage: eyeImage,
      gradcamImage: gradcamImage,
      isPersonalMode: isPersonalMode,
    );

    await Printing.sharePdf(
      bytes: pdfData,
      filename: 'Eye_Report_${patient.name}.pdf',
    );
  }

  /// Generate comprehensive multi-page PDF report with all patients and diagnoses
  /// تقرير PDF شامل متعدد الصفحات
  Future<Uint8List> generateComprehensiveReport(Map<String, dynamic> data) async {
    await _loadFonts();
    
    final pdf = pw.Document();
    final dateFormatter = DateFormat('yyyy/MM/dd');
    final timeFormatter = DateFormat('HH:mm');
    
    final totalPatients = data['totalPatients'] as int;
    final totalDiagnoses = data['totalDiagnoses'] as int;
    final exportDate = DateTime.parse(data['exportDate']);
    final patients = data['patients'] as List<dynamic>;
    
    // Page 1: Summary
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(30),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(20),
                decoration: pw.BoxDecoration(
                  color: _primary,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'تقرير طبي شامل',
                      style: pw.TextStyle(
                        font: _arabicBoldFont,
                        fontSize: 24,
                        color: PdfColors.white,
                      ),
                      textDirection: pw.TextDirection.rtl,
                    ),
                    pw.SizedBox(height: 8),
                    pw.Text(
                      'Comprehensive Medical Report',
                      style: pw.TextStyle(
                        font: _latinFont,
                        fontSize: 14,
                        color: PdfColors.white,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 30),
              
              // Export Info
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: _lightGray,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: _border),
                ),
                child: pw.Column(
                  children: [
                    _comprehensiveRow('Export Date', dateFormatter.format(exportDate), 'تاريخ التصدير'),
                    pw.Divider(color: _border),
                    _comprehensiveRow('Export Time', timeFormatter.format(exportDate), 'وقت التصدير'),
                  ],
                ),
              ),
              pw.SizedBox(height: 20),
              
              // Statistics Summary
              pw.Text(
                'ملخص الإحصائيات',
                style: pw.TextStyle(font: _arabicBoldFont, fontSize: 18, color: _primary),
                textDirection: pw.TextDirection.rtl,
              ),
              pw.SizedBox(height: 12),
              
              pw.Row(
                children: [
                  pw.Expanded(child: _statBox('المرضى', '$totalPatients', _accent)),
                  pw.SizedBox(width: 12),
                  pw.Expanded(child: _statBox('الفحوصات', '$totalDiagnoses', _green)),
                ],
              ),
              pw.SizedBox(height: 30),
              
              // Patients List Header
              pw.Text(
                'قائمة المرضى',
                style: pw.TextStyle(font: _arabicBoldFont, fontSize: 18, color: _primary),
                textDirection: pw.TextDirection.rtl,
              ),
              pw.SizedBox(height: 12),
              
              // Patients summary table
              pw.Table(
                border: pw.TableBorder.all(color: _border),
                columnWidths: {
                  0: const pw.FlexColumnWidth(0.5),
                  1: const pw.FlexColumnWidth(2),
                  2: const pw.FlexColumnWidth(1),
                  3: const pw.FlexColumnWidth(1),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: _lightGray),
                    children: [
                      _tableCell('#', isHeader: true),
                      _tableCell('الاسم', isHeader: true, isArabic: true),
                      _tableCell('العمر', isHeader: true, isArabic: true),
                      _tableCell('الفحوصات', isHeader: true, isArabic: true),
                    ],
                  ),
                  ...patients.take(15).toList().asMap().entries.map((entry) {
                    final patientData = entry.value['patient'] as Map<String, dynamic>;
                    final diagnosesCount = entry.value['diagnosesCount'] as int;
                    return pw.TableRow(
                      children: [
                        _tableCell('${entry.key + 1}'),
                        _tableCell(patientData['name'] ?? '', isArabic: true),
                        _tableCell('${patientData['age'] ?? 0}'),
                        _tableCell('$diagnosesCount'),
                      ],
                    );
                  }),
                ],
              ),
              
              if (patients.length > 15)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 8),
                  child: pw.Text(
                    '... and ${patients.length - 15} more patients',
                    style: pw.TextStyle(font: _latinFont, fontSize: 10, color: _gray),
                  ),
                ),
              
              pw.Spacer(),
              
              // Footer
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(top: pw.BorderSide(color: _border)),
                ),
                child: pw.Text(
                  'Medical Eye Scanner - Comprehensive Report - Page 1',
                  style: pw.TextStyle(font: _latinFont, fontSize: 9, color: _gray),
                  textAlign: pw.TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
    
    // Additional pages for each patient with diagnoses
    int pageNum = 2;
    for (final patientEntry in patients) {
      final patientData = patientEntry['patient'] as Map<String, dynamic>;
      final diagnoses = patientEntry['diagnoses'] as List<dynamic>;
      
      if (diagnoses.isEmpty) continue;
      
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(30),
          build: (context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Patient Header
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(16),
                  decoration: pw.BoxDecoration(
                    color: _accent,
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        patientData['name'] ?? '',
                        style: pw.TextStyle(font: _arabicBoldFont, fontSize: 18, color: PdfColors.white),
                        textDirection: pw.TextDirection.rtl,
                      ),
                      pw.Text(
                        'العمر: ${patientData['age']} سنة',
                        style: pw.TextStyle(font: _arabicFont, fontSize: 12, color: PdfColors.white),
                        textDirection: pw.TextDirection.rtl,
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 16),
                
                // Diagnoses Table - use Row to separate Arabic text from numbers
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.start,
                  children: [
                    pw.Text(
                      '(${diagnoses.length}) ',
                      style: pw.TextStyle(font: _latinBoldFont, fontSize: 14, color: _primary),
                    ),
                    pw.Text(
                      'سجل الفحوصات',
                      style: pw.TextStyle(font: _arabicBoldFont, fontSize: 14, color: _primary),
                      textDirection: pw.TextDirection.rtl,
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),
                
                pw.Table(
                  border: pw.TableBorder.all(color: _border),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.5),
                    1: const pw.FlexColumnWidth(1.5),
                    2: const pw.FlexColumnWidth(1),
                    3: const pw.FlexColumnWidth(1),
                    4: const pw.FlexColumnWidth(1),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: _lightGray),
                      children: [
                        _tableCell('التاريخ', isHeader: true, isArabic: true),
                        _tableCell('التشخيص', isHeader: true, isArabic: true),
                        _tableCell('الثقة', isHeader: true, isArabic: true),
                        _tableCell('Hb', isHeader: true),
                        _tableCell('SpO2', isHeader: true),
                      ],
                    ),
                    ...diagnoses.map((d) {
                      final timestamp = DateTime.parse(d['timestamp']);
                      final prediction = d['prediction'] ?? 'unknown';
                      final confidence = (d['confidence'] ?? 0) * 100;
                      final hb = d['hemoglobin'];
                      final spo2 = d['spo2'];
                      
                      return pw.TableRow(
                        children: [
                          _tableCell(dateFormatter.format(timestamp)),
                          _tableCell(_getPredictionArabic(prediction), isArabic: true),
                          _tableCell('${confidence.toStringAsFixed(0)}%'),
                          _tableCell(hb != null ? '${hb.toStringAsFixed(1)}' : '-'),
                          _tableCell(spo2 != null ? '${spo2.toStringAsFixed(0)}%' : '-'),
                        ],
                      );
                    }),
                  ],
                ),
                
                pw.Spacer(),
                
                // Footer
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(10),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(top: pw.BorderSide(color: _border)),
                  ),
                  child: pw.Text(
                    'Medical Eye Scanner - Comprehensive Report - Page $pageNum',
                    style: pw.TextStyle(font: _latinFont, fontSize: 9, color: _gray),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
              ],
            );
          },
        ),
      );
      pageNum++;
    }
    
    return pdf.save();
  }
  
  pw.Widget _comprehensiveRow(String enLabel, String value, String arLabel) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(enLabel, style: pw.TextStyle(font: _latinFont, fontSize: 11, color: _gray)),
          pw.Text(value, style: pw.TextStyle(font: _latinBoldFont, fontSize: 12)),
          pw.Text(arLabel, style: pw.TextStyle(font: _arabicFont, fontSize: 11, color: _gray), textDirection: pw.TextDirection.rtl),
        ],
      ),
    );
  }
  
  pw.Widget _statBox(String label, String value, PdfColor color) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: pw.BoxDecoration(
        color: color,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        children: [
          pw.Text(value, style: pw.TextStyle(font: _latinBoldFont, fontSize: 28, color: PdfColors.white)),
          pw.SizedBox(height: 4),
          pw.Text(label, style: pw.TextStyle(font: _arabicFont, fontSize: 12, color: PdfColors.white), textDirection: pw.TextDirection.rtl),
        ],
      ),
    );
  }
  
  pw.Widget _tableCell(String text, {bool isHeader = false, bool isArabic = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          font: isArabic ? (isHeader ? _arabicBoldFont : _arabicFont) : (isHeader ? _latinBoldFont : _latinFont),
          fontSize: isHeader ? 10 : 9,
          color: isHeader ? _primary : PdfColors.black,
        ),
        textAlign: isArabic ? pw.TextAlign.right : pw.TextAlign.left,
        textDirection: isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      ),
    );
  }
  
  String _getPredictionArabic(String prediction) {
    switch (prediction.toLowerCase()) {
      case 'normal':
      case 'healthy':
        return 'سليم';
      case 'anemia':
        return 'فقر الدم';
      case 'jaundice':
        return 'اليرقان';
      case 'conjunctivitis':
        return 'التهاب الملتحمة';
      default:
        return prediction;
    }
  }
}
