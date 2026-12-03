import 'package:flutter/material.dart';
import '../../../shared/theme/app_theme.dart';

class EyeGuideOverlay extends StatelessWidget {
  const EyeGuideOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _EyeGuidePainter(),
      child: Center(
        child: Container(
          width: 220,
          height: 140,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(70),
            border: Border.all(
              color: AppTheme.primaryTeal,
              width: 3,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryTeal.withOpacity(0.3),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EyeGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withOpacity(0.6)
      ..style = PaintingStyle.fill;

    // Outer path (full screen)
    final outerPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    // Inner cutout (eye shape)
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final innerPath = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(centerX, centerY),
          width: 220,
          height: 140,
        ),
        const Radius.circular(70),
      ));

    // Combine paths to create cutout effect
    final combinedPath = Path.combine(
      PathOperation.difference,
      outerPath,
      innerPath,
    );

    canvas.drawPath(combinedPath, paint);

    // Draw corner guides
    _drawCornerGuides(canvas, size, centerX, centerY);
  }

  void _drawCornerGuides(Canvas canvas, Size size, double cx, double cy) {
    final guidePaint = Paint()
      ..color = AppTheme.primaryTeal.withOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    const guideLength = 20.0;
    const halfWidth = 110.0;
    const halfHeight = 70.0;

    // Top-left corner
    canvas.drawLine(
      Offset(cx - halfWidth, cy - halfHeight),
      Offset(cx - halfWidth + guideLength, cy - halfHeight),
      guidePaint,
    );
    canvas.drawLine(
      Offset(cx - halfWidth, cy - halfHeight),
      Offset(cx - halfWidth, cy - halfHeight + guideLength),
      guidePaint,
    );

    // Top-right corner
    canvas.drawLine(
      Offset(cx + halfWidth, cy - halfHeight),
      Offset(cx + halfWidth - guideLength, cy - halfHeight),
      guidePaint,
    );
    canvas.drawLine(
      Offset(cx + halfWidth, cy - halfHeight),
      Offset(cx + halfWidth, cy - halfHeight + guideLength),
      guidePaint,
    );

    // Bottom-left corner
    canvas.drawLine(
      Offset(cx - halfWidth, cy + halfHeight),
      Offset(cx - halfWidth + guideLength, cy + halfHeight),
      guidePaint,
    );
    canvas.drawLine(
      Offset(cx - halfWidth, cy + halfHeight),
      Offset(cx - halfWidth, cy + halfHeight - guideLength),
      guidePaint,
    );

    // Bottom-right corner
    canvas.drawLine(
      Offset(cx + halfWidth, cy + halfHeight),
      Offset(cx + halfWidth - guideLength, cy + halfHeight),
      guidePaint,
    );
    canvas.drawLine(
      Offset(cx + halfWidth, cy + halfHeight),
      Offset(cx + halfWidth, cy + halfHeight - guideLength),
      guidePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
