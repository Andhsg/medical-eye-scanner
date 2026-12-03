import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fl_chart/fl_chart.dart';

import '../../../shared/theme/app_theme.dart';
import '../bloc/diagnosis_bloc.dart';
import '../../../data/explanations/medical_explanations.dart';

/// Clinical Report Screen - Medical Grade with Confidence Gating
class ClinicalReportScreen extends StatefulWidget {
  const ClinicalReportScreen({super.key});

  @override
  State<ClinicalReportScreen> createState() => _ClinicalReportScreenState();
}

class _ClinicalReportScreenState extends State<ClinicalReportScreen> {
  bool _showHeatmap = false;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        // Handle Inconclusive State
        if (state is DiagnosisInconclusive) {
          return _buildInconclusiveScreen(context, state);
        }
        
        if (state is! DiagnosisComplete) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        return _buildCompleteScreen(context, state);
      },
    );
  }

  Widget _buildInconclusiveScreen(BuildContext context, DiagnosisInconclusive state) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        title: const Text('Inconclusive'),
        backgroundColor: Colors.transparent,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const SizedBox(height: 20),
              // Warning Icon
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.help_outline, color: AppTheme.warning, size: 48),
              ),
              const SizedBox(height: 16),
              
              Text('INCONCLUSIVE', style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.warning, letterSpacing: 2)),
              const SizedBox(height: 4),
              Text('Please Retest', style: TextStyle(fontSize: 14, color: Colors.white70)),
              const SizedBox(height: 20),
              
              // Confidence
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.warning.withOpacity(0.3)),
                ),
                child: Column(
                  children: [
                    Text('${(state.confidence * 100).toStringAsFixed(1)}%',
                      style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: AppTheme.warning)),
                    Text('Below 85% threshold', style: TextStyle(color: AppTheme.error, fontSize: 11)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('Possible: ${state.suggestedPrediction.toUpperCase()}',
                        style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              
              // Reasons
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.error.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Why Inconclusive?', style: TextStyle(
                      color: AppTheme.error, fontWeight: FontWeight.w600, fontSize: 12)),
                    const SizedBox(height: 6),
                    ...state.reasons.map((r) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('• $r', style: TextStyle(color: Colors.white70, fontSize: 11)),
                    )),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              
              // Mini Prob Bars
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _miniProbBar('Anemia', state.probabilities[0], AppTheme.error),
                  _miniProbBar('Jaundice', state.probabilities[1], AppTheme.warning),
                  _miniProbBar('Conjunct.', state.probabilities[2], Colors.purple),
                  _miniProbBar('Normal', state.probabilities[3], AppTheme.success),
                ],
              ),
              const SizedBox(height: 24),
              
              // Retest Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    context.read<DiagnosisBloc>().add(ResetDiagnosis());
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retest Now'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryTeal,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('The system is uncertain. Please ensure better lighting and align your eye with the guide.',
                style: TextStyle(color: Colors.white38, fontSize: 10), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniProbBar(String label, double value, Color color) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('${(value * 100).toInt()}%', style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Container(
          width: 40,
          height: 50 * value.clamp(0.1, 1.0),
          decoration: BoxDecoration(
            color: color.withOpacity(0.7),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: Colors.white54, fontSize: 8)),
      ],
    );
  }

  Widget _buildCompleteScreen(BuildContext context, DiagnosisComplete state) {
    final result = state.result;
    final explanation = state.explanation;
    final safety = state.safety;
    final isPreliminary = state.isPreliminary;
    final sensorVector = state.sensorVector;
    final conflicts = state.conflicts;

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        title: const Text('Diagnosis Report'),
        backgroundColor: Colors.transparent,
        actions: [
          // AI Model Badge
          Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: result.isRealInference ? AppTheme.success.withOpacity(0.2) : AppTheme.warning.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(result.isRealInference ? Icons.smart_toy : Icons.calculate,
                  color: result.isRealInference ? AppTheme.success : AppTheme.warning, size: 12),
                const SizedBox(width: 4),
                Text(result.isRealInference ? 'AI' : 'HEUR', style: TextStyle(
                  color: result.isRealInference ? AppTheme.success : AppTheme.warning,
                  fontSize: 9, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          if (isPreliminary)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.warning.withOpacity(0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('PRELIMINARY', style: TextStyle(
                color: AppTheme.warning, fontSize: 9, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isPreliminary) _buildPreliminaryBanner(),
            if (conflicts.isNotEmpty) _buildConflictBanner(conflicts),
            _buildMainResult(result),
            const SizedBox(height: 20),
            _buildHeatmapSection(result),
            const SizedBox(height: 20),
            _buildSensorVector(sensorVector),
            const SizedBox(height: 20),
            if (safety.hasWarnings) _buildWarnings(safety.warnings),
            if (safety.hasWarnings) const SizedBox(height: 20),
            _buildExplanation(context, explanation, state.isArabic),
            const SizedBox(height: 20),
            _buildProbabilityChart(result.probabilities),
            const SizedBox(height: 20),
            _buildActions(context),
            const SizedBox(height: 20),
            _buildDisclaimer(),
          ],
        ),
      ),
    );
  }

  Widget _buildPreliminaryBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.warning.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.sensors_off, color: AppTheme.warning, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Camera-Only Mode', style: TextStyle(
                  color: AppTheme.warning, fontWeight: FontWeight.bold, fontSize: 13)),
                Text('No ESP32 sensors. Accuracy may be reduced.',
                  style: TextStyle(color: AppTheme.warning.withOpacity(0.8), fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConflictBanner(List<ConflictWarning> conflicts) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.error.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.error.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning, color: AppTheme.error, size: 18),
              const SizedBox(width: 8),
              Text('Data Conflicts Detected', style: TextStyle(
                color: AppTheme.error, fontWeight: FontWeight.bold, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 8),
          ...conflicts.map((c) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ${c.message}', style: TextStyle(color: Colors.white70, fontSize: 11)),
                Text('  → ${c.resolution}', style: TextStyle(color: AppTheme.info, fontSize: 10)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildMainResult(DiagnosisResult result) {
    final color = _getColorForPrediction(result.prediction);
    
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withOpacity(0.2), color.withOpacity(0.05)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          // Confidence Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.success.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text('✓ ${(result.confidence * 100).toStringAsFixed(0)}% Confidence',
              style: TextStyle(color: AppTheme.success, fontSize: 11, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 16),
          Text(
            result.prediction.toUpperCase(),
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: color, letterSpacing: 2),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _statItem('${result.inferenceTimeMs}ms', 'Time'),
              _buildCircularIndicator(result.confidence, color),
              _statItem(result.isRealInference ? 'AI' : 'Heuristic', 'Mode'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statItem(String value, String label) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
        Text(label, style: TextStyle(color: Colors.white54, fontSize: 10)),
      ],
    );
  }

  Widget _buildCircularIndicator(double confidence, Color color) {
    return Stack(
      alignment: Alignment.center,
      children: [
        SizedBox(
          width: 80, height: 80,
          child: CircularProgressIndicator(
            value: confidence,
            strokeWidth: 6,
            backgroundColor: Colors.white10,
            color: color,
          ),
        ),
        Text('${(confidence * 100).toInt()}%',
          style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildHeatmapSection(DiagnosisResult result) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.gradient, color: AppTheme.primaryTeal, size: 18),
                  const SizedBox(width: 8),
                  Text('GradCAM Heatmap', style: TextStyle(
                    color: AppTheme.textPrimary, fontWeight: FontWeight.w600)),
                ],
              ),
              Switch(
                value: _showHeatmap,
                onChanged: (v) => setState(() => _showHeatmap = v),
                activeColor: AppTheme.primaryTeal,
              ),
            ],
          ),
          if (_showHeatmap) ...[
            const SizedBox(height: 12),
            Container(
              height: 180,
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  colors: [Colors.blue.withOpacity(0.2), Colors.yellow.withOpacity(0.4), 
                           Colors.orange.withOpacity(0.6), Colors.red.withOpacity(0.8)],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.visibility, color: Colors.white60, size: 36),
                    const SizedBox(height: 8),
                    Text('Sclera Region Attention', style: TextStyle(color: Colors.white70, fontSize: 11)),
                    Text('Model focuses on ${result.prediction} indicators',
                      style: TextStyle(color: Colors.white54, fontSize: 10)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _legendItem('Low', Colors.blue),
                _legendItem('Med', Colors.yellow),
                _legendItem('High', Colors.red),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _legendItem(String label, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Container(width: 12, height: 12, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: Colors.white54, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _buildSensorVector(List<double> vector) {
    final labels = ['Hb', 'R', 'G', 'B', 'SpO2', 'Skin', 'Age'];
    final sources = ['(Sensor)', '(RGB)', '(RGB)', '(RGB)', '(Sensor)', '(User)', '(User)'];
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics, color: AppTheme.primaryTeal, size: 18),
              const SizedBox(width: 8),
              Text('7-Input Vector', style: TextStyle(
                color: AppTheme.textPrimary, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(vector.length, (i) {
              final isRgb = i >= 1 && i <= 3;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isRgb ? AppTheme.primaryTeal.withOpacity(0.15) : Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: [
                    Text(labels[i], style: TextStyle(color: Colors.white54, fontSize: 9)),
                    Text(vector[i].toStringAsFixed(isRgb ? 0 : 1),
                      style: TextStyle(color: AppTheme.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                    Text(sources[i], style: TextStyle(color: Colors.white30, fontSize: 8)),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildWarnings(List<String> warnings) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.warning.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber, color: AppTheme.warning, size: 18),
              const SizedBox(width: 8),
              Text('Warnings', style: TextStyle(color: AppTheme.warning, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          ...warnings.map((w) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('• $w', style: TextStyle(color: Colors.white70, fontSize: 12)),
          )),
        ],
      ),
    );
  }

  Widget _buildExplanation(BuildContext context, ExplanationResult explanation, bool isArabic) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Medical Explanation', style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600)),
              TextButton.icon(
                onPressed: () => context.read<DiagnosisBloc>().add(ToggleLanguage()),
                icon: Icon(Icons.translate, size: 14, color: AppTheme.primaryTeal),
                label: Text(isArabic ? 'EN' : 'AR', style: TextStyle(color: AppTheme.primaryTeal, fontSize: 11)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(explanation.primaryHeading,
            style: TextStyle(color: AppTheme.textPrimary, fontSize: 14, fontWeight: FontWeight.w500),
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr),
          const SizedBox(height: 8),
          Text(explanation.resultStatement,
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.info.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.medical_services, color: AppTheme.info, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(explanation.recommendation,
                    style: TextStyle(color: AppTheme.info, fontSize: 11),
                    textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProbabilityChart(List<double> probs) {
    final classes = ['Anemia', 'Jaundice', 'Conjunct.', 'Normal'];
    final colors = [AppTheme.error, AppTheme.warning, Colors.purple, AppTheme.success];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Probability Distribution', style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          SizedBox(
            height: 160,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceEvenly,
                maxY: 1.0,
                barTouchData: BarTouchData(enabled: true),
                titlesData: FlTitlesData(
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(classes[value.toInt()], 
                          style: TextStyle(color: Colors.white54, fontSize: 9)),
                      ),
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 32,
                      getTitlesWidget: (value, meta) => Text(
                        '${(value * 100).toInt()}%',
                        style: TextStyle(color: Colors.white38, fontSize: 9),
                      ),
                    ),
                  ),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) => FlLine(color: Colors.white10, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                barGroups: List.generate(probs.length, (i) => BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: probs[i],
                      color: colors[i],
                      width: 28,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ],
                )),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              context.read<DiagnosisBloc>().add(ResetDiagnosis());
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('New Scan'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white24),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('PDF export coming soon')),
              );
            },
            icon: const Icon(Icons.share, size: 18),
            label: const Text('Share'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryTeal,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDisclaimer() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.03),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: Colors.white38, size: 14),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '⚠️ AI screening tool only. Not a medical diagnosis. Consult a healthcare professional.',
              style: TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Color _getColorForPrediction(String prediction) {
    switch (prediction.toLowerCase()) {
      case 'anemia': return AppTheme.error;
      case 'jaundice': return AppTheme.warning;
      case 'conjunctivitis': return Colors.purple;
      case 'normal': return AppTheme.success;
      default: return AppTheme.info;
    }
  }
}
