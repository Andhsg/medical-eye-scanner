import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vision_native/vision_native.dart';

import '../models/vision_models.dart';

/// Where the pixels-per-millimetre value comes from.
enum ScreenSource { automatic, card, estimated }

extension ScreenSourceX on ScreenSource {
  String get ar {
    switch (this) {
      case ScreenSource.automatic:
        return 'تلقائي من الجهاز';
      case ScreenSource.card:
        return 'معايرة بالبطاقة';
      case ScreenSource.estimated:
        return 'تقدير تقريبي';
    }
  }
}

/// Physical description of the phone screen used to draw optotypes at exact sizes.
class ScreenProfile {
  final String model;
  final String manufacturer;
  final double? xdpi;
  final double? ydpi;
  final int widthPx; // physical pixels (portrait short side)
  final int heightPx; // physical pixels (portrait long side)
  final int? densityDpi;
  final double pxPerMm; // physical pixels per millimetre actually used
  final double? autoPxPerMm; // value reported by the system
  final ScreenSource source;
  final bool autoReliable;
  final List<String> notes;

  const ScreenProfile({
    required this.model,
    required this.manufacturer,
    required this.xdpi,
    required this.ydpi,
    required this.widthPx,
    required this.heightPx,
    required this.densityDpi,
    required this.pxPerMm,
    required this.autoPxPerMm,
    required this.source,
    required this.autoReliable,
    required this.notes,
  });

  double get widthMm => widthPx / pxPerMm;
  double get heightMm => heightPx / pxPerMm;
  double get diagonalInches => math.sqrt(widthMm * widthMm + heightMm * heightMm) / 25.4;
  double get ppi => pxPerMm * 25.4;

  /// Flutter logical pixels per millimetre.
  double logicalPerMm(double devicePixelRatio) => pxPerMm / devicePixelRatio;

  /// True when tests should not run before card calibration.
  bool get needsCard => source == ScreenSource.estimated;

  /// Card calibration recommended (auto value exists but looks doubtful).
  bool get cardRecommended => source == ScreenSource.automatic && !autoReliable;

  String get summary =>
      '$manufacturer $model · ${diagonalInches.toStringAsFixed(1)}" · ${ppi.round()} PPI · ${source.ar}';

  // ───────────────────────── capability planning ─────────────────────────

  /// Largest optotype that fits comfortably (60 % of the short side, mm).
  double get maxOptotypeMm => widthMm * 0.60;

  /// Smallest optotype we accept: the E needs ≥ 2 physical px per stroke → 10 px.
  double get minOptotypeMm => 10 / pxPerMm;

  /// Levels (largest → smallest) that can be drawn accurately at [distanceMm].
  List<double> levelsAt(double distanceMm) {
    final out = <double>[];
    for (final l in AcuityMath.ladder) {
      final h = AcuityMath.optotypeHeightMm(l, distanceMm);
      if (h <= maxOptotypeMm && h >= minOptotypeMm) out.add(l);
    }
    return out;
  }

  /// Recommended distance for the distance-acuity test: the farthest of 3 m / 2 m /
  /// 1.5 m / 1 m at which logMAR 1.0 still fits and logMAR ≤ 0.0 can be drawn.
  double recommendedDistanceMm() {
    for (final d in const [3000.0, 2000.0, 1500.0, 1000.0]) {
      final lv = levelsAt(d);
      if (lv.isNotEmpty && lv.first >= 1.0 - 1e-9 && lv.last <= 0.0 + 1e-9) return d;
    }
    return 1000;
  }

  Map<String, dynamic> toJson() => {
        'model': model,
        'manufacturer': manufacturer,
        'xdpi': xdpi,
        'ydpi': ydpi,
        'widthPx': widthPx,
        'heightPx': heightPx,
        'pxPerMm': pxPerMm,
        'source': source.name,
      };
}

/// Detects the physical screen automatically and keeps the card calibration.
class ScreenProfileService {
  ScreenProfileService._();
  static final ScreenProfileService instance = ScreenProfileService._();

  static const _standardBuckets = <int>{120, 160, 213, 240, 260, 280, 300, 320, 340, 360, 400, 420, 440, 480, 560, 640};

  ScreenProfile? _cached;
  ScreenProfile? get cached => _cached;

  String _key(String model) => 'vision.card_px_per_mm.${model.replaceAll(' ', '_')}';

