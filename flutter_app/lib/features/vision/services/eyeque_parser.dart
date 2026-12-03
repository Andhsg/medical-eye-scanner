import '../models/vision_models.dart';

/// Validation + parsing for EyeQue VisionCheck 2 EyeGlass Numbers.
/// Device range (manual): SPH −10 … +8 D (0.25 steps), CYL 0 … −5 D (0.25 steps), AXIS 0–180°.
class EyeQueRules {
  EyeQueRules._();
  static const double sphMin = -10.0;
  static const double sphMax = 8.0;
  static const double cylMin = -5.0; // minus cylinder convention
  static const double addMin = 0.75;
  static const double addMax = 3.50;
  static const double pdMin = 50;
  static const double pdMax = 80;

  static bool _quarter(double v) => ((v * 4) - (v * 4).round()).abs() < 1e-6;

  static double? parseNum(String s) {
    final t = s
        .trim()
        .replaceAll('٫', '.')
        .replaceAll(',', '.')
        .replaceAll('−', '-')
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9');
    if (t.isEmpty) return null;
    if (t.toUpperCase() == 'PL' || t.toUpperCase() == 'PLANO') return 0;
    return double.tryParse(t);
  }

  /// Validates one eye. Positive cylinder is accepted and transposed to minus form.
  /// Returns (eye, errors, transposedNote).
  static (RefractionEye?, List<String>, String?) validateEye(
    String label,
    String sphS,
    String cylS,
    String axisS,
    String addS,
  ) {
    final errors = <String>[];
    String? note;
    final sph = parseNum(sphS);
    final cyl = cylS.trim().isEmpty ? 0.0 : parseNum(cylS);
    final axisD = axisS.trim().isEmpty ? null : parseNum(axisS);
    final add = addS.trim().isEmpty ? null : parseNum(addS);

    if (sph == null) {
      errors.add('$label: أدخل قيمة SPH');
    }
    if (cyl == null) errors.add('$label: قيمة CYL غير صحيحة');
    if (errors.isNotEmpty) return (null, errors, null);

    var s = sph!;
    var c = cyl!;
    var a = axisD?.round() ?? 0;

    if (!_quarter(s)) errors.add('$label: SPH يجب أن يكون من مضاعفات 0.25');
    if (!_quarter(c)) errors.add('$label: CYL يجب أن يكون من مضاعفات 0.25');

    if (c > 0) {
      // transpose plus-cylinder → minus-cylinder
      s = s + c;
      c = -c;
      a = a == 0 ? 90 : ((a + 90 - 1) % 180) + 1;
      note = '$label: تم تحويل الأسطوانة الموجبة إلى الصيغة السالبة تلقائياً';
    }
    if (c != 0) {
      if (axisD == null) {
        errors.add('$label: AXIS مطلوب عند وجود CYL');
      } else if (a < 1 || a > 180) {
        errors.add('$label: AXIS بين 1 و180');
      }
    } else {
      a = 0;
    }
    if (s < sphMin || s > sphMax) {
      errors.add('$label: SPH خارج مدى جهاز EyeQue (−10 إلى +8)');
    }
    if (c < cylMin) errors.add('$label: CYL خارج مدى الجهاز (0 إلى −5)');
    if (add != null) {
      if (add < addMin || add > addMax || !_quarter(add)) {
        errors.add('$label: ADD بين +0.75 و+3.50 بخطوات 0.25');
      }
    }
    if (errors.isNotEmpty) return (null, errors, note);
    return (RefractionEye(sph: s, cyl: c, axis: a, add: add), errors, note);
  }

  static String? validatePd(String s) {
    if (s.trim().isEmpty) return null;
    final v = parseNum(s);
    if (v == null || v < pdMin || v > pdMax) return 'PD بين 50 و80 ملم';
    return null;
  }
}

/// Parsed values from an OCR'd EyeQue results screen.
class EyeQueScan {
  final Map<String, String> right; // sph, cyl, axis, add
  final Map<String, String> left;
  final String? pd;
  final bool found;
  const EyeQueScan(this.right, this.left, this.pd, this.found);
}

/// Best-effort parser: the user always reviews the values before saving.
class EyeQueTextParser {
  EyeQueTextParser._();

  static final _signed = RegExp(r'[+\-−]?\s?\d{1,2}[.,]\d{2}');
  static final _axis = RegExp(r'(?:AXIS|AX|AXE|×|x|X)\s*[:=]?\s*(\d{1,3})');
  static final _add = RegExp(r'ADD\s*[:=]?\s*([+\-]?\d[.,]\d{2})', caseSensitive: false);
  static final _pd = RegExp(r'PD\s*[:=]?\s*(\d{2}(?:[.,]\d)?)', caseSensitive: false);

  static EyeQueScan parse(String text) {
    final t = text.replaceAll('\r', '\n');
    final upper = t.toUpperCase();

    int idxOf(List<String> keys) {
      var best = -1;
      for (final k in keys) {
        final i = upper.indexOf(k);
        if (i >= 0 && (best < 0 || i < best)) best = i;
      }
      return best;
    }

    final rIdx = idxOf(['OD', 'RIGHT', 'R:', 'R EYE', 'اليمنى']);
    final lIdx = idxOf(['OS', 'LEFT', 'L:', 'L EYE', 'اليسرى']);
    String segR = '';
    String segL = '';
    if (rIdx >= 0 && lIdx >= 0) {
      if (rIdx < lIdx) {
        segR = t.substring(rIdx, lIdx);
        segL = t.substring(lIdx);
      } else {
        segL = t.substring(lIdx, rIdx);
        segR = t.substring(rIdx);
      }
    } else {
      // no labels: assume first half right, second half left
      final half = t.length ~/ 2;
      segR = t.substring(0, half);
      segL = t.substring(half);
    }

    final right = _eye(segR);
    final left = _eye(segL);
    final pd = _pd.firstMatch(t)?.group(1);
    final found = right.isNotEmpty || left.isNotEmpty;
    return EyeQueScan(right, left, pd, found);
  }

  static Map<String, String> _eye(String seg) {
    final m = <String, String>{};
    final addMatch = _add.firstMatch(seg);
    var work = seg;
    if (addMatch != null) {
      m['add'] = addMatch.group(1)!.replaceAll(',', '.');
      work = seg.replaceRange(addMatch.start, addMatch.end, ' ');
    }
    final nums = _signed
        .allMatches(work)
        .map((e) => e.group(0)!.replaceAll(' ', '').replaceAll(',', '.').replaceAll('−', '-'))
        .toList();
    if (nums.isNotEmpty) m['sph'] = nums[0];
    if (nums.length > 1) m['cyl'] = nums[1];
    final ax = _axis.firstMatch(work);
    if (ax != null) {
      final v = int.tryParse(ax.group(1)!);
      if (v != null && v >= 0 && v <= 180) m['axis'] = v.toString();
    }
    return m;
  }
}
