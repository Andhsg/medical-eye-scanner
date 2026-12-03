import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Animated pseudo-3D instruction scenes (perspective room, shaded figures,
/// 3D phone slab, tape measure) showing exactly how to hold / place the phone.
/// Pure Canvas drawing — no image assets, no network.
enum SceneKind {
  distanceHelper, // patient + helper holding the phone at 2 m
  distanceSelf, // phone on a stand, patient answers with head movements
  nearHold, // holding the phone at reading distance
  coverEye, // cover the other eye with the palm
  pinhole, // looking through a pinhole card
  cardCalibration, // bank card on the screen
  farPoint, // move the phone away until blur starts
  nearPoint, // bring the phone closer until blur starts
  amsler, // Amsler grid at 33 cm
  headGestures, // turn / tilt the head to answer
  lighting, // good light, no glare
}

class InstructionScene extends StatefulWidget {
  final SceneKind kind;
  final String? distanceLabel; // e.g. "2 م"
  final bool coverLeft; // which eye is covered (patient's left)
  final double height;
  const InstructionScene({
    super.key,
    required this.kind,
    this.distanceLabel,
    this.coverLeft = true,
    this.height = 210,
  });

  @override
  State<InstructionScene> createState() => _InstructionSceneState();
}

class _InstructionSceneState extends State<InstructionScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => CustomPaint(
              painter: _ScenePainter(widget.kind, _c.value, widget.distanceLabel, widget.coverLeft),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _ScreenFn = void Function(Rect screen);

class _ScenePainter extends CustomPainter {
  final SceneKind kind;
  final double t; // 0..1 loop
  final String? label;
  final bool coverLeft;
  _ScenePainter(this.kind, this.t, this.label, this.coverLeft);

  static const _skin = Color(0xFFE8BC98);
  static const _skinD = Color(0xFFC48B63);
  static const _hair = Color(0xFF3B2A20);
  static const _shirt = Color(0xFF1976D2);
  static const _shirt2 = Color(0xFF2E7D32);
  static const _pants = Color(0xFF37474F);
  static const _acc = Color(0xFF00B8D9);
  static const _orange = Color(0xFFEF6C00);
  static const _tape = Color(0xFFFFC107);
  static const _green = Color(0xFF2E7D32);
  static const _red = Color(0xFFC62828);

  late Canvas c;
  late double W;
  late double H;
  late double U; // design unit (1 at 360×210)

  double get _wave => (math.sin(t * 2 * math.pi) + 1) / 2;

  // ───────────────────────────── paints ─────────────────────────────
  Paint _f(Color col, {double a = 1, double blur = 0}) {
    final p = Paint()..color = a >= 1 ? col : col.withOpacity(a);
    if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur * 0.57);
    return p;
  }

  Paint _s(Color col, double w, {double a = 1, StrokeCap cap = StrokeCap.butt, double blur = 0}) {
    final p = Paint()
      ..color = a >= 1 ? col : col.withOpacity(a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round;
    if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur * 0.57);
    return p;
  }

  Paint _lin(Rect r, List<Color> cols, {bool vertical = true}) => Paint()
    ..shader = LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      colors: cols,
    ).createShader(r);

  Paint _rad(Offset center, double radius, List<Color> cols) =>
      Paint()..shader = RadialGradient(colors: cols).createShader(Rect.fromCircle(center: center, radius: radius));

  static Color _mix(Color a, Color b, double k) => Color.lerp(a, b, k)!;

  void _rrect(Rect r, double radius, Paint p) {
    final rad = math.max(0.0, math.min(radius, math.min(r.width.abs() / 2, r.height.abs() / 2)));
    c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(rad)), p);
  }

  void _poly(List<Offset> pts, Paint p) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final q in pts.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    path.close();
    c.drawPath(path, p);
  }

  void _quad(Offset a, Offset cp, Offset b, Paint p) {
    c.drawPath(Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(cp.dx, cp.dy, b.dx, b.dy), p);
  }

  TextPainter _text(String s, double size, Color col, double maxW, {FontWeight weight = FontWeight.w800}) {
    return TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: col, fontSize: size, fontWeight: weight, height: 1.3)),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      textWidthBasis: TextWidthBasis.longestLine,
    )..layout(maxWidth: maxW);
  }

  // ───────────────────────────── environment ─────────────────────────────
  void _room(double hz) {
    final wall = Rect.fromLTWH(0, 0, W, hz);
    c.drawRect(wall, _lin(wall, const [Color(0xFFF3F7FC), Color(0xFFDCE7F3)]));
    final fl = Rect.fromLTWH(0, hz, W, H - hz);
    c.drawRect(fl, _lin(fl, const [Color(0xFFD9C3A3), Color(0xFFB89B76)]));
    final vp = Offset(W / 2, hz - H * 1.2);
    final plank = _s(Colors.white, 1, a: 0.16);
    for (var i = -8; i <= 8; i++) {
      final bot = Offset(W / 2 + i * W / 7, H);
      final d = bot - vp;
      final k = (hz - vp.dy) / d.dy;
      c.drawLine(vp + d * k, bot, plank);
    }
    final seam = _s(Colors.black, 1, a: 0.05);
    for (var j = 1; j <= 5; j++) {
      final y = hz + (H - hz) * math.pow(j / 5, 1.7).toDouble();
      c.drawLine(Offset(0, y), Offset(W, y), seam);
    }
    c.drawRect(Rect.fromLTWH(0, hz - 4 * U, W, 4 * U), _f(Colors.white, a: 0.9));
    final ao = Rect.fromLTWH(0, hz, W, 6 * U);
    c.drawRect(ao, _lin(ao, const [Color(0x33000000), Color(0x00000000)]));
  }

  void _shadow(Offset o, double w, {double a = 0.25}) {
    c.drawOval(Rect.fromCenter(center: o, width: w, height: w * 0.2), _f(Colors.black, a: a, blur: 5 * U));
  }

  void _caption(String s) {
    final tp = _text(s, 12.5 * U, Colors.white, W - 28 * U, weight: FontWeight.w700);
    final band = Rect.fromLTWH(0, H - tp.height - 10 * U, W, tp.height + 10 * U);
    c.drawRect(band, _f(const Color(0xFF0D1B3E), a: 0.78));
    tp.paint(c, Offset(W / 2 - tp.width / 2, band.top + 5 * U));
  }

  Rect _pill(Offset ctr, String s, {Color col = _acc, double size = 13}) {
    final tp = _text(s, size * U, Colors.white, W * 0.86);
    final pw = tp.width + 20 * U;
    final cx = math.max(pw / 2 + 6 * U, math.min(W - pw / 2 - 6 * U, ctr.dx));
    final r = Rect.fromCenter(center: Offset(cx, ctr.dy), width: pw, height: tp.height + 8 * U);
    _rrect(r.shift(Offset(0, 2 * U)), r.height / 2, _f(Colors.black, a: 0.22, blur: 2 * U));
    _rrect(r, r.height / 2, _f(col));
    tp.paint(c, Offset(r.center.dx - tp.width / 2, r.top + 4 * U));
    return r;
  }

  /// 3D tape measure between [a] and [b] (same height) with a label above.
  void _tapeMeasure(Offset a, Offset b, String s) {
    final hgt = 7 * U;
    final r = Rect.fromLTWH(math.min(a.dx, b.dx), a.dy - hgt / 2, (b.dx - a.dx).abs(), hgt);
    _rrect(r.shift(Offset(0, 2 * U)), 2 * U, _f(Colors.black, a: 0.18, blur: 2 * U));
    _rrect(r, 2 * U, _lin(r, const [Color(0xFFFFE082), _tape, Color(0xFFFFA000)]));
    final n = math.max(4, (r.width / (6 * U)).round());
    final tick = _s(const Color(0xFF5D4037), 1);
    for (var i = 0; i <= n; i++) {
      final x = r.left + r.width * i / n;
      final big = i % 5 == 0;
      c.drawLine(Offset(x, r.top), Offset(x, r.top + (big ? hgt * 0.75 : hgt * 0.4)), tick);
    }
    final hx = r.left + ((t * 1.5) % 1) * r.width;
    c.drawRect(Rect.fromLTWH(hx - 6 * U, r.top, 12 * U, r.height), _f(Colors.white, a: 0.35));
    for (final x in [r.left, r.right]) {
      _rrect(Rect.fromLTWH(x - 2 * U, r.top - 4 * U, 4 * U, r.height + 8 * U), 1.5 * U, _f(const Color(0xFF37474F)));
    }
    _pill(Offset((a.dx + b.dx) / 2, r.top - 14 * U), s);
  }

  // ───────────────────────────── figures ─────────────────────────────
  void _limb(Offset a, Offset b, Offset end, Color col, double w) {
    final p = _s(_mix(col, Colors.black, 0.12), w, cap: StrokeCap.round);
    c.drawLine(a, b, p);
    c.drawLine(b, end, _s(_mix(col, Colors.black, 0.12), w * 0.92, cap: StrokeCap.round));
    c.drawLine(a.translate(0, -w * 0.18), b.translate(0, -w * 0.18), _s(_mix(col, Colors.white, 0.18), w * 0.3, cap: StrokeCap.round));
  }

  /// Two-link arm (inverse kinematics), elbow below the shoulder→hand line.
  void _armTo(Offset sh, Offset hand, double l1, double l2, Color col, double w, {bool right = true}) {
    final v = hand - sh;
    final dd = math.max(1.0, math.min(v.distance, l1 + l2 - 0.5));
    final a = math.atan2(v.dy, v.dx);
    final cosA = (l1 * l1 + dd * dd - l2 * l2) / (2 * l1 * dd);
    final off = math.acos(cosA.clamp(-1.0, 1.0).toDouble());
    final ang = a + (right ? off : -off);
    final el = Offset(sh.dx + l1 * math.cos(ang), sh.dy + l1 * math.sin(ang));
    _limb(sh, el, hand, col, w);
  }

  /// Right-facing profile head (mirrored when [right] is false).
  void _profileHead(Offset o, double r, {bool right = true}) {
    c.save();
    if (!right) {
      c.translate(o.dx, 0);
      c.scale(-1, 1);
      c.translate(-o.dx, 0);
    }
    c.drawCircle(o, r, _rad(o.translate(r * 0.35, -r * 0.4), r * 1.5, const [_skin, _skinD]));
    _poly([o.translate(r * 0.86, -r * 0.18), o.translate(r * 1.16, r * 0.12), o.translate(r * 0.86, r * 0.22)], _f(_skin));
    _poly([o.translate(r * 0.3, r * 0.75), o.translate(r * 0.8, r * 0.62), o.translate(r * 0.55, r * 1.0), o.translate(r * 0.1, r * 0.98)],
        _f(_skinD));
    c.drawArc(Rect.fromCenter(center: o.translate(-r * 0.12, -r * 0.18), width: r * 2.04, height: r * 1.84), math.pi * 0.88,
        math.pi * 1.18, false, _f(_hair));
    c.drawOval(Rect.fromCenter(center: o.translate(-r * 0.12, r * 0.08), width: r * 0.28, height: r * 0.4), _f(_skinD));
    final e = o.translate(r * 0.52, -r * 0.12);
    c.drawOval(Rect.fromCenter(center: e, width: r * 0.26, height: r * 0.18), _f(Colors.white));
    c.drawCircle(e.translate(r * 0.05, 0), r * 0.075, _f(const Color(0xFF3E2723)));
    c.drawLine(e.translate(-r * 0.14, -r * 0.2), e.translate(r * 0.16, -r * 0.24), _s(_hair, math.max(1.5, r * 0.09), cap: StrokeCap.round));
    c.drawLine(o.translate(r * 0.62, r * 0.5), o.translate(r * 0.84, r * 0.48),
        _s(const Color(0xFF8D4F3A), math.max(1.0, r * 0.06), cap: StrokeCap.round));
    c.restore();
  }

  /// Full-body side-view person; [base] = point between the feet.
  ({Offset head, Offset eye, Offset shoulder}) _person(Offset base, double h,
      {bool right = true, Color shirt = _shirt, double headTurn = 0, Offset? hand}) {
    final d = right ? 1.0 : -1.0;
    _shadow(base, h * 0.36);
    final legH = h * 0.46, torsoH = h * 0.32, hr = h * 0.085, legW = h * 0.06;
    for (final k in const [-1.0, 1.0]) {
      final lr = Rect.fromLTWH(base.dx + k * h * 0.03 - legW / 2, base.dy - legH, legW, legH);
      _rrect(lr, legW * 0.4, _lin(lr, [_mix(_pants, Colors.white, 0.12), _mix(_pants, Colors.black, 0.25)], vertical: false));
      final shoe = Rect.fromLTWH(base.dx + k * h * 0.03 - h * 0.045 + d * h * 0.02, base.dy - h * 0.03, h * 0.1, h * 0.034);
      _rrect(shoe, h * 0.015, _f(const Color(0xFF1B1B1B)));
    }
    final tor = Rect.fromLTWH(base.dx - h * 0.085, base.dy - legH - torsoH, h * 0.17, torsoH + h * 0.03);
    _rrect(tor, h * 0.06, _lin(tor, [_mix(shirt, Colors.white, 0.15), shirt, _mix(shirt, Colors.black, 0.35)], vertical: false));
    final neck = Offset(base.dx + d * h * 0.012, base.dy - legH - torsoH);
    c.drawRect(Rect.fromCenter(center: neck.translate(0, -h * 0.015), width: h * 0.045, height: h * 0.04), _f(_skinD));
    final head = neck.translate(d * h * 0.02 + headTurn * d * h * 0.012, -h * 0.015 - hr);
    _profileHead(head, hr, right: right);
    final shoulder = Offset(base.dx + d * h * 0.01, base.dy - legH - torsoH * 0.86);
    if (hand != null) {
      _armTo(shoulder, hand, h * 0.17, h * 0.16, shirt, h * 0.05, right: right);
    } else {
      final el = shoulder.translate(d * h * 0.02, torsoH * 0.45);
      final hd = el.translate(d * h * 0.03, torsoH * 0.4);
      _limb(shoulder, el, hd, shirt, h * 0.05);
      c.drawCircle(hd, h * 0.028, _f(_skin));
    }
    return (head: head, eye: head.translate(d * hr * 0.5, -hr * 0.12), shoulder: shoulder);
  }

  /// Close-up profile bust on the left (for near-distance scenes).
  ({Offset eye, Offset shoulder}) _bust(double cx, double cy, double r) {
    final sh = Rect.fromLTWH(cx - r * 1.9, cy + r * 1.05, r * 2.7, H);
    _rrect(sh, r * 0.9, _lin(sh, [_mix(_shirt, Colors.white, 0.15), _shirt, _mix(_shirt, Colors.black, 0.3)], vertical: false));
    c.drawRect(Rect.fromCenter(center: Offset(cx + r * 0.05, cy + r * 0.95), width: r * 0.55, height: r * 0.6), _f(_skinD));
    _profileHead(Offset(cx, cy), r);
    return (eye: Offset(cx + r * 0.52, cy - r * 0.12), shoulder: Offset(cx - r * 0.1, cy + r * 1.45));
  }

  void _hand(Offset o, double r) {
    c.drawOval(Rect.fromCenter(center: o, width: r * 1.5, height: r * 1.9), _rad(o.translate(-r * 0.3, -r * 0.4), r * 1.6, const [_skin, _skinD]));
    _rrect(Rect.fromCenter(center: o.translate(-r * 0.55, -r * 0.55), width: r * 0.55, height: r * 0.95), r * 0.3, _f(_skin));
  }

  /// Front-facing head and shoulders. Returns the viewer-left / viewer-right eye centres.
  ({Offset left, Offset right}) _face(Offset ctr, double r, {double yaw = 0, double pitch = 0, bool closed = false}) {
    final hx = ctr.dx + yaw * r * 0.3, hy = ctr.dy - pitch * r * 0.18;
    final sh = Rect.fromLTWH(ctr.dx - r * 1.9, ctr.dy + r * 1.15, r * 3.8, r * 2);
    _rrect(sh, r * 0.9, _lin(sh, [_mix(_shirt, Colors.white, 0.15), _shirt, _mix(_shirt, Colors.black, 0.3)], vertical: false));
    _poly([Offset(ctr.dx - r * 0.35, ctr.dy + r * 1.15), Offset(ctr.dx, ctr.dy + r * 1.55), Offset(ctr.dx + r * 0.35, ctr.dy + r * 1.15)],
        _f(_mix(_shirt, Colors.black, 0.35)));
    final neck = Rect.fromCenter(center: Offset(ctr.dx, ctr.dy + r * 0.95), width: r * 0.62, height: r * 0.6);
    c.drawRect(neck, _lin(neck, [_skinD, _mix(_skinD, Colors.black, 0.15)]));
    final fw = r * 1.62 * (1 - yaw.abs() * 0.1), fh = r * 2.05;
    for (final sg in const [-1.0, 1.0]) {
      if (sg * yaw > 0.6) continue;
      c.drawOval(Rect.fromCenter(center: Offset(hx + sg * fw * 0.5 * (1 - sg * yaw * 0.25), hy + r * 0.05), width: r * 0.3, height: r * 0.5),
          _f(_skinD));
    }
    c.drawOval(Rect.fromCenter(center: Offset(hx, hy - r * 0.22), width: fw * 1.08, height: fh * 0.92), _f(_hair));
    c.drawOval(Rect.fromCenter(center: Offset(hx, hy), width: fw, height: fh),
        _rad(Offset(hx - r * 0.25 + yaw * r * 0.3, hy - r * 0.45), r * 1.6, const [_skin, _skinD]));
    final fringe = Path()
      ..addArc(Rect.fromCenter(center: Offset(hx, hy - r * 0.62), width: fw * 1.04, height: r * 1.04), math.pi, math.pi)
      ..quadraticBezierTo(hx + fw * 0.1, hy - r * 0.45, hx - fw * 0.52, hy - r * 0.62)
      ..close();
    c.drawPath(fringe, _f(_hair));
    final ex = r * 0.36, ey = hy - r * 0.06 - pitch * r * 0.08, shift = yaw * r * 0.28;
    for (final sg in const [-1.0, 1.0]) {
      final e = Offset(hx + sg * ex + shift, ey);
      c.drawLine(e.translate(-r * 0.17, -r * 0.25 - pitch * r * 0.03), e.translate(r * 0.17, -r * 0.27 - pitch * r * 0.03),
          _s(_hair, math.max(1.5, r * 0.08), cap: StrokeCap.round));
      if (closed) {
        _quad(e.translate(-r * 0.15, 0), e.translate(0, r * 0.08), e.translate(r * 0.15, 0),
            _s(const Color(0xFF3E2723), math.max(1.5, r * 0.05), cap: StrokeCap.round));
      } else {
        c.drawOval(Rect.fromCenter(center: e, width: r * 0.36, height: r * 0.22), _f(Colors.white));
        final iris = e.translate(yaw * r * 0.06, -pitch * r * 0.03);
        c.drawCircle(iris, r * 0.085, _f(const Color(0xFF5D4037)));
        c.drawCircle(iris, r * 0.04, _f(Colors.black));
        c.drawCircle(e.translate(yaw * r * 0.06 + r * 0.03, -r * 0.03), r * 0.018, _f(Colors.white));
      }
    }
    _poly([
      Offset(hx + shift * 1.25, ey + r * 0.05),
      Offset(hx + shift * 1.35 + r * 0.1, ey + r * 0.42),
      Offset(hx + shift * 1.25 - r * 0.1, ey + r * 0.44),
    ], _f(_skinD, a: 0.7));
    _quad(Offset(hx + shift - r * 0.22, hy + r * 0.58), Offset(hx + shift, hy + r * 0.7), Offset(hx + shift + r * 0.22, hy + r * 0.58),
        _s(const Color(0xFF8D4F3A), math.max(1.5, r * 0.06), cap: StrokeCap.round));
    return (left: Offset(hx - ex + shift, ey), right: Offset(hx + ex + shift, ey));
  }

  void _palm(Offset e, double r) {
    final pr = Rect.fromCenter(center: e.translate(0, r * 0.08), width: r * 0.78, height: r * 0.88);
    _rrect(pr.shift(Offset(2 * U, 3 * U)), r * 0.32, _f(Colors.black, a: 0.2, blur: 3 * U));
    _rrect(pr, r * 0.32, _rad(pr.center.translate(-r * 0.2, -r * 0.2), r, const [_skin, _skinD]));
    for (var i = 0; i < 4; i++) {
      final f = Rect.fromLTWH(pr.left + r * 0.04 + i * r * 0.185, pr.top - r * 0.3 + (1.5 - i).abs() * r * 0.06, r * 0.16, r * 0.48);
      _rrect(f, r * 0.08, _f(_skin));
    }
    _rrect(Rect.fromLTWH(pr.right - r * 0.08, pr.top + r * 0.35, r * 0.36, r * 0.16), r * 0.08, _f(_skinD));
  }

  /// 3D phone slab. [turn] 0 = facing the viewer … 1 = strongly turned toward the left.
  void _phone(Offset ctr, double h, {double turn = 0.55, _ScreenFn? screen}) {
    final w = h * 0.5;
    final sx = 1 - 0.55 * turn;
    final sk = 0.18 * turn;
    final depth = h * 0.07 * (0.4 + turn);
    final m = Float64List.fromList([sx, sk, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    c.save();
    c.translate(ctr.dx, ctr.dy);
    c.save();
    c.transform(m);
    _rrect(Rect.fromCenter(center: Offset(depth * 0.8, h * 0.06), width: w, height: h), h * 0.1, _f(Colors.black, a: 0.25, blur: 6 * U));
    c.restore();
    c.save();
    c.transform(m);
    const steps = 6;
    for (var i = steps; i >= 1; i--) {
      _rrect(Rect.fromCenter(center: Offset(depth * i / steps, 0), width: w, height: h), h * 0.1,
          _f(_mix(const Color(0xFF263238), const Color(0xFF90A4AE), i / steps * 0.35)));
    }
    final body = Rect.fromCenter(center: Offset.zero, width: w, height: h);
    _rrect(body, h * 0.1, _lin(body, const [Color(0xFF2B3238), Color(0xFF0E1215)], vertical: false));
    final scr = Rect.fromLTWH(body.left + h * 0.035, body.top + h * 0.05, w - h * 0.07, h - h * 0.1);
    final scrR = RRect.fromRectAndRadius(scr, Radius.circular(h * 0.065));
    c.drawRRect(scrR, _f(Colors.white));
    if (screen != null) {
      c.save();
      c.clipRRect(scrR);
      screen(scr);
      c.restore();
    }
    c.drawCircle(Offset(0, body.top + h * 0.026), h * 0.012, _f(const Color(0xFF455A64)));
    _poly([Offset(scr.left, scr.top), Offset(scr.left + scr.width * 0.45, scr.top), Offset(scr.left, scr.top + scr.height * 0.3)],
        _f(Colors.white, a: 0.28));
    c.restore();
    c.restore();
  }

  // ───────────────────────────── screen contents ─────────────────────────────
  /// Tumbling E; [orient] 0 right, 1 down, 2 left, 3 up.
  void _eScr(Rect r, {double blur = 0, int orient = 0}) {
    final s = r.width * 0.5, u = s / 5;
    c.save();
    c.translate(r.center.dx, r.center.dy);
    c.rotate(orient * math.pi / 2);
    final o = Offset(-s / 2, -s / 2);
    final p = _f(Colors.black, blur: blur);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy, u, s), p);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy, s, u), p);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy + 2 * u, s, u), p);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy + 4 * u, s, u), p);
    c.restore();
  }

  void _linesScr(Rect r, double blur) {
    final p = _f(Colors.black, blur: blur);
    final st = r.width / 9;
    for (var i = 1; i < 9; i += 2) {
      c.drawRect(Rect.fromLTWH(r.left + i * st, r.top + r.height * 0.22, st * 0.85, r.height * 0.56), p);
    }
  }

  void _gridScr(Rect r) {
    const n = 8;
    final side = r.width * 0.86;
    final o = Offset(r.center.dx - side / 2, r.center.dy - side / 2);
    final p = _s(Colors.black, 0.8, a: 0.55);
    for (var i = 0; i <= n; i++) {
      c.drawLine(o.translate(i * side / n, 0), o.translate(i * side / n, side), p);
      c.drawLine(o.translate(0, i * side / n), o.translate(side, i * side / n), p);
    }
    c.drawCircle(r.center, r.width * 0.04, _f(const Color(0xFFD32F2F)));
  }

  void _textScr(Rect r) {
    final p = _f(Colors.black, a: 0.85);
    for (var i = 0; i < 6; i++) {
      final y = r.top + r.height * 0.15 + i * r.height * 0.12;
      c.drawRect(Rect.fromLTWH(r.left + r.width * 0.12, y, r.width * (i % 3 == 2 ? 0.5 : 0.76), r.height * 0.05), p);
    }
  }

  // ───────────────────────────── scenes ─────────────────────────────
  void _distanceHelper() {
    _room(H * 0.46);
    final g = H * 0.72, h = H * 0.58;
    final p = _person(Offset(W * 0.17, g), h);
    final hp = Offset(W * 0.83, g);
    final helperHand = Offset(hp.dx - h * 0.2, g - h * 0.66);
    _person(hp, h * 0.97, right: false, shirt: _shirt2, hand: helperHand);
    _phone(helperHand.translate(-h * 0.02, -h * 0.03), h * 0.2, turn: 0.35, screen: (r) => _eScr(r, orient: (t * 4).floor() % 4));
    c.drawLine(p.eye, helperHand.translate(-h * 0.03, -h * 0.03), _s(_acc, 1.2 * U, a: 0.35 + 0.3 * _wave));
    _tapeMeasure(Offset(W * 0.24, g + 4 * U), Offset(W * 0.76, g + 4 * U), label ?? '2 م');
    _caption('المساعد يمسك الهاتف بمستوى عينيك ويُدخل إجابتك');
  }

  void _distanceSelf() {
    _room(H * 0.46);
    final g = H * 0.72, h = H * 0.58;
    final turn = math.sin(t * 2 * math.pi);
    final p = _person(Offset(W * 0.17, g), h, headTurn: turn * 0.8);
    final top = Offset(W * 0.83, g - h * 0.62);
    final st = _s(const Color(0xFF455A64), 2.4 * U, cap: StrokeCap.round);
    c.drawLine(top, Offset(top.dx, g - h * 0.22), st);
    for (final k in const [-1.0, 0.0, 1.0]) {
      c.drawLine(Offset(top.dx, g - h * 0.22), Offset(top.dx + k * h * 0.12, g), st);
    }
    _shadow(Offset(top.dx, g), h * 0.3, a: 0.18);
    final o = turn >= 0 ? 0 : 2;
    _phone(top.translate(0, -h * 0.05), h * 0.22, turn: 0.35, screen: (r) => _eScr(r, orient: o));
    c.drawLine(p.eye, top.translate(-h * 0.03, -h * 0.07), _s(_acc, 1.2 * U, a: 0.35));
    _tapeMeasure(Offset(W * 0.24, g + 4 * U), Offset(W * 0.76, g + 4 * U), label ?? '2 م');
    _caption('الهاتف على حامل — أجب بإدارة رأسك باتجاه الحرف');
  }

  void _near(double armK, String dist, _ScreenFn screen, String cap, {String? blurPill}) {
    _room(H * 0.62);
    final r = H * 0.2;
    final b = _bust(W * 0.17, H * 0.42, r);
    final reachMax = W * 0.62;
    final handPos = Offset(b.eye.dx + r * 0.9 + armK * reachMax, b.eye.dy + r * 0.9);
    final ph = Offset(handPos.dx + r * 0.08, b.eye.dy + r * 0.2);
    _armTo(b.shoulder, handPos, r * 1.9, r * 1.9, _shirt, r * 0.42);
    _phone(ph, r * 1.55, turn: 0.62, screen: screen);
    _hand(handPos.translate(r * 0.05, r * 0.05), r * 0.32);
    final t0 = b.eye.translate(r * 0.25, -r * 0.95);
    final t1 = Offset(ph.dx - r * 0.25, t0.dy);
    _tapeMeasure(t0, t1, dist);
    if (blurPill != null) _pill(Offset(ph.dx + r * 0.7, ph.dy + r * 1.0), blurPill, col: _orange, size: 12);
    _caption(cap);
  }

  void _coverEye() {
    _room(H * 0.66);
    final r = H * 0.19;
    final f = _face(Offset(W / 2, H * 0.56), r);
    // the patient's left eye appears on the viewer's right
    _palm(coverLeft ? f.right : f.left, r);
    _pill(Offset(W / 2, H * 0.1), 'غطِّ العين ${coverLeft ? 'اليسرى' : 'اليمنى'} بكفّك دون ضغط');
  }

  void _pinhole() {
    _room(H * 0.66);
    final r = H * 0.19;
    final f = _face(Offset(W / 2, H * 0.56), r);
    final cov = coverLeft ? f.right : f.left;
    final open = coverLeft ? f.left : f.right;
    _palm(cov, r);
    final card = Rect.fromCenter(center: open, width: r * 1.0, height: r * 0.75);
    _rrect(card.shift(Offset(2 * U, 3 * U)), 5 * U, _f(Colors.black, a: 0.22, blur: 3 * U));
    _rrect(card, 5 * U, _lin(card, const [Color(0xFFFFF3E0), Color(0xFFFFCC80)]));
    c.drawCircle(open, r * 0.07, _f(const Color(0xFF212121)));
    final side = open.dx < W / 2 ? -1.0 : 1.0;
    final ray = _s(const Color(0xFFFFC107), 1.6 * U, a: 0.35 + 0.5 * _wave);
    for (final dy in const [-1.0, 0.0, 1.0]) {
      c.drawLine(Offset(open.dx + side * r * 1.9, open.dy + dy * r * 0.35), open, ray);
    }
    _pill(Offset(W / 2, H * 0.1), 'انظر عبر ثقب صغير (1–2 ملم) في بطاقة');
  }

  void _card() {
    _room(H * 0.7);
    final h = H * 0.74;
    final pc = Offset(W * 0.42, H * 0.5);
    final k = math.min(1.0, _wave * 1.25);
    final matched = k > 0.96;
    _phone(pc, h, turn: 0.18, screen: (r) {
      final tg = Rect.fromCenter(center: r.center, width: r.width * 0.78, height: r.width * 0.78 * 0.63);
      _rrect(tg, 4 * U, _s(matched ? _green : _acc, 2 * U));
    });
    final cw = h * 0.5 * 0.78 * (1 - 0.55 * 0.18);
    final cr = Rect.fromCenter(center: Offset(pc.dx + (1 - k) * W * 0.34, pc.dy + (1 - k) * H * 0.08), width: cw, height: cw * 0.63);
    c.save();
    c.translate(cr.center.dx, cr.center.dy);
    c.rotate((1 - k) * -0.35);
    final q = Rect.fromCenter(center: Offset.zero, width: cr.width, height: cr.height);
    _rrect(q.shift(Offset(3 * U, 4 * U)), 5 * U, _f(Colors.black, a: 0.25, blur: 4 * U));
    _rrect(q, 5 * U, _lin(q, const [Color(0xFF26A69A), Color(0xFF00695C)], vertical: false));
    _rrect(Rect.fromLTWH(q.left + q.width * 0.1, q.top + q.height * 0.3, q.width * 0.18, q.height * 0.22), 2 * U, _f(const Color(0xFFFFD54F)));
    c.drawRect(Rect.fromLTWH(q.left + q.width * 0.1, q.bottom - q.height * 0.25, q.width * 0.6, q.height * 0.06), _f(Colors.white, a: 0.7));
    c.restore();
    if (matched) _pill(pc, '✓ مطابق', col: _green);
    _caption('ضع بطاقة بنكية على الشاشة وطابق الإطار مع حوافها');
  }

  void _gestures() {
    _room(H * 0.66);
    final r = H * 0.19;
    final phase = (t * 5).floor() % 5;
    final loc = (t * 5) % 1;
    final amt = math.sin(loc * math.pi);
    var yaw = 0.0, pitch = 0.0;
    var closed = false;
    var o = 0;
    String s;
    switch (phase) {
      case 0:
        yaw = amt;
        s = 'الحرف لليمين ← أدر رأسك يميناً';
        o = 0;
        break;
      case 1:
        yaw = -amt;
        s = 'الحرف لليسار ← أدر رأسك يساراً';
        o = 2;
        break;
      case 2:
        pitch = amt;
        s = 'الحرف للأعلى ← ارفع رأسك';
        o = 3;
        break;
      case 3:
        pitch = -amt;
        s = 'الحرف للأسفل ← اخفض رأسك';
        o = 1;
        break;
      default:
        closed = loc > 0.15 && loc < 0.85;
        s = 'لا أراه ← أغمض عينيك ثانية';
        o = -1;
    }
    // the face looks at the viewer: the patient's right is the viewer's left
    _face(Offset(W * 0.42, H * 0.52), r, yaw: -yaw, pitch: pitch, closed: closed);
    _phone(Offset(W * 0.84, H * 0.5), H * 0.42, turn: 0.1, screen: (sr) {
      if (o >= 0) {
        _eScr(sr, orient: o);
      } else {
        final x = _s(const Color(0xFFD32F2F), 3 * U, cap: StrokeCap.round);
        c.drawLine(sr.center.translate(-sr.width * 0.2, -sr.width * 0.2), sr.center.translate(sr.width * 0.2, sr.width * 0.2), x);
        c.drawLine(sr.center.translate(sr.width * 0.2, -sr.width * 0.2), sr.center.translate(-sr.width * 0.2, sr.width * 0.2), x);
      }
    });
    _pill(Offset(W / 2, H * 0.1), s);
  }

  void _lighting() {
    _room(H * 0.6);
    final win = Rect.fromLTWH(W * 0.05, H * 0.1, W * 0.2, H * 0.4);
    c.drawRect(win, _lin(win, const [Color(0xFFFFFDE7), Color(0xFFFFECB3)]));
    const frame = Color(0xFF90A4AE);
    c.drawRect(win, _s(frame, 3 * U));
    c.drawLine(Offset(win.center.dx, win.top), Offset(win.center.dx, win.bottom), _s(frame, 2 * U));
    c.drawLine(Offset(win.left, win.center.dy), Offset(win.right, win.center.dy), _s(frame, 2 * U));
    _poly([Offset(win.right, win.top), Offset(W * 0.62, H * 0.95), Offset(W * 0.3, H * 0.95), Offset(win.right, win.bottom)],
        _f(const Color(0xFFFFE082), a: 0.18 + 0.14 * _wave));
    final g = H * 0.84, h = H * 0.66;
    final hp = Offset(W * 0.52, g);
    final handP = Offset(hp.dx + h * 0.24, g - h * 0.6);
    _person(hp, h, hand: handP);
    _phone(handP.translate(h * 0.03, -h * 0.04), h * 0.2, turn: 0.62, screen: (r) => _eScr(r));
    _pill(Offset(W, H * 0.14), '✓ ضوء من الجانب', col: _green, size: 12);
    _pill(Offset(W, H * 0.3), '✗ بلا انعكاس على الشاشة', col: _red, size: 12);
    _caption('غرفة مضاءة جيداً، بلا شمس مباشرة على الشاشة');
  }

  @override
  void paint(Canvas canvas, Size size) {
    c = canvas;
    W = size.width;
    H = size.height;
    if (W <= 0 || H <= 0) return;
    U = math.min(W / 360, H / 210);
    final w = _wave;
    switch (kind) {
      case SceneKind.distanceHelper:
        _distanceHelper();
        break;
      case SceneKind.distanceSelf:
        _distanceSelf();
        break;
      case SceneKind.nearHold:
        _near(0.32, label ?? '40 سم', _textScr, 'أمسك الهاتف أمام عينيك — الكاميرا تقيس المسافة');
        break;
      case SceneKind.amsler:
        _near(0.22, label ?? '33 سم', _gridScr, 'غطِّ العين الأخرى وثبّت نظرك على النقطة الحمراء');
        break;
      case SceneKind.farPoint:
        {
          final blur = w > 0.62 ? (w - 0.62) * 14 : 0.0;
          _near(0.08 + 0.58 * w, '${(20 + 45 * w).round()} سم', (r) => _linesScr(r, blur),
              'أبعد الهاتف ببطء — اضغط عند أول تشوش للخطوط',
              blurPill: blur > 0.6 ? 'بدأ يتشوش ← اضغط' : null);
        }
        break;
      case SceneKind.nearPoint:
        {
          final k = 1 - w;
          final blur = k < 0.3 ? (0.3 - k) * 14 : 0.0;
          _near(0.02 + 0.5 * k, '${(12 + 40 * k).round()} سم', (r) => _linesScr(r, blur), 'قرّب الهاتف ببطء — اضغط عند أول تشوش',
              blurPill: blur > 0.6 ? 'بدأ يتشوش ← اضغط' : null);
        }
        break;
      case SceneKind.coverEye:
        _coverEye();
        break;
      case SceneKind.pinhole:
        _pinhole();
        break;
      case SceneKind.cardCalibration:
        _card();
        break;
      case SceneKind.headGestures:
        _gestures();
        break;
      case SceneKind.lighting:
        _lighting();
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) =>
      old.t != t || old.kind != kind || old.label != label || old.coverLeft != coverLeft;
}
