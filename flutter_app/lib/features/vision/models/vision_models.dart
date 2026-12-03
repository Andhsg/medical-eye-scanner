import 'dart:math' as math;

/// ═══════════════════════════════════════════════════════════════════════════
/// Vision test models — نماذج بيانات تبويب قياس النظر
/// ═══════════════════════════════════════════════════════════════════════════

enum EyeSide { right, left, both }

extension EyeSideX on EyeSide {
  String get ar {
    switch (this) {
      case EyeSide.right:
        return 'العين اليمنى';
      case EyeSide.left:
        return 'العين اليسرى';
      case EyeSide.both:
        return 'العينان معاً';
    }
  }

  /// Clinical abbreviation (OD / OS / OU)
  String get code {
    switch (this) {
      case EyeSide.right:
        return 'OD';
      case EyeSide.left:
        return 'OS';
      case EyeSide.both:
        return 'OU';
    }
  }

  static EyeSide fromCode(String c) {
    switch (c) {
      case 'OD':
        return EyeSide.right;
      case 'OS':
        return EyeSide.left;
      default:
        return EyeSide.both;
    }
  }
}

enum AcuityMode { distance, near }

extension AcuityModeX on AcuityMode {
  String get ar => this == AcuityMode.distance ? 'حدة الإبصار البعيد' : 'حدة الإبصار القريب';
  String get code => this == AcuityMode.distance ? 'distance' : 'near';
}

/// Direction the arms of the tumbling E point to.
enum EOrientation { right, down, left, up }

extension EOrientationX on EOrientation {
  /// Clockwise rotation from the base E (arms pointing right).
  double get radians {
    switch (this) {
      case EOrientation.right:
        return 0;
      case EOrientation.down:
        return math.pi / 2;
      case EOrientation.left:
        return math.pi;
      case EOrientation.up:
        return 3 * math.pi / 2;
    }
  }

  String get ar {
    switch (this) {
      case EOrientation.right:
        return 'يمين';
      case EOrientation.down:
        return 'أسفل';
      case EOrientation.left:
        return 'يسار';
      case EOrientation.up:
        return 'أعلى';
    }
  }
}

/// Optotype family. HOTV (letters H, O, T, V matched on a card) is the
/// standard for children aged 3–7 who cannot name directions reliably.
enum OptotypeType { tumblingE, hotv }

extension OptotypeTypeX on OptotypeType {
  String get ar => this == OptotypeType.tumblingE ? 'حرف E المتقلب' : 'حروف HOTV (للأطفال)';
  static OptotypeType fromCode(String? c) => c == 'hotv' ? OptotypeType.hotv : OptotypeType.tumblingE;
}

/// How answers are entered during the distance test.
enum ResponseMode { examiner, headGesture, self }

extension ResponseModeX on ResponseMode {
  String get ar {
    switch (this) {
      case ResponseMode.examiner:
        return 'مساعد يُدخل الإجابة';
      case ResponseMode.headGesture:
        return 'حركة الرأس (بدون مساعد)';
      case ResponseMode.self:
        return 'المفحوص يُجيب بنفسه';
    }
  }

  static ResponseMode fromCode(String? c) =>
      ResponseMode.values.firstWhere((m) => m.name == c, orElse: () => ResponseMode.examiner);
}

/// HOTV letters reuse the 4-alternative engine: each orientation maps to one letter.
extension HotvX on EOrientation {
  String get hotv {
    switch (this) {
      case EOrientation.right:
        return 'H';
      case EOrientation.down:
        return 'O';
      case EOrientation.left:
        return 'T';
      case EOrientation.up:
        return 'V';
    }
  }
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Visual-acuity math (logMAR / Snellen / optotype size)
/// ═══════════════════════════════════════════════════════════════════════════
class AcuityMath {
  AcuityMath._();

  /// Standard ETDRS ladder, largest → smallest.
  static const List<double> ladder = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.1, 0.0, -0.1, -0.2, -0.3];

