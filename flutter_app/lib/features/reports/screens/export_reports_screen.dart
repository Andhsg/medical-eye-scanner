import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/export_service.dart';
import '../../../core/services/theme_service.dart';

/// Export Reports Screen - Comprehensive data export
/// شاشة تصدير التقارير الشاملة
class ExportReportsScreen extends StatefulWidget {
  const ExportReportsScreen({super.key});

  @override
  State<ExportReportsScreen> createState() => _ExportReportsScreenState();
}

class _ExportReportsScreenState extends State<ExportReportsScreen> {
  final ExportService _exportService = ExportService();
  
  bool _isLoading = true;
  bool _isExporting = false;
  String _exportStatus = '';
  Map<String, int> _stats = {};

  // Theme helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F5F5);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : Colors.black87;
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : Colors.grey.shade600;
  Color get _borderColor => _isDark ? const Color(0xFF30363D) : Colors.grey.shade300;
  Color get _primaryColor => const Color(0xFF58A6FF);

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() => _isLoading = true);
    try {
      final stats = await _exportService.getSummaryStats();
      setState(() {
        _stats = stats;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading stats: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _exportJson() async {
    setState(() {
      _isExporting = true;
      _exportStatus = 'جاري تصدير JSON...';
    });

    try {
      await _exportService.shareJson();
      setState(() => _exportStatus = '✓ تم التصدير بنجاح');
    } catch (e) {
      setState(() => _exportStatus = '❌ خطأ: $e');
    } finally {
      setState(() => _isExporting = false);
    }
  }

  Future<void> _exportPdf() async {
    setState(() {
      _isExporting = true;
      _exportStatus = 'جاري إنشاء PDF...';
    });

    try {
      await _exportService.sharePdf();
      setState(() => _exportStatus = '✓ تم التصدير بنجاح');
    } catch (e) {
      setState(() => _exportStatus = '❌ خطأ: $e');
    } finally {
      setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios, color: _textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'تصدير التقارير',
          style: GoogleFonts.cairo(
            fontWeight: FontWeight.bold,
            color: _textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: _primaryColor))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Info
                  _buildInfoCard(),
                  const SizedBox(height: 24),
                  
                  // Statistics Summary
                  _buildSectionTitle('ملخص البيانات'),
                  const SizedBox(height: 12),
                  _buildStatsGrid(),
                  const SizedBox(height: 24),
                  
                  // Export Options
                  _buildSectionTitle('خيارات التصدير'),
                  const SizedBox(height: 12),
                  _buildExportOptions(),
                  
                  // Export Status
                  if (_exportStatus.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _exportStatus.contains('✓')
                              ? Colors.green.withOpacity(0.1)
                              : _exportStatus.contains('❌')
                                  ? Colors.red.withOpacity(0.1)
                                  : _primaryColor.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _exportStatus.contains('✓')
                                ? Colors.green.withOpacity(0.3)
                                : _exportStatus.contains('❌')
                                    ? Colors.red.withOpacity(0.3)
                                    : _primaryColor.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (_isExporting)
                              Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _primaryColor,
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Text(
                                _exportStatus,
                                style: GoogleFonts.cairo(
                                  color: _textPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildInfoCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [_primaryColor, _primaryColor.withOpacity(0.7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _primaryColor.withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          const Icon(Icons.description_rounded, size: 48, color: Colors.white),
          const SizedBox(height: 12),
          Text(
            'تقرير شامل',
            style: GoogleFonts.cairo(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'تصدير جميع بيانات المرضى والتشخيصات',
            style: GoogleFonts.cairo(
              fontSize: 14,
              color: Colors.white.withOpacity(0.9),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: GoogleFonts.cairo(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: _textPrimary,
      ),
    );
  }

  Widget _buildStatsGrid() {
    return Row(
      children: [
        Expanded(child: _buildStatCard('المرضى', '${_stats['patients'] ?? 0}', Icons.people_rounded, Colors.blue)),
        const SizedBox(width: 12),
        Expanded(child: _buildStatCard('الفحوصات', '${_stats['diagnoses'] ?? 0}', Icons.assignment_rounded, Colors.green)),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.cairo(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: _textPrimary,
            ),
          ),
          Text(
            label,
            style: GoogleFonts.cairo(
              fontSize: 12,
              color: _textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExportOptions() {
    return Column(
      children: [
        _buildExportButton(
          icon: Icons.code_rounded,
          title: 'تصدير JSON',
          subtitle: 'بيانات خام للتحليل',
          color: Colors.orange,
          onTap: _isExporting ? null : _exportJson,
        ),
        const SizedBox(height: 12),
        _buildExportButton(
          icon: Icons.picture_as_pdf_rounded,
          title: 'تصدير PDF',
          subtitle: 'تقرير منسق متعدد الصفحات',
          color: Colors.red,
          onTap: _isExporting ? null : _exportPdf,
        ),
      ],
    );
  }

  Widget _buildExportButton({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.cairo(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: _textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.cairo(
                        fontSize: 12,
                        color: _textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                color: _textSecondary,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
