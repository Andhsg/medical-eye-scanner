import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../models/vision_models.dart';
import '../services/distance_service.dart';
import '../services/screen_profile_service.dart';
import '../services/test_environment.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_math.dart';
import '../services/vision_report_service.dart';
import '../services/vision_repository.dart';
import '../services/voice_guide.dart';
import '../widgets/clock_dial.dart';
import '../widgets/distance_hud.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';
import 'eyeque_screen.dart';

enum _RStage { intro, eyeIntro, dial, measure, nearIntro, near, result }

/// ═══════════════════════════════════════════════════════════════════════════
/// أرقام النظارة بالهاتف — far-point refraction with camera distance.
///  per eye: clock dial (axis) → far point along 1 or 2 meridians (3 readings
///  each, more if inconsistent) → SPH / CYL / AXIS at the spectacle plane.
///  then (age ≥ 38): binocular near point → reading ADD.
/// ═══════════════════════════════════════════════════════════════════════════
class PhoneRefractionScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  final int? age;
  const PhoneRefractionScreen({super.key, this.patientName, this.patientId, this.age});

  @override
  State<PhoneRefractionScreen> createState() => _PhoneRefractionScreenState();
}

class _PhoneRefractionScreenState extends State<PhoneRefractionScreen> {
  static const int _minReadings = 3;
  static const int _maxReadings = 5;
  static const double _maxConsistentSpreadD = 0.50;

  ScreenProfile? _p;
  final _dist = DistanceService();
  StreamSubscription<DistanceReading>? _sub;
  DistanceReading? _reading;
  final List<double> _recent = []; // last smoothed distances (~0.7 s)
  bool _camOk = false;
  bool _camTried = false;

  late final TextEditingController _ageCtrl = TextEditingController(text: widget.age?.toString() ?? '');
  bool _wearsGlassesForNear = false;

  _RStage _stage = _RStage.intro;
  final List<EyeSide> _eyes = const [EyeSide.right, EyeSide.left];
  int _eyeIdx = 0;
  int? _hour; // dial answer for the current eye
  int _meridianIdx = 0; // 0 = A, 1 = B
  final List<double> _a = [];
  final List<double> _b = [];
  bool _reachA = false;
  bool _reachB = false;
  int _reachHits = 0; // "no blur up to arm's length" presses for the current meridian
  double? _reachDist; // distance at the confirmed "no blur" press
  final List<VisionRecommendation> _notes = [];
  bool _nearBeyondReach = false;
  final Map<EyeSide, FarPointEye> _raw = {};
  final Map<EyeSide, RefractionEye> _rx = {};
  final List<double> _near = [];
  double? _add;
  double? _amplitude;
  String? _msg;
  RefractionRecord? _record;

  EyeSide get _eye => _eyes[_eyeIdx];
  int get _meridianA => _hour == null ? 180 : RefractionMath.axisFromHour(_hour!);
  bool get _astig => _hour != null;
  int? get _age => int.tryParse(_ageCtrl.text.trim());