  /// Build the profile. [context] is used for the Flutter fallback when the
  /// native plugin is not available.
  Future<ScreenProfile> load(BuildContext context, {bool refresh = false}) async {
    if (_cached != null && !refresh) return _cached!;
    final mq = MediaQuery.of(context);
    final dpr = mq.devicePixelRatio;
    final flutterW = (mq.size.shortestSide * dpr).round();
    final flutterH = (mq.size.longestSide * dpr).round();

    final m = await VisionNative.getDisplayMetrics();
    final prefs = await SharedPreferences.getInstance();

    final model = (m?['model'] as String?) ?? 'Android';
    final manufacturer = (m?['manufacturer'] as String?) ?? '';
    final xdpi = (m?['xdpi'] as num?)?.toDouble();
    final ydpi = (m?['ydpi'] as num?)?.toDouble();
    final wRaw = (m?['widthPixels'] as num?)?.toInt() ?? flutterW;
    final hRaw = (m?['heightPixels'] as num?)?.toInt() ?? flutterH;
    final widthPx = math.min(wRaw, hRaw);
    final heightPx = math.max(wRaw, hRaw);
    final densityDpi = (m?['densityDpi'] as num?)?.toInt();

    // ── reliability analysis of the system-reported density ──
    final notes = <String>[];
    double? autoPpm;
    var reliable = false;
    if (xdpi != null && ydpi != null && xdpi > 80 && ydpi > 80) {
      final avg = (xdpi + ydpi) / 2;
      autoPpm = avg / 25.4;
      reliable = true;
      final anis = (xdpi - ydpi).abs() / math.max(xdpi, ydpi);
      if (anis > 0.04) {
        reliable = false;
        notes.add('قيمتا الكثافة الأفقية والرأسية مختلفتان (${(anis * 100).toStringAsFixed(1)}%)');
      }
      final diag = math.sqrt(math.pow(widthPx / autoPpm, 2) + math.pow(heightPx / autoPpm, 2)) / 25.4;
      if (diag < 3.8 || diag > 13.5) {
        reliable = false;
        notes.add('قياس الشاشة المحسوب (${diag.toStringAsFixed(1)} بوصة) غير منطقي');
      }
      if (densityDpi != null &&
          _standardBuckets.contains(densityDpi) &&
          (xdpi - densityDpi).abs() < 0.5 &&
          (ydpi - densityDpi).abs() < 0.5) {
        reliable = false;
        notes.add('الجهاز يُبلغ عن كثافة قياسية مقرّبة وليست الحقيقية');
      }
      if (reliable) notes.add('تم التعرف على أبعاد الشاشة الحقيقية تلقائياً');
    } else {
      notes.add('تعذّر قراءة كثافة الشاشة من النظام');
    }

    // ── choose the value used for drawing ──
    final card = prefs.getDouble(_key(model));
    ScreenSource source;
    double ppm;
    if (card != null && card > 3 && card < 40) {
      source = ScreenSource.card;
      ppm = card;
      if (autoPpm != null) {
        final diff = (card - autoPpm) / autoPpm * 100;
        notes.add('فرق المعايرة بالبطاقة عن القيمة التلقائية: ${diff.toStringAsFixed(1)}%');
      }
    } else if (autoPpm != null) {
      source = ScreenSource.automatic;
      ppm = autoPpm;
    } else {
      source = ScreenSource.estimated;
      ppm = dpr * 160 / 25.4; // Android baseline estimate
    }

    _cached = ScreenProfile(
      model: model,
      manufacturer: manufacturer,
      xdpi: xdpi,
      ydpi: ydpi,
      widthPx: widthPx,
      heightPx: heightPx,
      densityDpi: densityDpi,
      pxPerMm: ppm,
      autoPxPerMm: autoPpm,
      source: source,
      autoReliable: reliable,
      notes: notes,
    );
    return _cached!;
  }

  Future<void> saveCardCalibration(BuildContext context, double pxPerMm) async {
    final prefs = await SharedPreferences.getInstance();
    final model = _cached?.model ?? 'Android';
    await prefs.setDouble(_key(model), pxPerMm);
    if (context.mounted) await load(context, refresh: true);
  }

  Future<void> clearCardCalibration(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final model = _cached?.model ?? 'Android';
    await prefs.remove(_key(model));
    if (context.mounted) await load(context, refresh: true);
  }
}
