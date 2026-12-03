import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../../../core/models/patient.dart';
import '../../../core/models/diagnosis.dart';
import '../../../core/repositories/patient_repository.dart';
import '../../../core/repositories/diagnosis_repository.dart';
import '../../../core/services/pdf_service.dart';
import 'patient_form_screen.dart';
import 'diagnosis_detail_screen.dart';
import '../../diagnosis/screens/diagnosis_flow_screen.dart';
import '../widgets/patient_history_chart.dart';
import '../../../core/services/theme_service.dart';
import '../../vision/widgets/patient_vision_section.dart';

/// Patient Detail Screen - Shows patient info and diagnosis history
class PatientDetailScreen extends StatefulWidget {
  final Patient patient;

  const PatientDetailScreen({super.key, required this.patient});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  final _diagnosisRepository = DiagnosisRepository();
  final _patientRepository = PatientRepository();
  
  late Patient _patient;
  List<Diagnosis> _diagnoses = [];
  bool _isLoading = true;

  // Theme helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FA);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1A1A1A);
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  Color get _borderColor => _isDark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);

  @override
  void initState() {
    super.initState();
    _patient = widget.patient;
    _loadDiagnoses();
  }

  Future<void> _loadDiagnoses() async {
    setState(() => _isLoading = true);
    try {
      final diagnoses = await _diagnosisRepository.getDiagnosesByPatientId(_patient.id);
      setState(() {
        _diagnoses = diagnoses;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _editPatient() async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PatientFormScreen(patient: _patient)),
    );
    if (result == true) {
      // Reload patient data
      final updated = await _patientRepository.getPatientById(_patient.id);
      if (updated != null && mounted) {
        setState(() => _patient = updated);
      }
    }
  }

  Future<void> _deletePatient() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        title: const Text('حذف المريض', style: TextStyle(color: Colors.white)),
        content: Text(
          'هل أنت متأكد من حذف "${_patient.name}"؟\nسيتم حذف جميع الفحوصات المرتبطة.',
          style: const TextStyle(color: Colors.grey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _patientRepository.deletePatient(_patient.id);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Future<void> _startNewDiagnosis() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DiagnosisFlowScreen(patient: _patient),
      ),
    );
    _loadDiagnoses();
  }

  Future<void> _exportPatientPdf() async {
    if (_diagnoses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('لا توجد تشخيصات لتصديرها'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('جاري إنشاء تقرير ${_patient.name} (${_diagnoses.length} فحوصات)...'),
        backgroundColor: const Color(0xFF58A6FF),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 2),
      ),
    );
    
    try {
      debugPrint('📄 [PDF] Exporting ${_diagnoses.length} diagnoses for ${_patient.name}');
      
      // Build data structure for comprehensive report - ALL diagnoses
      final data = {
        'exportDate': DateTime.now().toIso8601String(),
        'totalPatients': 1,
        'totalDiagnoses': _diagnoses.length,
        'patients': [
          {
            'patient': _patient.toMap(),
            'diagnosesCount': _diagnoses.length,
            'diagnoses': _diagnoses.map((d) {
              debugPrint('📄 [PDF] Including: ${d.prediction} @ ${d.timestamp}');
              return d.toMap();
            }).toList(),
          }
        ],
      };
      
      // Generate PDF and share directly
      final pdfBytes = await PdfService().generateComprehensiveReport(data);
      debugPrint('📄 [PDF] Generated ${pdfBytes.length} bytes');
      
      await Printing.sharePdf(
        bytes: pdfBytes,
        filename: 'تقرير_${_patient.name}.pdf',
      );
      
      debugPrint('📄 [PDF] ✓ Share dialog opened');
    } catch (e) {
      debugPrint('❌ PDF Export Error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('خطأ في التصدير: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        iconTheme: IconThemeData(color: _textPrimary),
        title: Text(_patient.name, style: TextStyle(color: _textPrimary)),
        actions: [
          IconButton(
            icon: Icon(Icons.picture_as_pdf, color: Colors.red.shade400),
            tooltip: 'تصدير PDF',
            onPressed: _exportPatientPdf,
          ),
          IconButton(
            icon: Icon(Icons.edit, color: _textPrimary),
            onPressed: _editPatient,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: _deletePatient,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startNewDiagnosis,
        backgroundColor: const Color(0xFF00FF88),
        icon: const Icon(Icons.medical_services, color: Colors.black),
        label: const Text('فحص جديد', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
      ),
      body: RefreshIndicator(
        onRefresh: _loadDiagnoses,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Patient Info Card
            _buildPatientInfoCard(),
            
            const SizedBox(height: 16),
            
            // History Chart (if there are diagnoses with sensor data)
            if (_diagnoses.isNotEmpty)
              PatientHistoryChart(diagnoses: _diagnoses),

            const SizedBox(height: 16),

            // قياس النظر — vision tests linked to this patient's record
            PatientVisionSection(
              patientId: _patient.id.toString(),
              patientName: _patient.name,
              age: int.tryParse('${_patient.age}'),
            ),
            
            const SizedBox(height: 20),
            
            // Diagnosis History Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'سجل الفحوصات',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${_diagnoses.length} فحص',
                  style: TextStyle(color: _textSecondary),
                ),
              ],
            ),
            
            const SizedBox(height: 12),
            
            // Diagnosis List
            if (_isLoading)
              Center(child: CircularProgressIndicator(color: _isDark ? const Color(0xFF00D9FF) : const Color(0xFF1976D2)))
            else if (_diagnoses.isEmpty)
              _buildEmptyDiagnoses()
            else
              ..._diagnoses.map((d) => _buildDiagnosisCard(d)),
          ],
        ),
      ),
    );
  }

  Widget _buildPatientInfoCard() {
    final skinColors = [
      const Color(0xFFFFDBC4),
      const Color(0xFFE5C298),
      const Color(0xFFC8A076),
      const Color(0xFFA67C52),
      const Color(0xFF8B5A2B),
      const Color(0xFF5C4033),
    ];
    
    final primaryColor = _isDark ? const Color(0xFF00D9FF) : const Color(0xFF1976D2);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: primaryColor.withOpacity(0.2),
                child: Text(
                  _patient.name.isNotEmpty ? _patient.name[0].toUpperCase() : '?',
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 24,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _patient.name,
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_patient.age} سنة • ${_patient.gender == 'male' ? 'ذكر' : _patient.gender == 'female' ? 'أنثى' : 'غير محدد'}',
                      style: TextStyle(color: _textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: skinColors[_patient.skinTone - 1],
                  shape: BoxShape.circle,
                  border: Border.all(color: _borderColor, width: 2),
                ),
              ),
            ],
          ),
          if (_patient.phone != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.phone, size: 16, color: _textSecondary),
                const SizedBox(width: 8),
                Text(_patient.phone!, style: TextStyle(color: _textSecondary)),
              ],
            ),
          ],
          if (_patient.notes != null) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.notes, size: 16, color: _textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_patient.notes!, style: TextStyle(color: _textSecondary)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyDiagnoses() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        children: [
          Icon(Icons.medical_services_outlined, size: 48, color: _textSecondary),
          const SizedBox(height: 12),
          Text(
            'لا توجد فحوصات بعد',
            style: TextStyle(color: _textSecondary, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            'اضغط على "فحص جديد" للبدء',
            style: TextStyle(color: _textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosisCard(Diagnosis diagnosis) {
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: resultColor.withOpacity(0.5)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: resultColor.withOpacity(0.2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: diagnosis.imagePath != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(diagnosis.imagePath!), fit: BoxFit.cover),
                )
              : Icon(resultIcon, color: resultColor),
        ),
        title: Text(
          diagnosis.predictionArabic,
          style: TextStyle(
            color: resultColor,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(dateStr, style: TextStyle(color: _textSecondary, fontSize: 12)),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  'الثقة: ${(diagnosis.confidence * 100).toStringAsFixed(0)}%',
                  style: TextStyle(color: _textSecondary, fontSize: 12),
                ),
                if (diagnosis.hemoglobin != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Hb: ${diagnosis.hemoglobin!.toStringAsFixed(1)}',
                    style: TextStyle(color: _textSecondary, fontSize: 12),
                  ),
                ],
              ],
            ),
          ],
        ),
        trailing: Icon(Icons.chevron_right, color: _textSecondary),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DiagnosisDetailScreen(
                diagnosis: diagnosis,
                patient: _patient,
              ),
            ),
          );
        },
      ),
    );
  }
}
