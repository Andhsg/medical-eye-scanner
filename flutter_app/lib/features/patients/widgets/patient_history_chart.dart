import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/models/diagnosis.dart';
import '../../../core/services/theme_service.dart';

/// Patient History Summary - Shows summary stats instead of complex chart
class PatientHistoryChart extends StatelessWidget {
  final List<Diagnosis> diagnoses;
  
  const PatientHistoryChart({super.key, required this.diagnoses});

  // Theme helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1A1A1A);
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  Color get _borderColor => _isDark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);

  @override
  Widget build(BuildContext context) {
    if (diagnoses.isEmpty) {
      return const SizedBox.shrink();
    }

    // Calculate stats
    final diagnosesWithHb = diagnoses.where((d) => d.hemoglobin != null).toList();
    final diagnosesWithSpo2 = diagnoses.where((d) => d.spo2 != null).toList();
    
    double? avgHb, minHb, maxHb;
    double? avgSpo2, minSpo2, maxSpo2;
    
    if (diagnosesWithHb.isNotEmpty) {
      final values = diagnosesWithHb.map((d) => d.hemoglobin!).toList();
      avgHb = values.reduce((a, b) => a + b) / values.length;
      minHb = values.reduce((a, b) => a < b ? a : b);
      maxHb = values.reduce((a, b) => a > b ? a : b);
    }
    
    if (diagnosesWithSpo2.isNotEmpty) {
      final values = diagnosesWithSpo2.map((d) => d.spo2!).toList();
      avgSpo2 = values.reduce((a, b) => a + b) / values.length;
      minSpo2 = values.reduce((a, b) => a < b ? a : b);
      maxSpo2 = values.reduce((a, b) => a > b ? a : b);
    }

    // Count by condition
    int normalCount = 0, anemiaCount = 0, jaundiceCount = 0, conjCount = 0;
    for (var d in diagnoses) {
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
          conjCount++;
          break;
      }
    }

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
          Text('ملخص الفحوصات', style: GoogleFonts.cairo(
            fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary)),
          const SizedBox(height: 12),
          
          // Condition Summary
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (normalCount > 0) _buildConditionChip('سليم', normalCount, Colors.green),
              if (anemiaCount > 0) _buildConditionChip('فقر دم', anemiaCount, Colors.red),
              if (jaundiceCount > 0) _buildConditionChip('يرقان', jaundiceCount, Colors.amber),
              if (conjCount > 0) _buildConditionChip('التهاب', conjCount, Colors.pink),
            ],
          ),
          
          if (avgHb != null || avgSpo2 != null) ...[
            const SizedBox(height: 16),
            Divider(color: _borderColor),
            const SizedBox(height: 12),
          ],
          
          // Hemoglobin Stats
          if (avgHb != null)
            _buildStatRow(
              'Hemoglobin',
              '${avgHb.toStringAsFixed(1)} g/dL',
              'المدى: ${minHb!.toStringAsFixed(1)} - ${maxHb!.toStringAsFixed(1)}',
              Colors.red,
            ),
          
          // SpO2 Stats
          if (avgSpo2 != null) ...[
            const SizedBox(height: 12),
            _buildStatRow(
              'SpO2',
              '${avgSpo2.toStringAsFixed(0)}%',
              'المدى: ${minSpo2!.toStringAsFixed(0)} - ${maxSpo2!.toStringAsFixed(0)}%',
              Colors.blue,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConditionChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text('$label ($count)', style: TextStyle(
            fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildStatRow(String title, String value, String subtitle, Color color) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            title == 'Hemoglobin' ? Icons.bloodtype : Icons.air,
            color: color,
            size: 18,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 12, color: _textSecondary)),
              Text(value, style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary)),
            ],
          ),
        ),
        Text(subtitle, style: TextStyle(fontSize: 11, color: _textSecondary)),
      ],
    );
  }
}
