import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/models/diagnosis.dart';
import '../../../core/models/patient.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/services/theme_service.dart';

/// Diagnosis Detail Screen - Shows full diagnosis information
class DiagnosisDetailScreen extends StatelessWidget {
  final Diagnosis diagnosis;
  final Patient patient;

  const DiagnosisDetailScreen({
    super.key,
    required this.diagnosis,
    required this.patient,
  });

  // Theme helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FA);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1A1A1A);
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  Color get _borderColor => _isDark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);

  @override
  Widget build(BuildContext context) {
    final isHealthy = diagnosis.isHealthy;
    final dateStr = DateFormat('yyyy/MM/dd - HH:mm').format(diagnosis.timestamp);
    
    Color resultColor;
    IconData resultIcon;
    
    switch (diagnosis.prediction.toLowerCase()) {
      case 'anemia':
        resultColor = Colors.red;
        resultIcon = Icons.bloodtype;
        break;
      case 'jaundice':
        resultColor = Colors.amber;
        resultIcon = Icons.visibility;
        break;
      case 'conjunctivitis':
        resultColor = Colors.pink;
        resultIcon = Icons.remove_red_eye;
        break;
      default:
        resultColor = const Color(0xFF00FF88);
        resultIcon = Icons.check_circle;
    }

    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        iconTheme: IconThemeData(color: _textPrimary),
        title: Text('تفاصيل الفحص', style: TextStyle(color: _textPrimary)),
        actions: [
          // PDF Export Button
          IconButton(
            icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
            tooltip: 'تصدير PDF',
            onPressed: () => _exportPdf(context),
          ),
          // Share Button
          IconButton(
            icon: const Icon(Icons.share, color: Colors.green),
            tooltip: 'مشاركة',
            onPressed: () => _shareReport(context),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Result Header
            _buildResultHeader(resultColor, resultIcon),
            
            const SizedBox(height: 16),
            
            // Date & Time
            _buildInfoCard(
              icon: Icons.access_time,
              title: 'وقت الفحص',
              value: dateStr,
            ),
            
            const SizedBox(height: 12),
            
            // Confidence
            _buildInfoCard(
              icon: Icons.analytics_outlined,
              title: 'نسبة الثقة',
              value: '${(diagnosis.confidence * 100).toStringAsFixed(1)}%',
              valueColor: resultColor,
            ),
            
            // Override Warning
            if (diagnosis.wasOverridden) ...[
              const SizedBox(height: 12),
              _buildWarningCard(),
            ],
            
            const SizedBox(height: 16),
            
            // Sensor Data Section
            if (diagnosis.sensorVector != null) ...[
              const Text(
                'بيانات المستشعرات',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _buildSensorGrid(),
            ],
            
            const SizedBox(height: 16),
            
            // Images Section
            if (diagnosis.imagePath != null) ...[
              const Text(
                'صور الفحص',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _buildImagesSection(),
            ],
            
            const SizedBox(height: 16),
            
            // Probabilities Section
            if (diagnosis.probabilities != null) ...[
              const Text(
                'احتمالات التشخيص',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _buildProbabilitiesChart(),
            ],
            
            const SizedBox(height: 24),
            
            // Action Buttons
            _buildActionButtons(context),
          ],
        ),
      ),
    );
  }

  Widget _buildResultHeader(Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.5), width: 2),
      ),
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: color.withOpacity(0.2),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'نتيجة التشخيص',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  diagnosis.predictionArabic,
                  style: TextStyle(
                    color: color,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String value,
    Color? valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, color: _textSecondary, size: 20),
          const SizedBox(width: 12),
          Text(title, style: TextStyle(color: _textSecondary)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? _textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWarningCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, color: Colors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'تم تعديل النتيجة',
                  style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                ),
                if (diagnosis.overrideReason != null)
                  Text(
                    diagnosis.overrideReason!,
                    style: TextStyle(color: Colors.orange.shade200, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSensorGrid() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _sensorItem('Hb', '${diagnosis.hemoglobin?.toStringAsFixed(1) ?? "-"} g/dL', Colors.red),
          _sensorItem('SpO2', '${diagnosis.spo2?.toStringAsFixed(0) ?? "-"}%', Colors.blue),
          _sensorItem('BPM', '${diagnosis.heartRate?.toStringAsFixed(0) ?? "-"}', Colors.green),
        ],
      ),
    );
  }

  Widget _sensorItem(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: _textSecondary, fontSize: 12)),
      ],
    );
  }

  Widget _buildImagesSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Row(
        children: [
          if (diagnosis.imagePath != null)
            Expanded(
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(diagnosis.imagePath!),
                      height: 150,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('صورة العين', style: TextStyle(color: _textSecondary, fontSize: 10)),
                ],
              ),
            ),
          if (diagnosis.gradcamPath != null) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(diagnosis.gradcamPath!),
                      height: 150,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('GradCAM', style: TextStyle(color: _textSecondary, fontSize: 10)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProbabilitiesChart() {
    final labels = ['Anemia', 'Jaundice', 'Conjunctivitis', 'Normal'];
    final colors = [Colors.red, Colors.amber, Colors.pink, const Color(0xFF00FF88)];
    final probs = diagnosis.probabilities ?? [0.0, 0.0, 0.0, 0.0];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        children: List.generate(probs.length, (i) {
          final prob = i < probs.length ? probs[i] : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(labels[i], style: TextStyle(color: _textSecondary, fontSize: 12)),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: prob,
                    backgroundColor: _isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                    valueColor: AlwaysStoppedAnimation<Color>(colors[i]),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${(prob * 100).toStringAsFixed(0)}%',
                  style: TextStyle(color: colors[i], fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildActionButtons(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _exportPdf(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              side: BorderSide(color: Colors.red.shade400),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('تصدير PDF'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => _shareReport(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00FF88),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.share),
            label: const Text('مشاركة'),
          ),
        ),
      ],
    );
  }

  Future<void> _exportPdf(BuildContext context) async {
    debugPrint('📄 [DETAIL] Export PDF pressed');
    debugPrint('📄 [DETAIL] Patient: ${patient.name}, Diagnosis: ${diagnosis.prediction}');
    debugPrint('📄 [DETAIL] ImagePath: ${diagnosis.imagePath}');
    debugPrint('📄 [DETAIL] GradcamPath: ${diagnosis.gradcamPath}');
    
    try {
      // Load image bytes if available
      Uint8List? imageBytes;
      Uint8List? gradcamBytes;
      
      if (diagnosis.imagePath != null) {
        final imageFile = File(diagnosis.imagePath!);
        if (await imageFile.exists()) {
          imageBytes = await imageFile.readAsBytes();
          debugPrint('📄 [DETAIL] ✓ Eye image loaded: ${imageBytes.length} bytes');
        } else {
          debugPrint('📄 [DETAIL] ⚠ Eye image file not found');
        }
      }
      
      if (diagnosis.gradcamPath != null) {
        final gradcamFile = File(diagnosis.gradcamPath!);
        if (await gradcamFile.exists()) {
          gradcamBytes = await gradcamFile.readAsBytes();
          debugPrint('📄 [DETAIL] ✓ GradCAM image loaded: ${gradcamBytes.length} bytes');
        } else {
          debugPrint('📄 [DETAIL] ⚠ GradCAM file not found');
        }
      }

      debugPrint('📄 [DETAIL] Calling PdfService.previewReport...');
      await PdfService().previewReport(
        diagnosis: diagnosis,
        patient: patient,
        eyeImage: imageBytes,
        gradcamImage: gradcamBytes,
      );
      debugPrint('📄 [DETAIL] ✓ PDF preview complete');
    } catch (e, stackTrace) {
      debugPrint('📄 [DETAIL] ❌ PDF Error: $e');
      debugPrint('📄 [DETAIL] StackTrace: $stackTrace');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في تصدير PDF: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _shareReport(BuildContext context) async {
    debugPrint('📄 [DETAIL] Share pressed');
    
    try {
      Uint8List? imageBytes;
      Uint8List? gradcamBytes;
      
      if (diagnosis.imagePath != null) {
        final imageFile = File(diagnosis.imagePath!);
        if (await imageFile.exists()) {
          imageBytes = await imageFile.readAsBytes();
        }
      }
      
      if (diagnosis.gradcamPath != null) {
        final gradcamFile = File(diagnosis.gradcamPath!);
        if (await gradcamFile.exists()) {
          gradcamBytes = await gradcamFile.readAsBytes();
        }
      }

      debugPrint('📄 [DETAIL] Calling PdfService.shareReport...');
      await PdfService().shareReport(
        diagnosis: diagnosis,
        patient: patient,
        eyeImage: imageBytes,
        gradcamImage: gradcamBytes,
      );
      debugPrint('📄 [DETAIL] ✓ Share complete');
    } catch (e, stackTrace) {
      debugPrint('📄 [DETAIL] ❌ Share Error: $e');
      debugPrint('📄 [DETAIL] StackTrace: $stackTrace');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في المشاركة: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}