  static const Map<String, String> _snellen6 = {
    '1.0': '6/60', '0.9': '6/48', '0.8': '6/38', '0.7': '6/30', '0.6': '6/24', '0.5': '6/19',
    '0.4': '6/15', '0.3': '6/12', '0.2': '6/9.5', '0.1': '6/7.5', '0.0': '6/6', '-0.1': '6/4.8',
    '-0.2': '6/3.8', '-0.3': '6/3',
  };
  static const Map<String, String> _snellen20 = {
    '1.0': '20/200', '0.9': '20/160', '0.8': '20/125', '0.7': '20/100', '0.6': '20/80', '0.5': '20/63',
    '0.4': '20/50', '0.3': '20/40', '0.2': '20/32', '0.1': '20/25', '0.0': '20/20', '-0.1': '20/16',
    '-0.2': '20/12.5', '-0.3': '20/10',
  };

  static String _key(double v) {
    final r = (v * 10).round() / 10;
    if (r == 0) return '0.0';
    return r.toStringAsFixed(1);
  }

  static bool _onLadder(double v) => ((v * 10) - (v * 10).round()).abs() < 0.001;

  static String snellen6(double logMAR) {
    if (_onLadder(logMAR) && _snellen6.containsKey(_key(logMAR))) return _snellen6[_key(logMAR)]!;
    final d = 6 * math.pow(10, logMAR);
    return '6/${d < 10 ? d.toStringAsFixed(1) : d.round().toString()}';
  }

  static String snellen20(double logMAR) {
    if (_onLadder(logMAR) && _snellen20.containsKey(_key(logMAR))) return _snellen20[_key(logMAR)]!;
    return '20/${(20 * math.pow(10, logMAR)).round()}';
  }

  static double decimal(double logMAR) => 1 / math.pow(10, logMAR).toDouble();

  static String formatLogMAR(double v) {
    final s = v.toStringAsFixed(2);
    return s == '-0.00' ? '0.00' : s;
  }

  /// Height (= width) of a 5×5 tumbling E that subtends 5·10^logMAR arc-minutes.
  static double optotypeHeightMm(double logMAR, double distanceMm) {
    final arcMin = 5 * math.pow(10, logMAR);
    final rad = arcMin / 60.0 * math.pi / 180.0;
    return 2 * distanceMm * math.tan(rad / 2);
  }

  /// Near-vision equivalent in M-units at 40 cm (1M ≈ 1.45 mm at 40 cm for logMAR 0.4).
  static String nearMUnits(double logMAR, {double distanceCm = 40}) {
    final m = (distanceCm / 100.0) * math.pow(10, logMAR);
    return '${m.toStringAsFixed(2)}M';
  }
}

/// WHO / ICD-11 presenting distance visual-impairment categories.
enum WhoCategory { none, mild, moderate, severe, blindness }

extension WhoCategoryX on WhoCategory {
  String get ar {
    switch (this) {
      case WhoCategory.none:
        return 'لا يوجد ضعف بصر';
      case WhoCategory.mild:
        return 'ضعف بصر خفيف';
      case WhoCategory.moderate:
        return 'ضعف بصر متوسط';
      case WhoCategory.severe:
        return 'ضعف بصر شديد';
      case WhoCategory.blindness:
        return 'عمى (حسب تصنيف المنظمة)';
    }
  }

  String get range {
    switch (this) {
      case WhoCategory.none:
        return '6/12 أو أفضل';
      case WhoCategory.mild:
        return 'أسوأ من 6/12 حتى 6/18';
      case WhoCategory.moderate:
        return 'أسوأ من 6/18 حتى 6/60';
      case WhoCategory.severe:
        return 'أسوأ من 6/60 حتى 3/60';
      case WhoCategory.blindness:
        return 'أسوأ من 3/60';
    }
  }

  static WhoCategory fromLogMAR(double logMAR) {
    if (logMAR <= 0.30 + 1e-9) return WhoCategory.none;
    if (logMAR <= 0.48 + 1e-9) return WhoCategory.mild;
    if (logMAR <= 1.00 + 1e-9) return WhoCategory.moderate;
    if (logMAR <= 1.30 + 1e-9) return WhoCategory.severe;
    return WhoCategory.blindness;
  }
}

/// Severity used for colors and ordering of recommendations.
enum VisionSeverity { normal, watch, refer, urgent }

class VisionRecommendation {
  final String title;
  final String detail;
  final VisionSeverity severity;
  const VisionRecommendation(this.title, this.detail, this.severity);

