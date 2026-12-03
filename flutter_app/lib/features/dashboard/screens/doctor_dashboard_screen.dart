import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:fl_chart/fl_chart.dart';

import '../../../core/services/theme_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/app_config_service.dart';
import '../../../core/repositories/diagnosis_repository.dart';
import '../../../core/models/diagnosis.dart';

/// Doctor Dashboard Screen - Statistics and Overview
/// لوحة إحصائيات الطبيب - نظرة عامة على الفحوصات
class DoctorDashboardScreen extends StatefulWidget {
  const DoctorDashboardScreen({super.key});

  @override
  State<DoctorDashboardScreen> createState() => _DoctorDashboardScreenState();
}

class _DoctorDashboardScreenState extends State<DoctorDashboardScreen> {
  final DiagnosisRepository _repository = DiagnosisRepository();
  
  List<Diagnosis> _allDiagnoses = [];
  bool _isLoading = true;
  
  // Statistics
  int _totalExams = 0;
  int _todayExams = 0;
  int _thisMonthExams = 0;
  double _avgConfidence = 0.0;
  
  // Disease distribution
  int _normalCount = 0;
  int _anemiaCount = 0;
  int _jaundiceCount = 0;
  int _conjunctivitisCount = 0;

  // Theme helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FA);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1A1A1A);
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  Color get _borderColor => _isDark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);
  Color get _primaryColor => _isDark ? const Color(0xFF00D9FF) : const Color(0xFF1976D2);

  @override
  void initState() {
    super.initState();
    _loadStatistics();
  }

  Future<void> _loadStatistics() async {
    setState(() => _isLoading = true);
    
    try {
      final currentMode = AppConfigService.instance.isPersonalMode ? 'personal' : 'doctor';
      final userId = AuthService().currentUserId ?? (currentMode == 'personal' ? 'personal_user' : '');
      debugPrint('📊 [DASHBOARD] Loading stats for mode: $currentMode');
      _allDiagnoses = await _repository.getDiagnosesByUserId(userId, appMode: currentMode);
      
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final monthStart = DateTime(now.year, now.month, 1);
      
      _totalExams = _allDiagnoses.length;
      _todayExams = _allDiagnoses.where((d) => 
          d.timestamp.isAfter(todayStart)).length;
      _thisMonthExams = _allDiagnoses.where((d) => 
          d.timestamp.isAfter(monthStart)).length;
      
      if (_allDiagnoses.isNotEmpty) {
        _avgConfidence = _allDiagnoses
            .map((d) => d.confidence)
            .reduce((a, b) => a + b) / _allDiagnoses.length;
        // confidence is 0-1, so multiply by 100 only for display
        _avgConfidence = _avgConfidence * 100;
        if (_avgConfidence > 100) _avgConfidence = 100; // Cap at 100%
      }
      
      // Count diseases
      _normalCount = 0;
      _anemiaCount = 0;
      _jaundiceCount = 0;
      _conjunctivitisCount = 0;
      
      for (var d in _allDiagnoses) {
        switch (d.prediction.toLowerCase()) {
          case 'normal':
          case 'healthy':
            _normalCount++;
            break;
          case 'anemia':
            _anemiaCount++;
            break;
          case 'jaundice':
            _jaundiceCount++;
            break;
          case 'conjunctivitis':
            _conjunctivitisCount++;
            break;
        }
      }
    } catch (e) {
      debugPrint('Error loading statistics: $e');
    }
    
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        title: Text('لوحة الإحصائيات', 
          style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: _textPrimary)),
        iconTheme: IconThemeData(color: _textPrimary),
        elevation: 0,
      ),
      body: _isLoading 
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadStatistics,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Quick Stats Row
                    _buildQuickStats(),
                    const SizedBox(height: 24),
                    
                    // Disease Distribution Chart
                    _buildDiseaseChart(),
                    const SizedBox(height: 24),
                    
                    // Recent Diagnoses
                    _buildRecentDiagnoses(),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildQuickStats() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.1,
      children: [
        _buildStatCard('إجمالي الفحوصات', '$_totalExams', Icons.analytics_rounded, _primaryColor),
        _buildStatCard('اليوم', '$_todayExams', Icons.today_rounded, Colors.green),
        _buildStatCard('هذا الشهر', '$_thisMonthExams', Icons.calendar_month_rounded, Colors.orange),
        _buildStatCard('دقة التشخيص', '${_avgConfidence.toStringAsFixed(1)}%', Icons.verified_rounded, Colors.purple),
      ],
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
        boxShadow: _isDark ? null : [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
              Icon(Icons.trending_up_rounded, color: Colors.green.shade400, size: 16),
            ],
          ),
          Text(value, style: GoogleFonts.cairo(
            fontSize: 20, fontWeight: FontWeight.bold, color: _textPrimary)),
          Text(title, style: TextStyle(fontSize: 11, color: _textSecondary)),
        ],
      ),
    );
  }

  Widget _buildDiseaseChart() {
    final total = _normalCount + _anemiaCount + _jaundiceCount + _conjunctivitisCount;
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('توزيع التشخيصات', style: GoogleFonts.cairo(
            fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary)),
          const SizedBox(height: 20),
          
          if (total == 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Text('لا توجد بيانات بعد', style: TextStyle(color: _textSecondary)),
              ),
            )
          else
            Row(
              children: [
                // Pie Chart
                SizedBox(
                  height: 150,
                  width: 150,
                  child: PieChart(
                    PieChartData(
                      sectionsSpace: 2,
                      centerSpaceRadius: 30,
                      sections: [
                        PieChartSectionData(
                          value: _normalCount.toDouble(),
                          color: Colors.green,
                          title: '',
                          radius: 40,
                        ),
                        PieChartSectionData(
                          value: _anemiaCount.toDouble(),
                          color: Colors.red,
                          title: '',
                          radius: 40,
                        ),
                        PieChartSectionData(
                          value: _jaundiceCount.toDouble(),
                          color: Colors.amber,
                          title: '',
                          radius: 40,
                        ),
                        PieChartSectionData(
                          value: _conjunctivitisCount.toDouble(),
                          color: Colors.pink,
                          title: '',
                          radius: 40,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                
                // Legend
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildLegendItem('سليم', _normalCount, Colors.green),
                      _buildLegendItem('فقر الدم', _anemiaCount, Colors.red),
                      _buildLegendItem('اليرقان', _jaundiceCount, Colors.amber),
                      _buildLegendItem('التهاب الملتحمة', _conjunctivitisCount, Colors.pink),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: TextStyle(fontSize: 12, color: _textPrimary))),
          Text('$count', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _textSecondary)),
        ],
      ),
    );
  }

  Widget _buildRecentDiagnoses() {
    final recent = _allDiagnoses.take(5).toList();
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('آخر التشخيصات', style: GoogleFonts.cairo(
                fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary)),
              Text('${_allDiagnoses.length} إجمالي', style: TextStyle(color: _textSecondary, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 16),
          
          if (recent.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('لا توجد تشخيصات بعد', style: TextStyle(color: _textSecondary)),
              ),
            )
          else
            ...recent.map((d) => _buildDiagnosisRow(d)),
        ],
      ),
    );
  }

  Widget _buildDiagnosisRow(Diagnosis d) {
    final color = d.isHealthy ? Colors.green : Colors.red;
    final dateStr = '${d.timestamp.day}/${d.timestamp.month}/${d.timestamp.year}';
    
    return GestureDetector(
      onTap: () => _showDiagnosisDetails(d),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                d.isHealthy ? Icons.check_circle_rounded : Icons.warning_rounded,
                color: color,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.predictionArabic, style: TextStyle(
                    fontWeight: FontWeight.bold, color: _textPrimary)),
                  Text('${(d.confidence * 100).toStringAsFixed(1)}% ثقة • $dateStr',
                    style: TextStyle(fontSize: 11, color: _textSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded, color: _textSecondary),
          ],
        ),
      ),
    );
  }

  void _showDiagnosisDetails(Diagnosis d) {
    final color = d.isHealthy ? Colors.green : Colors.red;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(d.isHealthy ? Icons.check_circle : Icons.warning, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(d.predictionArabic, 
                style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: _textPrimary)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildDetailRow('التاريخ', '${d.timestamp.day}/${d.timestamp.month}/${d.timestamp.year}'),
            _buildDetailRow('الثقة', '${(d.confidence * 100).toStringAsFixed(1)}%'),
            if (d.hemoglobin != null)
              _buildDetailRow('Hemoglobin', '${d.hemoglobin!.toStringAsFixed(1)} g/dL'),
            if (d.spo2 != null)
              _buildDetailRow('SpO2', '${d.spo2!.toStringAsFixed(0)}%'),
            if (d.heartRate != null)
              _buildDetailRow('معدل النبض', '${d.heartRate!.toStringAsFixed(0)} bpm'),
            if (d.doctorNotes != null && d.doctorNotes!.isNotEmpty)
              _buildDetailRow('ملاحظات', d.doctorNotes!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('إغلاق', style: TextStyle(color: _primaryColor)),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: _textSecondary, fontSize: 13)),
          Text(value, style: TextStyle(color: _textPrimary, fontWeight: FontWeight.w500, fontSize: 13)),
        ],
      ),
    );
  }
}
