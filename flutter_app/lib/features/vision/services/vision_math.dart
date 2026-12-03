import 'dart:math' as math;

import '../models/vision_models.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// Phone refraction — far-point method
///
/// A myopic eye sees sharply only up to its far point. Moving the phone away
/// until fine lines just start to blur gives the far-point distance d (measured
/// by the front camera). Spectacle-plane power (vertex 12 mm):
///        F = −1 / (d − 0.012)      [d in metres]
/// Astigmatism: lines blur according to the power of the meridian
/// PERPENDICULAR to them, so two orthogonal line targets give the two principal
/// meridian powers → SPH / CYL / AXIS in minus-cylinder form.
/// Near point (accommodation amplitude A = 1/NP + K) → reading ADD that keeps
/// half of A in reserve for 40 cm: ADD = 2.50 − A/2.
/// ═══════════════════════════════════════════════════════════════════════════
class RefractionMath {
  RefractionMath._();
  static const double vertexM = 0.012;

  static double roundQuarter(double v) => (v * 4).round() / 4;

  static double powerFromFarPoint(double farPointMm) {
    final d = farPointMm / 1000.0;
    return -1.0 / (d - vertexM);
  }

  static double median(List<double> v) {
    if (v.isEmpty) return double.nan;
    final s = List<double>.from(v)..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  /// Spread of repeated measurements in dioptres (max − min).
  static double spreadD(List<double> farPointsMm) {
    if (farPointsMm.length < 2) return 0;
    final p = farPointsMm.map(powerFromFarPoint).toList();
    return p.reduce(math.max) - p.reduce(math.min);
  }

  /// Rule of 30: darkest line at clock hour h (1..6) → minus-cylinder axis h×30 (TABO).
  static int axisFromHour(int h) {
    final a = (h * 30) % 180;
    return a == 0 ? 180 : a;
  }

  static int perpendicular(int axis) => ((axis + 90 - 1) % 180) + 1;

  /// Combine meridian powers into minus-cylinder notation.
  /// [powerA] belongs to meridian [meridianA]; [powerB] to the perpendicular one.
  static RefractionEye combine({required double powerA, double? powerB, required int meridianA, double? add}) {
    final a = roundQuarter(powerA);
    if (powerB == null) return RefractionEye(sph: a, cyl: 0, axis: 0, add: add);
    final b = roundQuarter(powerB);
    final sph = math.max(a, b);
    var cyl = math.min(a, b) - sph;
    var axis = a >= b ? meridianA : perpendicular(meridianA);
    if (cyl.abs() < 0.25) {
      cyl = 0;
      axis = 0;
      return RefractionEye(sph: roundQuarter((a + b) / 2), cyl: 0, axis: 0, add: add);
    }
    return RefractionEye(sph: sph, cyl: cyl, axis: axis, add: add);
  }

  /// Accommodation amplitude from the near point [npMm] measured with ocular
  /// refraction [k] (0 when wearing the distance correction; negative for myopia).
  static double amplitude(double npMm, {double k = 0}) => 1000.0 / npMm + k;

  /// Hofstetter minimum expected amplitude for age.
  static double expectedMinAmplitude(int age) => math.max(0, 15 - 0.25 * age);

  /// Reading addition for 40 cm (null when not needed).
  static double? addFor40cm(double amplitudeD) {
    final add = roundQuarter(2.50 - amplitudeD / 2);
    if (add < 0.75) return null;
    return math.min(add, 3.00);
  }

  /// Typical reading addition by age (used when the near point is beyond arm's length).
  static double? addForAge(int age) {
    if (age < 40) return null;
    if (age < 45) return 1.00;
    if (age < 50) return 1.50;
    if (age < 55) return 2.00;
    if (age < 60) return 2.25;
    return 2.50;
  }

  /// Line-target stroke: 1.5 arc-minutes, but never thinner than 2 physical pixels.
  static double gratingStrokeMm(double distanceMm, double pxPerMm) {
    final mm = distanceMm * math.tan(1.5 / 60 * math.pi / 180);
    return math.max(mm, 2 / pxPerMm);
  }
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Contrast sensitivity — luminance-correct grey levels on an sRGB screen
/// Weber contrast of a dark letter on white: C = 1 − L_letter (linear light).
/// ═══════════════════════════════════════════════════════════════════════════
class ContrastMath {
  ContrastMath._();

  /// Pelli-Robson levels (log units).
  static const List<double> levels = [
    0.00, 0.15, 0.30, 0.45, 0.60, 0.75, 0.90, 1.05, 1.20, 1.35, 1.50, 1.65, 1.80, 1.95, 2.10, 2.25,
  ];

  static double _toLinear(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  static double _toSrgb(double l) => l <= 0.0031308 ? 12.92 * l : 1.055 * math.pow(l, 1 / 2.4).toDouble() - 0.055;

  /// 8-bit grey value that best approximates the contrast of [logCS].
  static int greyFor(double logCS) {
    final c = math.pow(10, -logCS).toDouble();
    final lin = (1 - c).clamp(0.0, 1.0).toDouble();
    return (_toSrgb(lin) * 255).round().clamp(0, 254).toInt();
  }

  /// Contrast actually produced by a grey value (log units).
  static double achievedLogCS(int grey) {
    final lin = _toLinear(grey / 255.0);
    final c = 1 - lin;
    if (c <= 0) return 3;
    return -math.log(c) / math.ln10;
  }

  /// Highest level this screen can render distinctly (254 = lightest non-white grey).
  static double get maxRenderable => achievedLogCS(254);

  /// Levels that map to distinct grey values (drops duplicates caused by 8-bit quantisation).
  static List<double> renderableLevels() {
    final out = <double>[];
    final seen = <int>{};
    for (final l in levels) {
      final g = greyFor(l);
      if (seen.add(g)) out.add(l);
    }
    return out;
  }

  static String interpret(double logCS, int? age) {
    final old = age != null && age >= 60;
    if (logCS >= (old ? 1.50 : 1.65)) return 'طبيعي';
    if (logCS >= 1.05) return 'منخفض قليلاً';
    return 'منخفض بوضوح';
  }
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Validation statistics (Bland–Altman agreement between app and chart)
/// ═══════════════════════════════════════════════════════════════════════════
class AgreementStats {
  final int n;
  final double bias;
  final double sd;
  final double within01; // fraction |diff| ≤ 0.10
  final double within02;
  const AgreementStats(this.n, this.bias, this.sd, this.within01, this.within02);

  double get loaLow => bias - 1.96 * sd;
  double get loaHigh => bias + 1.96 * sd;

  static AgreementStats? of(List<ValidationPair> pairs) {
    if (pairs.length < 2) return null;
    final d = pairs.map((p) => p.diff).toList();
    final mean = d.reduce((a, b) => a + b) / d.length;
    final varS = d.map((x) => (x - mean) * (x - mean)).reduce((a, b) => a + b) / (d.length - 1);
    final w1 = d.where((x) => x.abs() <= 0.10 + 1e-9).length / d.length;
    final w2 = d.where((x) => x.abs() <= 0.20 + 1e-9).length / d.length;
    return AgreementStats(d.length, mean, math.sqrt(varS), w1, w2);
  }
}