  Map<String, dynamic> toJson() => {'title': title, 'detail': detail, 'severity': severity.name};
  factory VisionRecommendation.fromJson(Map<String, dynamic> j) => VisionRecommendation(
        j['title'] as String? ?? '',
        j['detail'] as String? ?? '',
        VisionSeverity.values.firstWhere((s) => s.name == j['severity'], orElse: () => VisionSeverity.watch),
      );
}

/// One line of the line-by-line (ETDRS) phase.
class LineScore {
  final double logMAR;
  final int correct;
  final int shown;
  const LineScore(this.logMAR, this.correct, this.shown);
  Map<String, dynamic> toJson() => {'logMAR': logMAR, 'correct': correct, 'shown': shown};
  factory LineScore.fromJson(Map<String, dynamic> j) =>
      LineScore((j['logMAR'] as num).toDouble(), j['correct'] as int, j['shown'] as int);
}

/// Result of one eye (or both eyes for near vision).
class EyeAcuityResult {
  final EyeSide eye;
  final double? logMAR; // null when off-chart (worse than the largest line)
  final bool offChart;
  final bool floorReached; // passed the smallest renderable line
  final double topLevel; // largest line available on this screen/distance
  final double floorLevel; // smallest line available on this screen/distance
  final List<LineScore> lines;
  final int trials;
  final int durationSec;
  final double? meanDistanceMm;
  final double? pinholeLogMAR;
  final bool pinholeOffChart;
  final bool pinholeDone;

  const EyeAcuityResult({
    required this.eye,
    required this.logMAR,
    required this.offChart,
    required this.floorReached,
    required this.topLevel,
    required this.floorLevel,
    required this.lines,
    required this.trials,
    required this.durationSec,
    this.meanDistanceMm,
    this.pinholeLogMAR,
    this.pinholeOffChart = false,
    this.pinholeDone = false,
  });

  /// Value used for comparisons (off-chart is treated as top + 0.1).
  double get effectiveLogMAR => logMAR ?? (topLevel + 0.1);

  double? get pinholeEffective => pinholeDone ? (pinholeLogMAR ?? (topLevel + 0.1)) : null;

  /// Improvement in logMAR with pinhole (positive = better).
  double? get pinholeGain => pinholeDone ? effectiveLogMAR - pinholeEffective! : null;

  String get displaySnellen6 =>
      offChart ? 'أسوأ من ${AcuityMath.snellen6(topLevel)}' : AcuityMath.snellen6(logMAR!);
  String get displaySnellen20 =>
      offChart ? '< ${AcuityMath.snellen20(topLevel)}' : AcuityMath.snellen20(logMAR!);
  String get displayLogMAR => offChart
      ? '> ${AcuityMath.formatLogMAR(topLevel)}'
      : (floorReached ? '≤ ${AcuityMath.formatLogMAR(logMAR!)}' : AcuityMath.formatLogMAR(logMAR!));

  EyeAcuityResult withPinhole(double? pinLogMAR, bool pinOff) => EyeAcuityResult(
        eye: eye,
        logMAR: logMAR,
        offChart: offChart,
        floorReached: floorReached,
        topLevel: topLevel,
        floorLevel: floorLevel,
        lines: lines,
        trials: trials,
        durationSec: durationSec,
        meanDistanceMm: meanDistanceMm,
        pinholeLogMAR: pinLogMAR,
        pinholeOffChart: pinOff,
        pinholeDone: true,
      );

  Map<String, dynamic> toJson() => {
        'eye': eye.code,
        'logMAR': logMAR,
        'offChart': offChart,
        'floorReached': floorReached,
        'topLevel': topLevel,
        'floorLevel': floorLevel,
        'lines': lines.map((l) => l.toJson()).toList(),
        'trials': trials,
        'durationSec': durationSec,
        'meanDistanceMm': meanDistanceMm,
        'pinholeLogMAR': pinholeLogMAR,
        'pinholeOffChart': pinholeOffChart,
        'pinholeDone': pinholeDone,
      };

