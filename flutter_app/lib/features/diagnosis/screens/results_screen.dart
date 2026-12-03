import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/theme/app_theme.dart';
import '../bloc/diagnosis_bloc.dart';
import '../../../data/explanations/medical_explanations.dart';
import '../widgets/gradcam_overlay.dart';
import '../widgets/explanation_card.dart';
import '../widgets/confidence_meter.dart';

class ResultsScreen extends StatelessWidget {
  const ResultsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        if (state is! DiagnosisComplete) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final result = state.result;
        final explanation = state.explanation;
        final safety = state.safety;

        return Scaffold(
          backgroundColor: AppTheme.backgroundDark,
          body: CustomScrollView(
            slivers: [
              // App Bar
              SliverAppBar(
                expandedHeight: 60,
                pinned: true,
                backgroundColor: AppTheme.backgroundDark,
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    context.read<DiagnosisBloc>().add(ResetDiagnosis());
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                ),
                actions: [
                  // Language Toggle
                  TextButton.icon(
                    onPressed: () {
                      context.read<DiagnosisBloc>().add(ToggleLanguage());
                    },
                    icon: const Icon(Icons.language, size: 20),
                    label: Text(state.isArabic ? 'EN' : 'عربي'),
                  ),
                ],
              ),

              // Content
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Eye Image with GradCAM
                      _buildImageSection(context, state),

                      const SizedBox(height: 24),

                      // Result Title
                      _buildResultHeader(context, explanation, safety),

                      const SizedBox(height: 20),

                      // Confidence Meter
                      ConfidenceMeter(confidence: result.confidence),

                      const SizedBox(height: 24),

                      // Explanation Card
                      ExplanationCard(
                        explanation: explanation,
                        isRTL: state.isArabic,
                      ),

                      const SizedBox(height: 16),

                      // Safety Warnings
                      if (safety.hasWarnings)
                        _buildWarnings(context, safety.warnings),

                      const SizedBox(height: 24),

                      // Action Buttons
                      _buildActionButtons(context, result, safety),

                      const SizedBox(height: 24),

                      // Disclaimer
                      _buildDisclaimer(context, explanation.disclaimer),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildImageSection(BuildContext context, DiagnosisComplete state) {
    return Column(
      children: [
        // Image with optional GradCAM overlay
        Container(
          height: 250,
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppTheme.cardDark,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Placeholder for actual eye image
              Container(
                margin: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      AppTheme.primaryTeal.withOpacity(0.3),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: const Icon(
                  Icons.remove_red_eye,
                  size: 100,
                  color: Colors.white24,
                ),
              ),

              // GradCAM overlay (if enabled)
              if (state.showHeatmap)
                const GradCAMOverlay(),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Heatmap Toggle
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Show attention areas',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Switch(
              value: state.showHeatmap,
              onChanged: (_) {
                context.read<DiagnosisBloc>().add(ToggleHeatmap());
              },
              activeColor: AppTheme.primaryTeal,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildResultHeader(
    BuildContext context,
    ExplanationResult explanation,
    SafetyResult safety,
  ) {
    final isNormal = explanation.diseaseName.toLowerCase().contains('normal') ||
        explanation.diseaseNameArabic.contains('طبيعي');

    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: (isNormal ? AppTheme.success : AppTheme.warning)
                .withOpacity(0.2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            isNormal ? Icons.check_circle : Icons.info_outline,
            color: isNormal ? AppTheme.success : AppTheme.warning,
            size: 32,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                explanation.primaryHeading,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                explanation.resultStatement,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWarnings(BuildContext context, List<String> warnings) {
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
              Icon(Icons.warning_amber_rounded, 
                color: AppTheme.warning, size: 20),
              const SizedBox(width: 8),
              Text(
                'Important Notes',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppTheme.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...warnings.map((w) => Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '• $w',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    dynamic result,
    dynamic safety,
  ) {
    return Column(
      children: [
        // Primary Action
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () {
              // Find nearby healthcare provider
            },
            icon: const Icon(Icons.local_hospital),
            label: const Text('Find Healthcare Provider'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Secondary Actions
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  // Save to history
                },
                icon: const Icon(Icons.save_alt, size: 20),
                label: const Text('Save'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  // Share result
                },
                icon: const Icon(Icons.share, size: 20),
                label: const Text('Share'),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // New Scan Button
        TextButton(
          onPressed: () {
            context.read<DiagnosisBloc>().add(ResetDiagnosis());
            Navigator.of(context).popUntil((route) => route.isFirst);
          },
          child: const Text('Take Another Scan'),
        ),
      ],
    );
  }

  Widget _buildDisclaimer(BuildContext context, String disclaimer) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            color: AppTheme.textMuted,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              disclaimer,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.textMuted,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