  @override
  void initState() {
    super.initState();
    VisionTestEnvironment.enter();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ScreenProfileService.instance.load(context);
      if (mounted) setState(() => _p = p);
    });
    _startCam();
  }

  Future<void> _startCam() async {
    final ok = await _dist.start();
    if (!mounted) return;
    setState(() {
      _camOk = ok;
      _camTried = true;
    });
    if (ok) {
      _sub = _dist.readings.listen((r) {
        if (!mounted) return;
        if (r.faceFound && r.distanceMm != null) {
          _recent.add(r.distanceMm!);
          if (_recent.length > 5) _recent.removeAt(0);
        } else {
          _recent.clear();
        }
        setState(() => _reading = r);
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _dist.dispose();
    _ageCtrl.dispose();
    VoiceGuide.instance.stop();
    VisionTestEnvironment.exit();
    super.dispose();
  }

  void _say(String t) => VoiceGuide.instance.say(t, minGap: const Duration(seconds: 2));

  // ─────────────────────────── flow ───────────────────────────

  void _startEye() {
    setState(() {
      _hour = null;
      _meridianIdx = 0;
      _a.clear();
      _b.clear();
      _reachA = false;
      _reachB = false;
      _reachHits = 0;
      _reachDist = null;
      _msg = null;
      _stage = _RStage.eyeIntro;
    });
    _say('${_eye.ar}. غطِّ العين ${_eye == EyeSide.right ? 'اليسرى' : 'اليمنى'} وانزع النظارة.');
  }

  void _dialAnswer(int? hour) {
    setState(() {
      _hour = hour;
      _stage = _RStage.measure;
      _meridianIdx = 0;
    });
    _say('قرّب الهاتف حتى تكون الخطوط واضحة، ثم أبعده ببطء، واضغط عند أول تشوش.');
  }

  double? _currentDistance() {
    if (_recent.length < 3) return null;
    return RefractionMath.median(_recent);
  }

  List<double> get _currentList => _meridianIdx == 0 ? _a : _b;

  void _recordBlur({bool reachLimit = false}) {
    if (reachLimit) {
      // needs two confirmations; such presses are not far-point readings
      HapticFeedback.mediumImpact();
      _reachHits++;
      final dNow = _currentDistance();
      if (dNow != null) _reachDist = math.max(_reachDist ?? 0, dNow);
      if (_reachHits >= 2) {
        if (_meridianIdx == 0) {
          _reachA = true;
        } else {
          _reachB = true;
        }
        setState(() => _msg = null);
        _nextMeridianOrEye();
      } else {
        setState(() => _msg = 'للتأكيد: قرّب الهاتف ثم أبعده ببطء حتى نهاية ذراعك مرة أخرى.');
        _say('للتأكيد، أعد الإبعاد حتى نهاية ذراعك.');
      }
      return;
    }
    final d = _currentDistance();
    if (d == null) {
      setState(() => _msg = 'لا تظهر عيناك للكاميرا — انظر مباشرة إلى الشاشة');
      return;
    }
    if (d < 90 || d > 1500) {
      setState(() => _msg = 'القراءة خارج المدى (${DistanceHud.fmt(d)}). أعد المحاولة ببطء.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _msg = null;
      _currentList.add(d);
    });
    final list = _currentList;
    final spread = RefractionMath.spreadD(list);
    final enough = list.length >= _minReadings && (spread <= _maxConsistentSpreadD || list.length >= _maxReadings);
    if (!enough) {
      _say(list.length < _minReadings ? 'جيد. أعد التقريب ثم الإبعاد مرة أخرى.' : 'القراءات متباعدة. قراءة إضافية من فضلك.');
      return;
    }
    _nextMeridianOrEye();
  }

  void _nextMeridianOrEye() {
    if (_astig && _meridianIdx == 0) {
      setState(() {
        _meridianIdx = 1;
        _reachHits = 0;
      });
      _say('الآن الخطوط بالاتجاه الآخر. نفس الطريقة.');
      return;
    }
    // compute this eye. A reach-limited meridian (no blur up to arm's length)
    // means little or no myopia in it → reported as 0.00 with an explanatory note.
    final pA = _reachA ? 0.0 : RefractionMath.powerFromFarPoint(RefractionMath.median(_a));
    double? pB;
    if (_astig) pB = _reachB ? 0.0 : RefractionMath.powerFromFarPoint(RefractionMath.median(_b));
    final rx = RefractionMath.combine(powerA: pA, powerB: pB, meridianA: _meridianA);
    if ((_reachA || _reachB) && _reachDist != null) {
      final bound = RefractionMath.powerFromFarPoint(_reachDist!);
      final oneOnly = _astig && !(_reachA && _reachB);
      _notes.add(VisionRecommendation(
        '${_eye.ar}: خارج مدى الذراع',
        'لم تتشوش الخطوط حتى ${DistanceHud.fmt(_reachDist!)}، أي أن قصر النظر ${oneOnly ? 'في أحد الاتجاهين' : ''} '
            'بين 0.00 و ${bound.toStringAsFixed(2)} ديوبتر وسُجّل 0.00.'
            '${oneOnly ? ' لذلك قد تكون قيمة CYL أكبر من الحقيقة بما يصل إلى ${(-bound).toStringAsFixed(2)}.' : ''}',
        VisionSeverity.watch,
      ));
    }
    _rx[_eye] = rx;
    _raw[_eye] = FarPointEye(
      eye: _eye,
      dialHour: _hour,
      farPointsA: List<double>.from(_a),
      farPointsB: List<double>.from(_b),
      reachLimitedA: _reachA,
      reachLimitedB: _reachB,
      meridianADeg: _meridianA,
      spreadD: math.max(RefractionMath.spreadD(_a), RefractionMath.spreadD(_b)),
    );
    if (_eyeIdx < _eyes.length - 1) {
      _eyeIdx++;
      _startEye();
      return;
    }
    final a = _age;
    if (a != null && a >= 38) {
      setState(() => _stage = _RStage.nearIntro);
      _say('قياس إضافة القراءة. بالعينين معاً.');
    } else {
      _finish();
    }
  }

  void _recordNear() {
    final d = _currentDistance();
    if (d == null || d < 70 || d > 1200) {
      setState(() => _msg = d == null ? 'لا تظهر عيناك للكاميرا' : 'القراءة خارج المدى');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _msg = null;
      _near.add(d);
    });
    if (_near.length < _minReadings) {
      _say('جيد. أبعد الهاتف ثم قرّبه مرة أخرى.');
      return;
    }
    final np = RefractionMath.median(_near);
    double k = 0;
    if (!_wearsGlassesForNear && _rx.isNotEmpty) {
      k = _rx.values.map((e) => e.sphericalEquivalent).reduce((x, y) => x + y) / _rx.length;
    }
    _amplitude = RefractionMath.amplitude(np, k: k);
    _add = RefractionMath.addFor40cm(_amplitude!);
    _finish();
  }

  /// Near target blurred even at arm's length → amplitude too small to measure.
  void _nearNeverClear() {
    HapticFeedback.mediumImpact();
    final a = _age ?? 60;
    _nearBeyondReach = true;
    _amplitude = null;
    _add = RefractionMath.addForAge(a) ?? 1.00;
    _finish();
  }

  Future<void> _finish() async {
    final right = _rx[EyeSide.right]!;
    final left = _rx[EyeSide.left]!;
    final r = RefractionEye(sph: right.sph, cyl: right.cyl, axis: right.axis, add: _add);
    final l = RefractionEye(sph: left.sph, cyl: left.cyl, axis: left.axis, add: _add);

    EyeAcuityResult? accR;
    EyeAcuityResult? accL;
    var withCorr = true;
    try {
      final last = await VisionRepository.instance
          .latest(VisionRecordType.acuityDistance, patient: widget.patientName, patientId: widget.patientId);
      if (last != null) {
        final s = AcuitySession.fromJson(last.payload);
        accR = s.eye(EyeSide.right);
        accL = s.eye(EyeSide.left);
        withCorr = s.withCorrection;
      }
    } catch (_) {}

    final recs = VisionInterpreter.forPhoneRefraction(r, l,
        raw: _raw.values.toList(), recentRight: accR, recentLeft: accL, recentWithCorrection: withCorr)
      ..addAll(_notes);
    if (_nearBeyondReach && _age != null) {
      recs.add(VisionRecommendation(
        _add == null ? 'لا تحتاج إضافة قراءة' : 'إضافة القراءة المقترحة ADD +${_add!.toStringAsFixed(2)}',
        'الخطوط غير واضحة حتى بأبعد مسافة للذراع، فاستُخدمت القيمة المعتادة لعمرك (${_age!} سنة).',
        VisionSeverity.watch,
      ));
    } else if (_amplitude != null && _age != null) {
      final exp = RefractionMath.expectedMinAmplitude(_age!);
      recs.add(VisionRecommendation(
        _add == null ? 'لا تحتاج إضافة قراءة' : 'إضافة القراءة المقترحة ADD +${_add!.toStringAsFixed(2)}',
        'مدى التكيّف المقاس ${_amplitude!.toStringAsFixed(1)} ديوبتر (المتوقع لعمرك ≥ ${exp.toStringAsFixed(1)}) — نقطة القرب ${DistanceHud.fmt(RefractionMath.median(_near))}.',
        _add == null ? VisionSeverity.normal : VisionSeverity.watch,
      ));
    }
    final record = RefractionRecord(
      right: r,
      left: l,
      pdMm: null,
      source: 'phone_farpoint',
      testsCount: _minReadings,
      testDate: DateTime.now(),
      patientName: widget.patientName,
      recommendations: recs,
    );
    try {
      final payload = record.toJson()
        ..['raw'] = _raw.values.map((e) => e.toJson()).toList()
        ..['nearPointMm'] = _near.isEmpty ? null : RefractionMath.median(_near)
        ..['amplitudeD'] = _amplitude
        ..['age'] = _age;
      await VisionRepository.instance.save(VisionRecordType.phoneRefraction, payload,
          patientName: widget.patientName, patientId: widget.patientId);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _record = record;
      _stage = _RStage.result;
    });
    _say('انتهى القياس.');
  }

  Future<void> _pdf() async {
    final r = _record;
    if (r == null) return;
    final bytes = await VisionReportService.buildRefraction(r);
    await VisionReportService.share(bytes, 'phone_refraction_${DateFormat('yyyyMMdd').format(r.testDate)}.pdf');
  }

  // ─────────────────────────── UI ───────────────────────────

  @override
  Widget build(BuildContext context) {
    switch (_stage) {
      case _RStage.intro:
        return _introView();
      case _RStage.result:
        return _resultView();
      default:
        return _whiteView();
    }
  }

  Widget _introView() {
    return VScaffold(
      title: 'أرقام النظارة بالهاتف',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const InstructionScene(kind: SceneKind.farPoint),
        const SizedBox(height: 14),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('كيف يعمل؟', style: vText(16, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              'العين القصيرة النظر ترى بوضوح حتى مسافة معيّنة فقط (نقطة البعد). تُبعد الهاتف ببطء حتى تبدأ الخطوط بالتشوش، '
              'والكاميرا الأمامية تقيس تلك المسافة بدقة، فنحسب منها قوة العدسة. خطوط باتجاهين تكشف الاستجماتيزم ومحوره، '
              'ونقطة القرب تعطي إضافة القراءة لمن تجاوز 38 سنة.',
              style: vText(13.5, height: 1.65),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        VCard(
          borderColor: VColors.amber.withOpacity(0.4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مناسب لـ', style: vText(14.5, weight: FontWeight.w700)),
            _li('قصر النظر حتى نحو −7 ديوبتر، والاستجماتيزم ومحوره.'),
            _li('إضافة القراءة (ADD) لعمر 38 سنة فأكثر.'),
            const SizedBox(height: 6),
            Text('غير مناسب / محدود', style: vText(14.5, weight: FontWeight.w700)),
            _li('طول النظر (لا يظهر بهذه الطريقة).'),
            _li('وجود مرض في العين أو كسل عين شديد.'),
            _li('الأطفال دون 12 سنة (التكيّف القوي يغيّر النتيجة).'),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _ageCtrl,
              keyboardType: TextInputType.number,
              style: vText(14),
              decoration: InputDecoration(
                labelText: 'العمر (لحساب إضافة القراءة)',
                labelStyle: vText(12.5, color: VColors.muted),
                filled: true,
                fillColor: VColors.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        if (_camTried && !_camOk)
          VCard(
            borderColor: VColors.red,
            child: Text('هذا القياس يحتاج الكاميرا الأمامية لقياس المسافة، وتعذّر تشغيلها.', style: vText(13, color: VColors.red)),
          ),
        const SizedBox(height: 12),
        VPrimaryButton(
          label: 'ابدأ القياس',
          icon: Icons.play_arrow_rounded,
          onPressed: (_camOk && _p != null) ? _startEye : null,
        ),
        const SizedBox(height: 10),
        VSecondaryButton(
          label: 'لدي نتائج من جهاز EyeQue',
          icon: Icons.blur_on_rounded,
          color: VColors.purple,
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => EyeQueScreen(patientName: widget.patientName, patientId: widget.patientId)),
          ),
        ),
        const VDisclaimer(text: 'قياس تقديري (نحو ±0.50 ديوبتر) وليس وصفة نظارة. أكّد الأرقام عند أخصائي البصريات قبل طلب النظارة.'),
      ]),
    );
  }

  Widget _li(String t) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.circle, size: 7, color: VColors.amber),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: vText(13, height: 1.5))),
        ]),
      );

  Widget _whiteView() {
    return PopScope(
      canPop: false,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                child: Row(children: [
                  IconButton(
                    onPressed: () async {
                      final ok = await vConfirm(context, 'إنهاء القياس؟', 'لن تُحفظ القراءات.', ok: 'إنهاء');
                      if (ok && mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.close_rounded, color: Colors.black54),
                  ),
                  Expanded(
                    child: Text(
                      _stage == _RStage.near || _stage == _RStage.nearIntro ? 'إضافة القراءة — العينان' : _eye.ar,
                      style: vText(15, color: Colors.black87, weight: FontWeight.w700),
                    ),
                  ),
                  _distanceChip(),
                ]),
              ),
              Expanded(child: _stageBody()),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _distanceChip() {
    final d = _currentDistance();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFE3F2FD), borderRadius: BorderRadius.circular(20)),
      child: Text(d == null ? 'ابحث عن العينين…' : DistanceHud.fmt(d),
          style: vText(15, color: const Color(0xFF0D47A1), weight: FontWeight.w800)),
    );
  }

  Widget _stageBody() {
    switch (_stage) {
      case _RStage.eyeIntro:
        return _eyeIntro();
      case _RStage.dial:
        return _dialStage();
      case _RStage.measure:
        return _measureStage();
      case _RStage.nearIntro:
        return _nearIntro();
      case _RStage.near:
        return _nearStage();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _eyeIntro() {
    return ListView(padding: const EdgeInsets.all(20), children: [
      InstructionScene(kind: SceneKind.coverEye, coverLeft: _eye == EyeSide.right, height: 200),
      const SizedBox(height: 14),
      Text('${_eye.ar} (${_eye.code})', textAlign: TextAlign.center, style: vText(24, color: Colors.black, weight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text('انزع النظارة أو العدسات، وغطِّ العين ${_eye == EyeSide.right ? 'اليسرى' : 'اليمنى'} بالكف.',
          textAlign: TextAlign.center, style: vText(16, color: Colors.black87, height: 1.6)),
      const SizedBox(height: 24),
      VPrimaryButton(label: 'التالي: دائرة الساعة', icon: Icons.arrow_back_rounded, onPressed: () => setState(() => _stage = _RStage.dial)),
    ]);
  }

  Widget _dialStage() {
    final p = _p!;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final size = math.min(55 * p.pxPerMm / dpr, MediaQuery.of(context).size.width * 0.8);
    return Column(children: [
      Text('أبعد الهاتف قدر ذراعك. هل يبدو خط أغمق أو أوضح من البقية؟',
          textAlign: TextAlign.center, style: vText(15.5, color: Colors.black87, weight: FontWeight.w600)),
      Expanded(child: Center(child: CustomPaint(size: Size(size, size), painter: ClockDialPainter()))),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          for (var h = 1; h <= 6; h++)
            OutlinedButton(
              onPressed: () => _dialAnswer(h),
              style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFF0066FF))),
              child: Text('$h – ${h + 6}', style: vText(15, color: const Color(0xFF0066FF), weight: FontWeight.w700)),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(14),
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2E7D32),
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () => _dialAnswer(null),
          child: Text('كل الخطوط بنفس الوضوح', style: vText(15, color: Colors.white, weight: FontWeight.w700)),
        ),
      ),
    ]);
  }

  /// Screen orientation (deg, CCW, patient view) of the lines for the current meridian.
  double? get _lineOrientation {
    if (!_astig) return null; // rings
    final darkest = ((90 - 30 * _hour!) % 180 + 180) % 180; // orientation of the darkest line
    return (_meridianIdx == 0 ? darkest : darkest + 90).toDouble();
  }

  Widget _measureStage() {
    final p = _p!;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final d = _currentDistance() ?? 350;
    final strokeLogical = RefractionMath.gratingStrokeMm(d, p.pxPerMm) * p.pxPerMm / dpr;
    final disc = math.min(42 * p.pxPerMm / dpr, MediaQuery.of(context).size.width * 0.7);
    final list = _currentList;
    final total = _astig ? 2 : 1;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'الاتجاه ${_meridianIdx + 1} من $total — القراءة ${list.length + 1}',
          style: vText(14, color: Colors.black54),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Text('قرّب الهاتف حتى تتضح الخطوط، ثم أبعده ببطء واضغط عند أول تشوش',
            textAlign: TextAlign.center, style: vText(16, color: Colors.black87, weight: FontWeight.w700)),
      ),
      Expanded(
        child: Center(
          child: CustomPaint(
            size: Size(disc, disc),
            painter: GratingPainter(strokeLogical: strokeLogical, orientationDeg: _lineOrientation),
          ),
        ),
      ),
      if (list.isNotEmpty)
        Wrap(
          spacing: 6,
          children: list
              .map((v) => Chip(
                    label: Text('${DistanceHud.fmt(v)} · ${RefractionMath.powerFromFarPoint(v).toStringAsFixed(2)}D',
                        style: vText(12, color: Colors.black87)),
                    backgroundColor: const Color(0xFFF1F4F8),
                  ))
              .toList(),
        ),
      if (_msg != null) Padding(padding: const EdgeInsets.all(6), child: Text(_msg!, style: vText(13, color: Colors.red))),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: SizedBox(
          height: 64,
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF6C00),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: () => _recordBlur(),
            icon: const Icon(Icons.blur_on_rounded, color: Colors.white, size: 28),
            label: Text('بدأ يتشوش', style: vText(20, color: Colors.white, weight: FontWeight.w800)),
          ),
        ),
      ),
      TextButton(
        onPressed: () => _recordBlur(reachLimit: true),
        child: Text('لم يتشوش حتى نهاية ذراعي', style: vText(13.5, color: Colors.black54)),
      ),
      const SizedBox(height: 6),
    ]);
  }

  Widget _nearIntro() {
    return ListView(padding: const EdgeInsets.all(20), children: [
      const InstructionScene(kind: SceneKind.nearPoint, height: 200),
      const SizedBox(height: 14),
      Text('إضافة القراءة (ADD)', textAlign: TextAlign.center, style: vText(24, color: Colors.black, weight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text('بالعينين معاً. ابدأ والهاتف بعيد قليلاً (50 سم)، ثم قرّبه ببطء واضغط عندما تبدأ الخطوط بالتشوش.',
          textAlign: TextAlign.center, style: vText(16, color: Colors.black87, height: 1.6)),
      CheckboxListTile(
        value: _wearsGlassesForNear,
        onChanged: (v) => setState(() => _wearsGlassesForNear = v ?? false),
        title: Text('ألبس نظارتي البعيدة الآن', style: vText(14, color: Colors.black87)),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      const SizedBox(height: 12),
      VPrimaryButton(label: 'ابدأ', icon: Icons.play_arrow_rounded, onPressed: () => setState(() => _stage = _RStage.near)),
      TextButton(onPressed: _finish, child: Text('تخطي', style: vText(14, color: Colors.black54))),
    ]);
  }

  Widget _nearStage() {
    final p = _p!;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final d = _currentDistance() ?? 300;
    final strokeLogical = RefractionMath.gratingStrokeMm(d, p.pxPerMm) * p.pxPerMm / dpr;
    final disc = math.min(36 * p.pxPerMm / dpr, MediaQuery.of(context).size.width * 0.6);
    return Column(children: [
      Text('القراءة ${_near.length + 1} من $_minReadings', style: vText(14, color: Colors.black54)),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Text('قرّب الهاتف ببطء واضغط عند أول تشوش',
            textAlign: TextAlign.center, style: vText(16, color: Colors.black87, weight: FontWeight.w700)),
      ),
      Expanded(
        child: Center(
          child: CustomPaint(size: Size(disc, disc), painter: GratingPainter(strokeLogical: strokeLogical)),
        ),
      ),
      if (_msg != null) Text(_msg!, style: vText(13, color: Colors.red)),
      Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 64,
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF6C00),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: _recordNear,
            child: Text('بدأ يتشوش', style: vText(20, color: Colors.white, weight: FontWeight.w800)),
          ),
        ),
      ),
      TextButton(
        onPressed: _nearNeverClear,
        child: Text('الخطوط غير واضحة حتى بأبعد مسافة', style: vText(13.5, color: Colors.black54)),
      ),
      const SizedBox(height: 6),
    ]);
  }

  Widget _resultView() {
    final r = _record!;
    String f(double v) => (v > 0 ? '+' : '') + v.toStringAsFixed(2);
    TableRow row(List<String> c, {bool h = false}) => TableRow(
          children: c
              .map((t) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(t,
                        textAlign: TextAlign.center,
                        style: vText(h ? 12 : 16, color: h ? VColors.muted : VColors.text, weight: h ? FontWeight.w600 : FontWeight.w800)),
                  ))
              .toList(),
        );
    return VScaffold(
      title: 'أرقام النظارة — النتيجة',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Icon(Icons.cloud_done_rounded, color: VColors.green, size: 18),
          const SizedBox(width: 6),
          Text('تم الحفظ في السجل', style: vText(12.5, color: VColors.green)),
        ]),
        const SizedBox(height: 10),
        VCard(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Table(children: [
              row(['', 'SPH', 'CYL', 'AXIS', 'ADD'], h: true),
              row(['OD', f(r.right.sph), r.right.cyl == 0 ? 'DS' : f(r.right.cyl), r.right.cyl == 0 ? '—' : '${r.right.axis}°',
                  r.right.add == null ? '—' : f(r.right.add!)]),
              row(['OS', f(r.left.sph), r.left.cyl == 0 ? 'DS' : f(r.left.cyl), r.left.cyl == 0 ? '—' : '${r.left.axis}°',
                  r.left.add == null ? '—' : f(r.left.add!)]),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Text('قوة مستوى النظارة (12 ملم) · طريقة نقطة البعد بالكاميرا', style: vText(12, color: VColors.muted)),
        const SizedBox(height: 14),
        const VSectionTitle('التفسير'),
        ...r.recommendations.map((x) => VRecommendationTile(x)),
        const SizedBox(height: 10),
        VPrimaryButton(label: 'مشاركة تقرير PDF', icon: Icons.picture_as_pdf_rounded, onPressed: _pdf),
        const SizedBox(height: 10),
        VSecondaryButton(label: 'تم', icon: Icons.check_rounded, onPressed: () => Navigator.pop(context)),
        const VDisclaimer(),
      ]),
    );
  }
}
