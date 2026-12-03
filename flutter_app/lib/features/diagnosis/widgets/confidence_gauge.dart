import 'package:flutter/material.dart';
import 'dart:math' as math;

import '../../../shared/theme/app_theme.dart';

/// Prominent confidence gauge widget
/// Displays confidence percentage in a circular gauge next to GradCAM
class ConfidenceGauge extends StatelessWidget {
  final double confidence;
  final String diseaseName;
  final String diseaseNameArabic;
  final double size;

  const ConfidenceGauge({
    super.key,
    required this.confidence,
    required this.diseaseName,
    required this.diseaseNameArabic,
    this.size = 120,
  });

  @override
  Widget build(BuildContext context) {
    final percentage = confidence.toStringAsFixed(1);
    final color = _getColor();

    return Container(
      width: size,
      height: size + 50,
      child: Column(
        children: [
          // Circular Gauge
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Background circle
                CustomPaint(
                  size: Size(size, size),
                  painter: _GaugePainter(
                    progress: confidence / 100,
                    color: color,
                    backgroundColor: Colors.white.withOpacity(0.1),
                  ),
                ),
                // Percentage text
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$percentage%',
                      style: TextStyle(
                        color: color,
                        fontSize: size * 0.28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Confidence',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: size * 0.1,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Disease name
          Text(
            diseaseName,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          Text(
            diseaseNameArabic,
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 12,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Color _getColor() {
    if (diseaseName.toLowerCase() == 'normal') return AppTheme.success;
    if (confidence >= 85) return AppTheme.error;
    if (confidence >= 60) return AppTheme.warning;
    return AppTheme.info;
  }
}

class _GaugePainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color backgroundColor;

  _GaugePainter({
    required this.progress,
    required this.color,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    const strokeWidth = 10.0;
    const startAngle = -math.pi * 0.75;
    const sweepAngle = math.pi * 1.5;

    // Background arc
    final bgPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      bgPaint,
    );

    // Progress arc
    final progressPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle * progress,
      false,
      progressPaint,
    );

    // Glow effect
    final glowPaint = Paint()
      ..color = color.withOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 4
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle * progress,
      false,
      glowPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
