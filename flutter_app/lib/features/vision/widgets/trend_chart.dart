import 'package:flutter/material.dart';

import 'vision_ui.dart';

class TrendPoint {
  final DateTime t;
  final double v;
  const TrendPoint(this.t, this.v);
}

class TrendSeries {
  final String name;
  final Color color;
  final List<TrendPoint> points;
  const TrendSeries(this.name, this.color, this.points);
}

/// Lightweight logMAR trend chart (lower = better, so the axis is inverted:
/// better vision is drawn higher).
class LogMarTrendChart extends StatelessWidget {
  final List<TrendSeries> series;
  final double height;
  const LogMarTrendChart({super.key, required this.series, this.height = 190});

  @override
  Widget build(BuildContext context) {
    final hasData = series.any((s) => s.points.length >= 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          children: series
              .map((s) => Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                    const SizedBox(width: 4),
                    Text(s.name, style: vText(12, color: VColors.muted)),
                  ]))
              .toList(),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          width: double.infinity,
          child: hasData
              ? CustomPaint(painter: _TrendPainter(series))
              : Center(child: Text('تحتاج اختبارين على الأقل لعرض التطور', style: vText(13, color: VColors.muted))),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<TrendSeries> series;
  _TrendPainter(this.series);

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0, right = 8.0, top = 8.0, bottom = 22.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    const vMin = -0.3, vMax = 1.0;

    final all = series.expand((s) => s.points).toList();
    if (all.isEmpty) return;
    final t0 = all.map((p) => p.t.millisecondsSinceEpoch).reduce((a, b) => a < b ? a : b).toDouble();
    final t1 = all.map((p) => p.t.millisecondsSinceEpoch).reduce((a, b) => a > b ? a : b).toDouble();
    final span = (t1 - t0) <= 0 ? 1.0 : (t1 - t0);

    double x(DateTime t) => left + (t.millisecondsSinceEpoch - t0) / span * w;
    double y(double v) => top + (v.clamp(vMin, vMax) - vMin) / (vMax - vMin) * h; // inverted: small logMAR at top

    final grid = Paint()
      ..color = VColors.border
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final g in const [0.0, 0.3, 0.6, 1.0]) {
      final yy = y(g);
      canvas.drawLine(Offset(left, yy), Offset(size.width - right, yy), grid);
      tp.text = TextSpan(text: g.toStringAsFixed(1), style: TextStyle(color: VColors.muted, fontSize: 10));
      tp.layout();
      tp.paint(canvas, Offset(4, yy - tp.height / 2));
    }
    // 6/12 threshold
    final thr = Paint()
      ..color = VColors.orange.withOpacity(0.6)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(left, y(0.3)), Offset(size.width - right, y(0.3)), thr);

    for (final s in series) {
      if (s.points.isEmpty) continue;
      final pts = List<TrendPoint>.from(s.points)..sort((a, b) => a.t.compareTo(b.t));
      final path = Path()..moveTo(x(pts.first.t), y(pts.first.v));
      for (final p in pts.skip(1)) {
        path.lineTo(x(p.t), y(p.v));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke,
      );
      final dot = Paint()..color = s.color;
      for (final p in pts) {
        canvas.drawCircle(Offset(x(p.t), y(p.v)), 3.5, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) => old.series != series;
}
