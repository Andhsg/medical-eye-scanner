import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Clock-dial (fan) chart: six triple lines through the centre at 30° steps,
/// numbered 1–12 like a clock. Used by the astigmatism screening and by the
/// axis step of the phone refraction.
class ClockDialPainter extends CustomPainter {
  final int? highlightHour; // 1..6
  final Color color;
  ClockDialPainter({this.highlightHour, this.color = Colors.black});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 * 0.80;
    final stroke = math.max(1.6, size.width / 150);
    for (var h = 1; h <= 6; h++) {
      final paint = Paint()
        ..color = (highlightHour == h) ? const Color(0xFF0066FF) : color
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      final ang = (90 - h * 30) * math.pi / 180;
      final dir = Offset(math.cos(ang), -math.sin(ang));
      final normal = Offset(-dir.dy, dir.dx);
      for (final k in const [-1.0, 0.0, 1.0]) {
        final off = normal * (k * stroke * 2.4);
        canvas.drawLine(c + dir * radius + off, c - dir * radius + off, paint);
      }
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var h = 1; h <= 12; h++) {
      final ang = (90 - h * 30) * math.pi / 180;
      final pos = c + Offset(math.cos(ang), -math.sin(ang)) * (size.width / 2 * 0.93);
      tp.text = TextSpan(
        text: '$h',
        style: TextStyle(color: color.withOpacity(0.85), fontSize: size.width / 16, fontWeight: FontWeight.w700),
      );
      tp.layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
    canvas.drawCircle(c, stroke * 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant ClockDialPainter old) => old.highlightHour != highlightHour || old.color != color;
}

/// Parallel-line grating (or concentric rings when [orientationDeg] is null)
/// used as the blur target for far-point / near-point measurements.
class GratingPainter extends CustomPainter {
  final double strokeLogical;
  final double? orientationDeg; // TABO-like: 0 = horizontal lines, 90 = vertical lines
  GratingPainter({required this.strokeLogical, this.orientationDeg});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final p = Paint()..color = Colors.black;
    final period = strokeLogical * 2;
    if (orientationDeg == null) {
      // concentric rings: radially symmetric → measures the spherical far point
      for (var rad = r; rad > period; rad -= period) {
        canvas.drawCircle(
          c,
          rad - strokeLogical / 2,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeLogical,
        );
      }
    } else {
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-orientationDeg! * math.pi / 180);
      for (var y = -r; y < r; y += period) {
        canvas.drawRect(Rect.fromLTWH(-r, y, 2 * r, strokeLogical), p);
      }
    }
    canvas.restore();
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF0066FF),
    );
  }

  @override
  bool shouldRepaint(covariant GratingPainter old) =>
      old.strokeLogical != strokeLogical || old.orientationDeg != orientationDeg;
}
