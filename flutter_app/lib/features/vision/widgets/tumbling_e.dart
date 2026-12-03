import 'package:flutter/material.dart';

import '../models/vision_models.dart';

/// Pixel-exact tumbling E on a 5×5 grid (stroke = 1/5 of the height),
/// with optional crowding bars to reduce over-estimation in amblyopia.
class TumblingE extends StatelessWidget {
  final double sizeLogical; // height = width of the E in logical pixels
  final EOrientation orientation;
  final Color color;
  final bool crowding;
  const TumblingE({
    super.key,
    required this.sizeLogical,
    required this.orientation,
    this.color = Colors.black,
    this.crowding = true,
  });

  @override
  Widget build(BuildContext context) {
    final gap = sizeLogical * 0.5;
    final stroke = sizeLogical / 5;
    final box = crowding ? sizeLogical + 2 * (gap + stroke) : sizeLogical;
    return SizedBox(
      width: box,
      height: box,
      child: CustomPaint(
        painter: _EPainter(sizeLogical, orientation, color, crowding),
      ),
    );
  }
}

class _EPainter extends CustomPainter {
  final double s;
  final EOrientation o;
  final Color color;
  final bool crowding;
  _EPainter(this.s, this.o, this.color, this.crowding);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..isAntiAlias = true
      ..style = PaintingStyle.fill;
    final u = s / 5;
    final cx = size.width / 2;
    final cy = size.height / 2;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(o.radians);
    canvas.translate(-s / 2, -s / 2);
    // spine (left column) + three arms pointing right
    canvas.drawRect(Rect.fromLTWH(0, 0, u, s), p);
    canvas.drawRect(Rect.fromLTWH(0, 0, s, u), p);
    canvas.drawRect(Rect.fromLTWH(0, 2 * u, s, u), p);
    canvas.drawRect(Rect.fromLTWH(0, 4 * u, s, u), p);
    canvas.restore();

    if (crowding) {
      final gap = s * 0.5;
      final half = s / 2 + gap; // distance from centre to inner edge of a bar
      final len = s + 2 * gap;
      // top / bottom
      canvas.drawRect(Rect.fromLTWH(cx - len / 2, cy - half - u, len, u), p);
      canvas.drawRect(Rect.fromLTWH(cx - len / 2, cy + half, len, u), p);
      // left / right
      canvas.drawRect(Rect.fromLTWH(cx - half - u, cy - len / 2, u, len), p);
      canvas.drawRect(Rect.fromLTWH(cx + half, cy - len / 2, u, len), p);
    }
  }

  @override
  bool shouldRepaint(covariant _EPainter old) =>
      old.s != s || old.o != o || old.color != color || old.crowding != crowding;
}

/// Sloan-style HOTV letters on the same 5×5 grid (stroke = 1/5) for children.
class HotvLetter extends StatelessWidget {
  final double sizeLogical;
  final String letter; // H, O, T or V
  final Color color;
  final bool crowding;
  const HotvLetter({
    super.key,
    required this.sizeLogical,
    required this.letter,
    this.color = Colors.black,
    this.crowding = true,
  });

  @override
  Widget build(BuildContext context) {
    final gap = sizeLogical * 0.5;
    final stroke = sizeLogical / 5;
    final box = crowding ? sizeLogical + 2 * (gap + stroke) : sizeLogical;
    return SizedBox(
      width: box,
      height: box,
      child: CustomPaint(painter: _HotvPainter(sizeLogical, letter, color, crowding)),
    );
  }
}

class _HotvPainter extends CustomPainter {
  final double s;
  final String l;
  final Color color;
  final bool crowding;
  _HotvPainter(this.s, this.l, this.color, this.crowding);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..isAntiAlias = true;
    final u = s / 5;
    final ox = size.width / 2 - s / 2;
    final oy = size.height / 2 - s / 2;
    canvas.save();
    canvas.translate(ox, oy);
    switch (l) {
      case 'H':
        canvas.drawRect(Rect.fromLTWH(0, 0, u, s), p);
        canvas.drawRect(Rect.fromLTWH(4 * u, 0, u, s), p);
        canvas.drawRect(Rect.fromLTWH(0, 2 * u, s, u), p);
        break;
      case 'T':
        canvas.drawRect(Rect.fromLTWH(0, 0, s, u), p);
        canvas.drawRect(Rect.fromLTWH(2 * u, 0, u, s), p);
        break;
      case 'O':
        final ring = Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(Rect.fromCircle(center: Offset(s / 2, s / 2), radius: 2.5 * u))
          ..addOval(Rect.fromCircle(center: Offset(s / 2, s / 2), radius: 1.5 * u));
        canvas.drawPath(ring, p);
        break;
      case 'V':
        final v = Path()
          ..moveTo(0, 0)
          ..lineTo(1.15 * u, 0)
          ..lineTo(2.5 * u, 3.6 * u)
          ..lineTo(3.85 * u, 0)
          ..lineTo(5 * u, 0)
          ..lineTo(3.05 * u, 5 * u)
          ..lineTo(1.95 * u, 5 * u)
          ..close();
        canvas.drawPath(v, p);
        break;
    }
    canvas.restore();
    if (crowding) {
      final cx = size.width / 2, cy = size.height / 2;
      final gap = s * 0.5;
      final half = s / 2 + gap;
      final len = s + 2 * gap;
      canvas.drawRect(Rect.fromLTWH(cx - len / 2, cy - half - u, len, u), p);
      canvas.drawRect(Rect.fromLTWH(cx - len / 2, cy + half, len, u), p);
      canvas.drawRect(Rect.fromLTWH(cx - half - u, cy - len / 2, u, len), p);
      canvas.drawRect(Rect.fromLTWH(cx + half, cy - len / 2, u, len), p);
    }
  }

  @override
  bool shouldRepaint(covariant _HotvPainter old) => old.s != s || old.l != l || old.color != color || old.crowding != crowding;
}

/// Picks the right optotype widget.
class Optotype extends StatelessWidget {
  final OptotypeType type;
  final double sizeLogical;
  final EOrientation orientation;
  final Color color;
  final bool crowding;
  const Optotype({
    super.key,
    required this.type,
    required this.sizeLogical,
    required this.orientation,
    this.color = Colors.black,
    this.crowding = true,
  });

  @override
  Widget build(BuildContext context) {
    if (type == OptotypeType.hotv) {
      return HotvLetter(sizeLogical: sizeLogical, letter: orientation.hotv, color: color, crowding: crowding);
    }
    return TumblingE(sizeLogical: sizeLogical, orientation: orientation, color: color, crowding: crowding);
  }
}
