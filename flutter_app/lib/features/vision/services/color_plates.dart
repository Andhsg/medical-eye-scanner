import 'dart:math' as math;
import 'dart:ui' show Color;

/// App-generated pseudo-isochromatic plates (original design, not Ishihara).
/// Figure and background dots share the same lightness range (random L*) and the
/// same value on the "other" colour axis, so the digit can only be seen through
/// the tested hue difference:
///   • red-green plates: figure a* = +30 (reddish) vs background a* = −28 (greenish), b* = +32
///   • tritan plates:    figure b* = −24 (bluish)  vs background b* = +34 (yellowish), a* = 0
///   • control plate:    large lightness difference — visible to everyone
class PlateDot {
  final double x; // normalised −1..1 inside the plate circle
  final double y;
  final double r;
  final Color color;
  const PlateDot(this.x, this.y, this.r, this.color);
}

class ColorPlate {
  final String kind; // control | redgreen | tritan
  final int digit;
  final List<PlateDot> dots;
  const ColorPlate(this.kind, this.digit, this.dots);
}

class ColorPlateFactory {
  ColorPlateFactory._();

  /// 7-segment masks (a b c d e f g) for digits 0..9.
  static const Map<int, String> _seg = {
    0: 'abcdef', 1: 'bc', 2: 'abdeg', 3: 'abcdg', 4: 'bcfg',
    5: 'acdfg', 6: 'acdefg', 7: 'abc', 8: 'abcdefg', 9: 'abcdfg',
  };

  /// Is (x,y) inside the digit drawn in the box |x|≤0.42, |y|≤0.62 (thick strokes)?
  static bool _inDigit(int d, double x, double y) {
    const w = 0.42, h = 0.62, t = 0.17;
    final segs = _seg[d]!;
    bool rect(double l, double tp, double r, double b) => x >= l && x <= r && y >= tp && y <= b;
    for (final s in segs.split('')) {
      switch (s) {
        case 'a':
          if (rect(-w, -h, w, -h + t)) return true;
          break;
        case 'b':
          if (rect(w - t, -h, w, 0)) return true;
          break;
        case 'c':
          if (rect(w - t, 0, w, h)) return true;
          break;
        case 'd':
          if (rect(-w, h - t, w, h)) return true;
          break;
        case 'e':
          if (rect(-w, 0, -w + t, h)) return true;
          break;
        case 'f':
          if (rect(-w, -h, -w + t, 0)) return true;
          break;
        case 'g':
          if (rect(-w, -t / 2, w, t / 2)) return true;
          break;
      }
    }
    return false;
  }

  /// [strength] 1.0 = strong chromatic difference (screens dichromats),
  /// ~0.7 = subtle (also catches many anomalous trichromats).
  static ColorPlate build(String kind, int digit, int seed, {double strength = 1.0}) {
    final rng = math.Random(seed);
    final dots = <PlateDot>[];
    var attempts = 0;
    while (dots.length < 420 && attempts < 9000) {
      attempts++;
      final r = 0.022 + rng.nextDouble() * 0.030;
      final ang = rng.nextDouble() * 2 * math.pi;
      final rad = math.sqrt(rng.nextDouble()) * (1 - r);
      final x = rad * math.cos(ang);
      final y = rad * math.sin(ang);
      var overlap = false;
      for (final o in dots) {
        final dx = o.x - x, dy = o.y - y;
        final m = o.r + r + 0.006;
        if (dx * dx + dy * dy < m * m) {
          overlap = true;
          break;
        }
      }
      if (overlap) continue;
      final inFig = _inDigit(digit, x, y);
      dots.add(PlateDot(x, y, r, _color(kind, inFig, rng, strength)));
    }
    return ColorPlate(kind, digit, dots);
  }

  /// Figure/background colours were optimised (Machado 2009 dichromacy simulation)
  /// so that they lie on the confusion lines: red-green plates ΔE*ab ≈ 40 for
  /// normal vision vs ≈ 6 (protan) / ≈ 3.5 (deutan); tritan plates ≈ 39 vs ≈ 5.
  /// Random lightness per dot masks residual luminance cues.
  static Color _color(String kind, bool figure, math.Random rng, double s) {
    switch (kind) {
      case 'control':
        return figure
            ? _lab(42 + rng.nextDouble() * 8, 38, 52) // deep orange
            : _lab(80 + rng.nextDouble() * 10, -6, -18); // pale blue-grey
      case 'tritan':
        final l = 58 + rng.nextDouble() * 20;
        return figure ? _lab(l, -22 - 8 * s, 22 + 18 * s) : _lab(l, -22 + 8 * s, 22 - 18 * s);
      case 'redgreen':
      default:
        final l = 54 + rng.nextDouble() * 20;
        return figure ? _lab(l, -12 + 20 * s, 12) : _lab(l, -12 - 20 * s, 12);
    }
  }

  /// CIE L*a*b* (D65) → sRGB.
  static Color _lab(double l, double a, double b) {
    final fy = (l + 16) / 116;
    final fx = fy + a / 500;
    final fz = fy - b / 200;
    double inv(double t) => t * t * t > 0.008856 ? t * t * t : (t - 16 / 116) / 7.787;
    final x = 0.95047 * inv(fx);
    final y = 1.00000 * inv(fy);
    final z = 1.08883 * inv(fz);
    var r = 3.2406 * x - 1.5372 * y - 0.4986 * z;
    var g = -0.9689 * x + 1.8758 * y + 0.0415 * z;
    var bl = 0.0557 * x - 0.2040 * y + 1.0570 * z;
    int enc(double c) {
      c = c.clamp(0.0, 1.0).toDouble();
      final v = c <= 0.0031308 ? 12.92 * c : 1.055 * math.pow(c, 1 / 2.4).toDouble() - 0.055;
      return (v * 255).round().clamp(0, 255).toInt();
    }

    return Color.fromARGB(255, enc(r), enc(g), enc(bl));
  }

  /// Standard sequence: 1 control + 6 red-green + 2 tritan, random digits.
  static List<ColorPlate> sequence(int seed) {
    final rng = math.Random(seed);
    final kinds = ['control', ...List.filled(6, 'redgreen'), 'tritan', 'tritan'];
    final out = <ColorPlate>[];
    var prev = -1;
    for (var i = 0; i < kinds.length; i++) {
      var d = rng.nextInt(10);
      while (d == prev || d == 1) {
        d = rng.nextInt(10); // avoid repeats and the thin "1"
      }
      prev = d;
      // red-green plates alternate strong / subtle differences
      final strength = (kinds[i] == 'redgreen' && i.isEven) ? 0.7 : 1.0;
      out.add(build(kinds[i], d, seed * 31 + i, strength: strength));
    }
    return out;
  }
}