  factory EyeAcuityResult.fromJson(Map<String, dynamic> j) => EyeAcuityResult(
        eye: EyeSideX.fromCode(j['eye'] as String? ?? 'OU'),
        logMAR: (j['logMAR'] as num?)?.toDouble(),
        offChart: j['offChart'] as bool? ?? false,
        floorReached: j['floorReached'] as bool? ?? false,
        topLevel: (j['topLevel'] as num?)?.toDouble() ?? 1.0,
        floorLevel: (j['floorLevel'] as num?)?.toDouble() ?? -0.3,
        lines: ((j['lines'] as List?) ?? const [])
            .map((e) => LineScore.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        trials: j['trials'] as int? ?? 0,
        durationSec: j['durationSec'] as int? ?? 0,
        meanDistanceMm: (j['meanDistanceMm'] as num?)?.toDouble(),
        pinholeLogMAR: (j['pinholeLogMAR'] as num?)?.toDouble(),
        pinholeOffChart: j['pinholeOffChart'] as bool? ?? false,
        pinholeDone: j['pinholeDone'] as bool? ?? false,
      );
}

/// Full acuity session (distance: OD + OS, near: OU).
class AcuitySession {
  final AcuityMode mode;
  final DateTime createdAt;
  final String? patientName;
  final bool withCorrection; // tested with glasses/contacts
  final double targetDistanceMm;
  final bool liveDistance; // camera-based automatic distance calibration was active
  final String screenSummary;
  final int? age;
  final List<EyeAcuityResult> eyes;
  final List<VisionRecommendation> recommendations;
  final OptotypeType optotype;
  final ResponseMode responseMode;
  final String? patientId;

  const AcuitySession({
    required this.mode,
    required this.createdAt,
    required this.patientName,
    required this.withCorrection,
    required this.targetDistanceMm,
    required this.liveDistance,
    required this.screenSummary,
    required this.age,
    required this.eyes,
    required this.recommendations,
    this.optotype = OptotypeType.tumblingE,
    this.responseMode = ResponseMode.examiner,
    this.patientId,
  });

  EyeAcuityResult? eye(EyeSide s) {
    for (final e in eyes) {
      if (e.eye == s) return e;
    }
    return null;
  }

  /// Better-eye value (used for WHO category).
  double get betterEyeLogMAR {
    if (eyes.isEmpty) return 0;
    return eyes.map((e) => e.effectiveLogMAR).reduce(math.min);
  }

  WhoCategory get whoCategory => WhoCategoryX.fromLogMAR(betterEyeLogMAR);

  Map<String, dynamic> toJson() => {
        'mode': mode.code,
        'createdAt': createdAt.toIso8601String(),
        'patientName': patientName,
        'withCorrection': withCorrection,
        'targetDistanceMm': targetDistanceMm,
        'liveDistance': liveDistance,
        'screenSummary': screenSummary,
        'age': age,
        'eyes': eyes.map((e) => e.toJson()).toList(),
        'recommendations': recommendations.map((r) => r.toJson()).toList(),
        'optotype': optotype.name,
        'responseMode': responseMode.name,
        'patientId': patientId,
      };

  factory AcuitySession.fromJson(Map<String, dynamic> j) => AcuitySession(
        mode: j['mode'] == 'near' ? AcuityMode.near : AcuityMode.distance,
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
        patientName: j['patientName'] as String?,
        withCorrection: j['withCorrection'] as bool? ?? false,
        targetDistanceMm: (j['targetDistanceMm'] as num?)?.toDouble() ?? 2000,
        liveDistance: j['liveDistance'] as bool? ?? false,
        screenSummary: j['screenSummary'] as String? ?? '',
        age: j['age'] as int?,
        eyes: ((j['eyes'] as List?) ?? const [])
            .map((e) => EyeAcuityResult.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        recommendations: ((j['recommendations'] as List?) ?? const [])
            .map((e) => VisionRecommendation.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        optotype: OptotypeTypeX.fromCode(j['optotype'] as String?),
        responseMode: ResponseModeX.fromCode(j['responseMode'] as String?),
        patientId: j['patientId'] as String?,
      );
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Refraction (imported from EyeQue VisionCheck 2 — EyeGlass Numbers)
/// ═══════════════════════════════════════════════════════════════════════════
class RefractionEye {
  final double sph;
  final double cyl; // stored in minus-cylinder convention
  final int axis; // 1..180 (0 when cyl == 0)
  final double? add;

  const RefractionEye({required this.sph, required this.cyl, required this.axis, this.add});

  double get sphericalEquivalent => sph + cyl / 2;

  String get formatted {
    String f(double v) => (v > 0 ? '+' : '') + v.toStringAsFixed(2);
    final c = cyl == 0 ? 'DS' : '${f(cyl)} × ${axis.toString().padLeft(3, '0')}';
    return '${f(sph)} $c${add != null ? '  ADD ${f(add!)}' : ''}';
  }

  Map<String, dynamic> toJson() => {'sph': sph, 'cyl': cyl, 'axis': axis, 'add': add};
  factory RefractionEye.fromJson(Map<String, dynamic> j) => RefractionEye(
        sph: (j['sph'] as num).toDouble(),
        cyl: (j['cyl'] as num).toDouble(),
        axis: (j['axis'] as num).toInt(),
        add: (j['add'] as num?)?.toDouble(),
      );
}

class RefractionRecord {
  final RefractionEye right;
  final RefractionEye left;
  final double? pdMm;
  final String source; // eyeque_manual | eyeque_scan
  final int testsCount;
  final DateTime testDate;
  final String? patientName;
  final List<VisionRecommendation> recommendations;

  const RefractionRecord({
    required this.right,
    required this.left,
    required this.pdMm,
    required this.source,
    required this.testsCount,
    required this.testDate,
    required this.patientName,
    required this.recommendations,
  });

  Map<String, dynamic> toJson() => {
        'right': right.toJson(),
        'left': left.toJson(),
        'pdMm': pdMm,
        'source': source,
        'testsCount': testsCount,
        'testDate': testDate.toIso8601String(),
        'patientName': patientName,
        'recommendations': recommendations.map((r) => r.toJson()).toList(),
      };

  factory RefractionRecord.fromJson(Map<String, dynamic> j) => RefractionRecord(
        right: RefractionEye.fromJson(Map<String, dynamic>.from(j['right'] as Map)),
        left: RefractionEye.fromJson(Map<String, dynamic>.from(j['left'] as Map)),
        pdMm: (j['pdMm'] as num?)?.toDouble(),
        source: j['source'] as String? ?? 'eyeque_manual',
        testsCount: j['testsCount'] as int? ?? 1,
        testDate: DateTime.tryParse(j['testDate'] as String? ?? '') ?? DateTime.now(),
        patientName: j['patientName'] as String?,
        recommendations: ((j['recommendations'] as List?) ?? const [])
            .map((e) => VisionRecommendation.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Amsler grid & astigmatism dial
/// ═══════════════════════════════════════════════════════════════════════════
class AmslerEyeResult {
  final EyeSide eye;
  final int gridCells; // cells per side
  final List<int> marked; // cell index = row * gridCells + col
  final bool centralDotVisible;

  const AmslerEyeResult({
    required this.eye,
    required this.gridCells,
    required this.marked,
    required this.centralDotVisible,
  });

  bool get abnormal => marked.isNotEmpty || !centralDotVisible;

  /// Quadrants with distortion (as seen by the patient).
  List<String> get quadrants {
    final q = <String>{};
    final half = gridCells / 2;
    for (final i in marked) {
      final r = i ~/ gridCells;
      final c = i % gridCells;
      final top = r < half;
      final leftSide = c < half;
      q.add('${top ? 'العلوي' : 'السفلي'} ${leftSide ? 'الأيسر' : 'الأيمن'}');
    }
    return q.toList();
  }

  Map<String, dynamic> toJson() =>
      {'eye': eye.code, 'gridCells': gridCells, 'marked': marked, 'centralDotVisible': centralDotVisible};
  factory AmslerEyeResult.fromJson(Map<String, dynamic> j) => AmslerEyeResult(
        eye: EyeSideX.fromCode(j['eye'] as String? ?? 'OD'),
        gridCells: j['gridCells'] as int? ?? 12,
        marked: ((j['marked'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        centralDotVisible: j['centralDotVisible'] as bool? ?? true,
      );
}

class AstigmatismEyeResult {
  final EyeSide eye;
  final int? darkestClockHour; // 1..6 (line through hour h and h+6); null = all equal

  const AstigmatismEyeResult({required this.eye, required this.darkestClockHour});

  bool get suspected => darkestClockHour != null;

  /// Rule of 30: minus-cylinder axis ≈ smaller clock hour × 30.
  int? get estimatedAxis => darkestClockHour == null ? null : darkestClockHour! * 30;

  Map<String, dynamic> toJson() => {'eye': eye.code, 'hour': darkestClockHour};
  factory AstigmatismEyeResult.fromJson(Map<String, dynamic> j) =>
      AstigmatismEyeResult(eye: EyeSideX.fromCode(j['eye'] as String? ?? 'OD'), darkestClockHour: j['hour'] as int?);
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Stored record (generic envelope)
/// ═══════════════════════════════════════════════════════════════════════════
enum VisionRecordType {
  acuityDistance,
  acuityNear,
  refraction,
  phoneRefraction,
  amsler,
  astigmatism,
  contrast,
  colorVision,
  validationPair,
}

extension VisionRecordTypeX on VisionRecordType {
  String get code {
    switch (this) {
      case VisionRecordType.acuityDistance:
        return 'acuity_distance';
      case VisionRecordType.acuityNear:
        return 'acuity_near';
      case VisionRecordType.refraction:
        return 'refraction';
      case VisionRecordType.amsler:
        return 'amsler';
      case VisionRecordType.astigmatism:
        return 'astigmatism';
      case VisionRecordType.phoneRefraction:
        return 'phone_refraction';
      case VisionRecordType.contrast:
        return 'contrast';
      case VisionRecordType.colorVision:
        return 'color_vision';
      case VisionRecordType.validationPair:
        return 'validation_pair';
    }
  }

  String get ar {
    switch (this) {
      case VisionRecordType.acuityDistance:
        return 'حدة الإبصار البعيد';
      case VisionRecordType.acuityNear:
        return 'حدة الإبصار القريب';
      case VisionRecordType.refraction:
        return 'أرقام النظارة (EyeQue)';
      case VisionRecordType.amsler:
        return 'شبكة أمسلر';
      case VisionRecordType.astigmatism:
        return 'فحص الاستجماتيزم';
      case VisionRecordType.phoneRefraction:
        return 'أرقام النظارة (قياس بالهاتف)';
      case VisionRecordType.contrast:
        return 'حساسية التباين';
      case VisionRecordType.colorVision:
        return 'تمييز الألوان';
      case VisionRecordType.validationPair:
        return 'مقارنة مع لوحة مطبوعة';
    }
  }

  static VisionRecordType fromCode(String c) =>
      VisionRecordType.values.firstWhere((t) => t.code == c, orElse: () => VisionRecordType.acuityDistance);
}

class VisionRecord {
  final String id;
  final VisionRecordType type;
  final DateTime createdAt;
  final String? patientName;
  final String? patientId;
  final Map<String, dynamic> payload;

  const VisionRecord({
    required this.id,
    required this.type,
    required this.createdAt,
    required this.patientName,
    required this.payload,
    this.patientId,
  });
}


/// ═══════════════════════════════════════════════════════════════════════════
/// Contrast sensitivity (Pelli-Robson style, tumbling E, triplets per level)
/// ═══════════════════════════════════════════════════════════════════════════
class ContrastEyeResult {
  final EyeSide eye;
  final double logCS; // last level with ≥2/3 correct
  final double maxRenderableLogCS; // limit of this screen (8-bit quantisation)
  final List<LineScore> levels; // LineScore.logMAR holds the logCS value here
  const ContrastEyeResult({required this.eye, required this.logCS, required this.maxRenderableLogCS, required this.levels});

  bool get atScreenLimit => logCS >= maxRenderableLogCS - 1e-9;

  Map<String, dynamic> toJson() => {
        'eye': eye.code,
        'logCS': logCS,
        'max': maxRenderableLogCS,
        'levels': levels.map((l) => l.toJson()).toList(),
      };
  factory ContrastEyeResult.fromJson(Map<String, dynamic> j) => ContrastEyeResult(
        eye: EyeSideX.fromCode(j['eye'] as String? ?? 'OD'),
        logCS: (j['logCS'] as num?)?.toDouble() ?? 0,
        maxRenderableLogCS: (j['max'] as num?)?.toDouble() ?? 2.25,
        levels: ((j['levels'] as List?) ?? const [])
            .map((e) => LineScore.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Colour vision (app-generated pseudo-isochromatic plates — not Ishihara)
/// ═══════════════════════════════════════════════════════════════════════════
class ColorPlateAnswer {
  final String kind; // control | redgreen | tritan
  final int expected;
  final int? answer; // null = "no number"
  const ColorPlateAnswer(this.kind, this.expected, this.answer);
  bool get correct => answer == expected;
  Map<String, dynamic> toJson() => {'kind': kind, 'expected': expected, 'answer': answer};
  factory ColorPlateAnswer.fromJson(Map<String, dynamic> j) =>
      ColorPlateAnswer(j['kind'] as String? ?? 'redgreen', j['expected'] as int? ?? 0, j['answer'] as int?);
}

class ColorVisionResult {
  final List<ColorPlateAnswer> plates;
  const ColorVisionResult(this.plates);

  int _correct(String k) => plates.where((p) => p.kind == k && p.correct).length;
  int _total(String k) => plates.where((p) => p.kind == k).length;
  int get controlCorrect => _correct('control');
  int get controlTotal => _total('control');
  int get rgCorrect => _correct('redgreen');
  int get rgTotal => _total('redgreen');
  int get tritanCorrect => _correct('tritan');
  int get tritanTotal => _total('tritan');

  bool get invalid => controlTotal > 0 && controlCorrect < controlTotal; // could not read the demo plate
  bool get redGreenSuspected => !invalid && rgTotal > 0 && rgCorrect <= rgTotal - 2;
  bool get tritanSuspected => !invalid && tritanTotal > 0 && tritanCorrect <= tritanTotal - 2;

  Map<String, dynamic> toJson() => {'plates': plates.map((p) => p.toJson()).toList()};
  factory ColorVisionResult.fromJson(Map<String, dynamic> j) => ColorVisionResult(
        ((j['plates'] as List?) ?? const [])
            .map((e) => ColorPlateAnswer.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Phone refraction (far-point method with camera distance) — raw data per eye
/// ═══════════════════════════════════════════════════════════════════════════
class FarPointEye {
  final EyeSide eye;
  final int? dialHour; // darkest clock line (1..6) or null
  final List<double> farPointsA; // mm — meridian A (minus-cyl axis candidate)
  final List<double> farPointsB; // mm — perpendicular meridian (empty when no astigmatism)
  final bool reachLimitedA;
  final bool reachLimitedB;
  final int meridianADeg; // TABO degrees of meridian A
  final double spreadD; // repeatability (max-min) in dioptres

  const FarPointEye({
    required this.eye,
    required this.dialHour,
    required this.farPointsA,
    required this.farPointsB,
    required this.reachLimitedA,
    required this.reachLimitedB,
    required this.meridianADeg,
    required this.spreadD,
  });

  Map<String, dynamic> toJson() => {
        'eye': eye.code,
        'dialHour': dialHour,
        'farPointsA': farPointsA,
        'farPointsB': farPointsB,
        'reachLimitedA': reachLimitedA,
        'reachLimitedB': reachLimitedB,
        'meridianADeg': meridianADeg,
        'spreadD': spreadD,
      };
}

/// One comparison between the app and a printed reference chart.
class ValidationPair {
  final String participant;
  final EyeSide eye;
  final double appLogMAR;
  final double chartLogMAR;
  const ValidationPair(this.participant, this.eye, this.appLogMAR, this.chartLogMAR);

  double get diff => appLogMAR - chartLogMAR;

  Map<String, dynamic> toJson() => {'participant': participant, 'eye': eye.code, 'app': appLogMAR, 'chart': chartLogMAR};
  factory ValidationPair.fromJson(Map<String, dynamic> j) => ValidationPair(
        j['participant'] as String? ?? '',
        EyeSideX.fromCode(j['eye'] as String? ?? 'OD'),
        (j['app'] as num?)?.toDouble() ?? 0,
        (j['chart'] as num?)?.toDouble() ?? 0,
      );
}
