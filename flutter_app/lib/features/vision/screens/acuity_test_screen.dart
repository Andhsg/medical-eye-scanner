import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vision_models.dart';
import '../services/acuity_engine.dart';
import '../services/distance_service.dart';
import '../services/head_gesture.dart';
import '../services/test_environment.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_repository.dart';
import '../services/voice_guide.dart';
import '../widgets/distance_hud.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/tumbling_e.dart';
import '../widgets/vision_ui.dart';
import 'acuity_result_screen.dart';
import 'acuity_setup_screen.dart';

enum _Stage { gestureCalibration, instructions, testing, pinholeOffer, pinholeTesting, saving }

enum _CalStep { neutral, right, up, done }

/// ═══════════════════════════════════════════════════════════════════════════
/// The chart: white background, black optotype at exact angular size, live
/// distance compensation, answers by swipe / arrows / letters / head gestures,
/// spoken guidance, per-eye flow + pinhole.
/// ═══════════════════════════════════════════════════════════════════════════
class AcuityTestScreen extends StatefulWidget {
  final AcuityTestConfig config;
  const AcuityTestScreen({super.key, required this.config});

  @override
  State<AcuityTestScreen> createState() => _AcuityTestScreenState();
}

class _AcuityTestScreenState extends State<AcuityTestScreen> {
  static const double _tolerance = 0.15;

  late final List<double> _levels;
  late final DistanceService _dist;
  StreamSubscription<DistanceReading>? _sub;
  DistanceReading? _reading;
  bool _live = false;
  bool _cameraTried = false;
  DateTime? _problemSince;
  String? _lastSpokenProblem;

  // gestures
  final HeadGestureRecognizer _gest = HeadGestureRecognizer();
  _CalStep _cal = _CalStep.neutral;
  DateTime? _calSince;
  EOrientation? _gestureFlash;

  _Stage _stage = _Stage.instructions;
  int _eyeIndex = 0;
  AcuityEngine? _engine;
  bool _blank = false;
  DateTime _eyeStart = DateTime.now();
  final List<double> _distSamples = [];

  final Map<EyeSide, EyeAcuityResult> _results = {};
  final List<EyeSide> _pinholeQueue = [];
  EyeSide? _pinholeEye;

  AcuityTestConfig get cfg => widget.config;
  EyeSide get _eye => _pinholeEye ?? cfg.eyes[_eyeIndex];
  bool get _gestureMode => cfg.responseMode == ResponseMode.headGesture;
  bool get _hotv => cfg.optotype == OptotypeType.hotv;

  @override
  void initState() {
    super.initState();
    _levels = cfg.profile.levelsAt(cfg.distanceMm);
    _dist = DistanceService(classification: _gestureMode);
    if (_gestureMode) _stage = _Stage.gestureCalibration;
    VisionTestEnvironment.enter();
    if (cfg.liveDistance) _startCamera();
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakStage());
  }

  Future<void> _startCamera() async {
    final ok = await _dist.start();
    if (!mounted) return;
    setState(() {
      _cameraTried = true;
      _live = ok;
    });
    if (ok) {
      _sub = _dist.readings.listen(_onReading);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذّر تشغيل الكاميرا — سيُستخدم وضع المسافة الثابتة', style: vText(13)),
      ));
      if (_gestureMode) {
        // gestures impossible without the camera → fall back to helper mode
        setState(() => _stage = _Stage.instructions);
      }
    }
  }

  void _onReading(DistanceReading r) {
    if (!mounted) return;
    setState(() => _reading = r);
    final testing = _stage == _Stage.testing || _stage == _Stage.pinholeTesting;
    if (testing && r.distanceMm != null && r.faceFound) _distSamples.add(r.distanceMm!);

    if (_stage == _Stage.gestureCalibration) _calibrationStep(r);
    if (testing && _gestureMode && !_guardActive) {
      final g = _gest.feed(r);
      if (g != null) {
        setState(() => _gestureFlash = g.orientation);
        Future.delayed(const Duration(milliseconds: 450), () {
          if (mounted) setState(() => _gestureFlash = null);
        });
        _answer(g.orientation);
      }
    }
    // spoken distance guidance (throttled)
    if (testing && _live) {
      final p = DistanceGuardOverlay.problem(r, cfg.distanceMm, _tolerance, checkYaw: !_gestureMode);
      if (p != null && p != _lastSpokenProblem && _guardActive) {
        _lastSpokenProblem = p;
        _say(p.split('—').first.trim());
      }
      if (p == null) _lastSpokenProblem = null;
    }
  }

  void _say(String t) {
    if (cfg.voice) VoiceGuide.instance.say(t);
  }

  void _speakStage() {
    switch (_stage) {
      case _Stage.gestureCalibration:
        _say('معايرة حركات الرأس. انظر مستقيماً إلى الشاشة.');
        break;
      case _Stage.instructions:
        if (cfg.mode == AcuityMode.near) {
          _say('فحص الإبصار القريب. أمسك الهاتف على مسافة القراءة، واسحب في اتجاه أذرع الحرف.');
        } else {
          final cover = _eye == EyeSide.right ? 'اليسرى' : 'اليمنى';
          _say('فحص ${_eye.ar}. غطِّ العين $cover بكفك دون ضغط. ثم اضغط ابدأ.');
        }
        break;
      case _Stage.pinholeOffer:
        _say('اختبار الثقب. انظر إلى الشاشة من ثقب صغير في ورقة.');
        break;
      default:
        break;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _dist.dispose();
    VoiceGuide.instance.stop();
    VisionTestEnvironment.exit();
    super.dispose();
  }

  // ─────────────────────────── gesture calibration ───────────────────────────

  void _calibrationStep(DistanceReading r) {
    if (!r.faceFound) {
      _calSince = null;
      return;
    }
    final now = DateTime.now();
    switch (_cal) {
      case _CalStep.neutral:
        if (r.yawDeg.abs() < 12 && r.pitchDeg.abs() < 12) {
          _calSince ??= now;
          if (now.difference(_calSince!).inMilliseconds > 1200) {
            _gest.setNeutral(r);
            _calSince = null;
            setState(() => _cal = _CalStep.right);
            _say('الآن أدر رأسك إلى اليمين.');
          }
        } else {
          _calSince = null;
        }
        break;
      case _CalStep.right:
        final dy = (r.yawDeg - _gest.neutralYaw).abs();
        if (dy > 14) {
          _calSince ??= now;
          if (now.difference(_calSince!).inMilliseconds > 500) {
            _gest.learnRight(r);
            _calSince = null;
            setState(() => _cal = _CalStep.up);
            _say('ممتاز. عُد للوسط، ثم ارفع رأسك للأعلى.');
          }
        } else {
          _calSince = null;
        }
        break;
      case _CalStep.up:
        final dp = (r.pitchDeg - _gest.neutralPitch).abs();
        if (dp > 9 && (r.yawDeg - _gest.neutralYaw).abs() < 14) {
          _calSince ??= now;
          if (now.difference(_calSince!).inMilliseconds > 500) {
            _gest.learnUp(r);
            _calSince = null;
            setState(() => _cal = _CalStep.done);
            _say('تمت المعايرة.');
          }
        } else {
          _calSince = null;
        }
        break;
      case _CalStep.done:
        break;
    }
  }


  // ─────────────────────────── geometry ───────────────────────────

  double get _usedDistanceMm {
    final r = _reading;
    if (_live && r != null && r.faceFound && r.distanceMm != null) {
      return r.distanceMm!.clamp(cfg.distanceMm * (1 - _tolerance), cfg.distanceMm * (1 + _tolerance)).toDouble();
    }
    return cfg.distanceMm;
  }

  double _logicalSize(double logMAR, double dpr, double maxLogical) {
    final mm = AcuityMath.optotypeHeightMm(logMAR, _usedDistanceMm);
    final logical = mm * cfg.profile.pxPerMm / dpr;
    return math.min(logical, maxLogical);
  }

  bool get _guardActive {
    if (!_live) return false;
    final problem = DistanceGuardOverlay.problem(_reading, cfg.distanceMm, _tolerance, checkYaw: !_gestureMode);
    if (problem == null) {
      _problemSince = null;
      return false;
    }
    _problemSince ??= DateTime.now();
    return DateTime.now().difference(_problemSince!).inMilliseconds > 700;
  }

  // ─────────────────────────── flow ───────────────────────────

  void _beginEye() {
    setState(() {
      _engine = AcuityEngine(availableLevels: _levels, startNear: cfg.mode == AcuityMode.near ? 0.4 : 0.5);
      _stage = _Stage.testing;
      _eyeStart = DateTime.now();
      _distSamples.clear();
    });
  }

  void _beginPinhole() {
    final base = _results[_pinholeEye!]!;
    final start = base.offChart ? _levels.first : math.min(_levels.first, (base.logMAR! * 10).round() / 10 + 0.1);
    setState(() {
      _engine = AcuityEngine.linesFrom(availableLevels: _levels, startLevel: start);
      _stage = _Stage.pinholeTesting;
      _eyeStart = DateTime.now();
      _distSamples.clear();
    });
  }

  Future<void> _answer(EOrientation? o) async {
    final e = _engine;
    if (e == null || _blank || _guardActive) return;
    HapticFeedback.selectionClick();
    e.respond(o);
    if (e.isDone) {
      _finishCurrent();
      return;
    }
    setState(() => _blank = true);
    await Future.delayed(Duration(milliseconds: _gestureMode ? 600 : 220));
    if (mounted) setState(() => _blank = false);
  }

  double? _meanDistance() {
    if (!_live || _distSamples.isEmpty) return null;
    final s = List<double>.from(_distSamples)..sort();
    return s[s.length ~/ 2];
  }

  void _finishCurrent() {
    final e = _engine!;
    final secs = DateTime.now().difference(_eyeStart).inSeconds;
    if (_stage == _Stage.pinholeTesting) {
      final eye = _pinholeEye!;
      _results[eye] = _results[eye]!.withPinhole(e.resultLogMAR, e.offChart);
      _nextPinholeOrFinish();
      return;
    }
    _results[_eye] = EyeAcuityResult(
      eye: _eye,
      logMAR: e.resultLogMAR,
      offChart: e.offChart,
      floorReached: e.floorReached,
      topLevel: e.topLevel,
      floorLevel: e.floorLevel,
      lines: List<LineScore>.from(e.lines),
      trials: e.trials,
      durationSec: secs,
      meanDistanceMm: _meanDistance(),
    );
    if (_eyeIndex < cfg.eyes.length - 1) {
      setState(() {
        _eyeIndex++;
        _engine = null;
        _stage = _Stage.instructions;
      });
      _speakStage();
      return;
    }
    if (cfg.mode == AcuityMode.distance) {
      _pinholeQueue
        ..clear()
        ..addAll(_results.values
            .where((r) => r.effectiveLogMAR > VisionInterpreter.screeningFail + 1e-9)
            .map((r) => r.eye));
    }
    _nextPinholeOrFinish();
  }

  void _nextPinholeOrFinish() {
    if (_pinholeQueue.isNotEmpty) {
      setState(() {
        _pinholeEye = _pinholeQueue.removeAt(0);
        _engine = null;
        _stage = _Stage.pinholeOffer;
      });
      _speakStage();
      return;
    }
    _save();
  }

  Future<void> _save() async {
    setState(() => _stage = _Stage.saving);
    _say('انتهى الفحص.');
    final eyes = cfg.eyes.map((e) => _results[e]).whereType<EyeAcuityResult>().toList();
    final recs = VisionInterpreter.forAcuity(
      mode: cfg.mode,
      eyes: eyes,
      withCorrection: cfg.withCorrection,
      age: cfg.age,
    );
    final session = AcuitySession(
      mode: cfg.mode,
      createdAt: DateTime.now(),
      patientName: cfg.patientName,
      withCorrection: cfg.withCorrection,
      targetDistanceMm: cfg.distanceMm,
      liveDistance: _live,
      screenSummary: cfg.profile.summary,
      age: cfg.age,
      eyes: eyes,
      recommendations: recs,
      optotype: cfg.optotype,
      responseMode: cfg.responseMode,
      patientId: cfg.patientId,
    );
    String? id;
    try {
      id = await VisionRepository.instance.save(
        cfg.mode == AcuityMode.distance ? VisionRecordType.acuityDistance : VisionRecordType.acuityNear,
        session.toJson(),
        patientName: cfg.patientName,
        patientId: cfg.patientId,
      );
    } catch (_) {}
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => AcuityResultScreen(session: session, savedId: id)),
    );
  }

  Future<void> _quit() async {
    final ok = await vConfirm(context, 'إنهاء الفحص؟', 'لن تُحفظ نتائج هذا الفحص.', ok: 'إنهاء');
    if (ok && mounted) Navigator.pop(context);
  }

  // ─────────────────────────── UI ───────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(child: _body()),
        ),
      ),
    );
  }

  Widget _body() {
    switch (_stage) {
      case _Stage.gestureCalibration:
        return _calibration();
      case _Stage.instructions:
        return _instructions();
      case _Stage.pinholeOffer:
        return _pinholeOffer();
      case _Stage.saving:
        return const Center(child: CircularProgressIndicator());
      case _Stage.testing:
      case _Stage.pinholeTesting:
        return _chart();
    }
  }

  Widget _topBar({String? title}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
      child: Row(children: [
        IconButton(onPressed: _quit, icon: const Icon(Icons.close_rounded, color: Colors.black54)),
        if (title != null) Expanded(child: Text(title, style: vText(14, color: Colors.black87, weight: FontWeight.w700))),
        if (title == null) const Spacer(),
        DistanceHud(
          reading: _live ? _reading : null,
          targetMm: cfg.distanceMm,
          tolerance: _tolerance,
          liveEnabled: cfg.liveDistance && (_live || !_cameraTried),
        ),
      ]),
    );
  }

  Widget _calibration() {
    String title;
    String sub;
    switch (_cal) {
      case _CalStep.neutral:
        title = 'انظر مستقيماً إلى الشاشة';
        sub = 'ثبّت رأسك ثانية واحدة';
        break;
      case _CalStep.right:
        title = 'أدر رأسك إلى اليمين';
        sub = 'حركة واضحة ثم ثبّت نصف ثانية';
        break;
      case _CalStep.up:
        title = 'عُد للوسط ثم ارفع رأسك للأعلى';
        sub = 'حركة واضحة ثم ثبّت نصف ثانية';
        break;
      case _CalStep.done:
        title = 'تمت المعايرة ✓';
        sub = 'الآن تستطيع الإجابة بحركة رأسك';
        break;
    }
    final face = _reading?.faceFound ?? false;
    return Column(children: [
      _topBar(title: 'معايرة حركات الرأس'),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: InstructionScene(kind: SceneKind.headGestures, height: 220)),
      const SizedBox(height: 16),
      Icon(face ? Icons.face_rounded : Icons.face_retouching_off, size: 56, color: face ? const Color(0xFF2E7D32) : Colors.orange),
      const SizedBox(height: 8),
      Text(title, textAlign: TextAlign.center, style: vText(24, color: Colors.black, weight: FontWeight.w800)),
      Text(sub, textAlign: TextAlign.center, style: vText(15, color: Colors.black54)),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final s in [_CalStep.neutral, _CalStep.right, _CalStep.up])
          Container(
            width: 46,
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: _cal.index > s.index ? const Color(0xFF2E7D32) : (_cal == s ? const Color(0xFF0066FF) : Colors.black12),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ]),
      const Spacer(),
      Padding(
        padding: const EdgeInsets.all(20),
        child: VPrimaryButton(
          label: 'متابعة',
          icon: Icons.arrow_back_rounded,
          onPressed: _cal == _CalStep.done
              ? () {
                  setState(() => _stage = _Stage.instructions);
                  _speakStage();
                }
              : null,
        ),
      ),
    ]);
  }

  Widget _instructions() {
    final near = cfg.mode == AcuityMode.near;
    final eye = _eye;
    final cover = eye == EyeSide.right ? 'اليسرى' : 'اليمنى';
    final String how;
    if (near) {
      how = 'اسحب إصبعك في الاتجاه الذي تشير إليه أذرع الحرف E. إذا لم تره بوضوح خمّن — التخمين جزء من الطريقة العلمية.';
    } else if (_gestureMode) {
      how = 'أدر رأسك في اتجاه أذرع الحرف E (يمين/يسار/أعلى/أسفل) ثم عُد للوسط. أغمض عينيك ثانية إذا لم ترَ الحرف.';
    } else if (_hotv) {
      how = 'يشير الطفل إلى الحرف المطابق على البطاقة (H أو O أو T أو V)، والمساعد يضغط نفس الحرف.';
    } else {
      how = 'يشير المفحوص بيده إلى اتجاه أذرع الحرف E، والمساعد يسحب على الشاشة في نفس الاتجاه أو يضغط السهم المناسب.';
    }
    return Column(children: [
      _topBar(),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), children: [
          if (!near) InstructionScene(kind: SceneKind.coverEye, coverLeft: eye == EyeSide.right, height: 190),
          if (near) const InstructionScene(kind: SceneKind.nearHold, distanceLabel: '40 سم', height: 190),
          const SizedBox(height: 14),
          Text(near ? 'فحص الإبصار القريب — العينان معاً' : 'فحص ${eye.ar} (${eye.code})',
              textAlign: TextAlign.center, style: vText(24, color: Colors.black, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (!near)
            Text('غطِّ العين $cover بالكف دون ضغط، وأبقِ العين المفحوصة مفتوحة.',
                textAlign: TextAlign.center, style: vText(17, color: Colors.black87, height: 1.6)),
          const SizedBox(height: 14),
          Center(
            child: Optotype(type: cfg.optotype, sizeLogical: 80, orientation: EOrientation.right, crowding: false),
          ),
          const SizedBox(height: 14),
          Text(how, textAlign: TextAlign.center, style: vText(15, color: Colors.black54, height: 1.6)),
          const SizedBox(height: 10),
          Text('المسافة المطلوبة: ${DistanceHud.fmt(cfg.distanceMm)}',
              textAlign: TextAlign.center, style: vText(16, color: const Color(0xFF0066FF), weight: FontWeight.w700)),
          if (VisionTestEnvironment.brightnessApplied)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('☀ تم رفع السطوع إلى الأقصى تلقائياً', textAlign: TextAlign.center, style: vText(13, color: Colors.black45)),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(20),
        child: VPrimaryButton(label: 'ابدأ', icon: Icons.play_arrow_rounded, onPressed: _beginEye),
      ),
    ]);
  }

  Widget _pinholeOffer() {
    final eye = _pinholeEye!;
    final base = _results[eye]!;
    return Column(children: [
      _topBar(),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), children: [
          const InstructionScene(kind: SceneKind.pinhole, height: 190),
          const SizedBox(height: 12),
          Text('اختبار الثقب — ${eye.ar}', textAlign: TextAlign.center, style: vText(24, color: Colors.black, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text('النتيجة ${base.displaySnellen6} أسوأ من 6/12. اختبار الثقب يوضح هل السبب يُصحَّح بالنظارة أم لا.',
              textAlign: TextAlign.center, style: vText(16, color: Colors.black87, height: 1.6)),
          const SizedBox(height: 18),
          _pinStep('1', 'اثقب بطاقة أو ورقة مقوّاة بسن قلم: ثقب واحد بقطر 1–2 ملم.'),
          _pinStep('2', 'ضع الثقب أمام ${eye.ar} مباشرة وانظر من خلاله إلى الشاشة (مع النظارة إن كانت ملبوسة).'),
          _pinStep('3', 'أبقِ العين الأخرى مغطاة، وأجب بنفس الطريقة السابقة.'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: VPrimaryButton(label: 'ابدأ اختبار الثقب', icon: Icons.play_arrow_rounded, onPressed: _beginPinhole),
      ),
      TextButton(onPressed: _nextPinholeOrFinish, child: Text('تخطي', style: vText(14, color: Colors.black54))),
      const SizedBox(height: 8),
    ]);
  }

  Widget _pinStep(String n, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 13, backgroundColor: const Color(0xFFEF6C00), child: Text(n, style: vText(12, color: Colors.white))),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: vText(15, color: Colors.black87, height: 1.5))),
        ]),
      );

  Widget _chart() {
    final e = _engine!;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final title = _stage == _Stage.pinholeTesting
        ? 'الثقب — ${_eye.ar}'
        : (cfg.mode == AcuityMode.near ? 'القريب — العينان' : _eye.ar);
    final guard = _guardActive;
    return LayoutBuilder(builder: (ctx, box) {
      final maxLogical = box.maxWidth * 0.62;
      final size = _logicalSize(e.currentLevel, dpr, maxLogical);
      return Stack(children: [
        Column(children: [
          _topBar(title: title),
          LinearProgressIndicator(
            value: e.progress,
            minHeight: 3,
            backgroundColor: Colors.black12,
            valueColor: const AlwaysStoppedAnimation(Color(0xFF0066FF)),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanEnd: _hotv
                  ? null
                  : (d) {
                      final v = d.velocity.pixelsPerSecond;
                      if (v.distance < 150) return;
                      if (v.dx.abs() > v.dy.abs()) {
                        _answer(v.dx > 0 ? EOrientation.right : EOrientation.left);
                      } else {
                        _answer(v.dy > 0 ? EOrientation.down : EOrientation.up);
                      }
                    },
              child: Center(
                child: _blank
                    ? SizedBox(width: size, height: size)
                    : Optotype(
                        type: cfg.optotype,
                        sizeLogical: size,
                        orientation: e.currentOrientation,
                        crowding: cfg.crowding,
                      ),
              ),
            ),
          ),
          if (_gestureMode) _gestureBar() else (_hotv ? _hotvControls(e) : _controls(e)),
        ]),
        if (guard)
          Positioned.fill(
            top: 60,
            child: DistanceGuardOverlay(
              reading: _reading,
              targetMm: cfg.distanceMm,
              tolerance: _tolerance,
              checkYaw: !_gestureMode,
              onUseFixed: () => setState(() => _live = false),
            ),
          ),
      ]);
    });
  }

  Widget _gestureBar() {
    final f = _gestureFlash;
    String label(EOrientation o) => o.ar;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16, top: 6),
      child: Column(children: [
        Text(
          f != null ? 'تم: ${label(f)}' : 'أجب بحركة رأسك — أغمض عينيك ثانية = لا أرى',
          style: vText(16, color: f != null ? const Color(0xFF2E7D32) : Colors.black45, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        // live head-pose indicator
        SizedBox(
          width: 120,
          height: 60,
          child: CustomPaint(painter: _PosePainter(_gest.yaw, _gest.pitch)),
        ),
        TextButton(
          onPressed: () => _answer(null),
          child: Text('لا أرى (للمساعد)', style: vText(12, color: Colors.black38)),
        ),
      ]),
    );
  }

  Widget _hotvControls(AcuityEngine e) {
    Widget key(EOrientation o) => Padding(
          padding: const EdgeInsets.all(5),
          child: Material(
            color: const Color(0xFFF1F4F8),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _answer(o),
              child: SizedBox(
                width: 70,
                height: 70,
                child: Center(child: HotvLetter(sizeLogical: 34, letter: o.hotv, crowding: false, color: Colors.black87)),
              ),
            ),
          ),
        );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            key(EOrientation.right), // H
            key(EOrientation.down), // O
            key(EOrientation.left), // T
            key(EOrientation.up), // V
          ]),
          TextButton(onPressed: () => _answer(null), child: Text('لا يرى', style: vText(14, color: Colors.black54))),
        ]),
      ),
    );
  }

  Widget _controls(AcuityEngine e) {
    Widget arrow(IconData icon, EOrientation o) => Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: const Color(0xFFF1F4F8),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _answer(o),
              child: SizedBox(width: 56, height: 56, child: Icon(icon, color: Colors.black54, size: 30)),
            ),
          ),
        );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          arrow(Icons.keyboard_arrow_up_rounded, EOrientation.up),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            arrow(Icons.keyboard_arrow_left_rounded, EOrientation.left),
            const SizedBox(width: 8),
            TextButton(onPressed: () => _answer(null), child: Text('لا يرى', style: vText(14, color: Colors.black54))),
            const SizedBox(width: 8),
            arrow(Icons.keyboard_arrow_right_rounded, EOrientation.right),
          ]),
          arrow(Icons.keyboard_arrow_down_rounded, EOrientation.down),
          if (cfg.mode == AcuityMode.distance)
            Text(
              'السطر ${AcuityMath.snellen6(e.currentLevel)} · logMAR ${e.currentLevel.toStringAsFixed(1)}',
              style: vText(11, color: Colors.black26),
            ),
        ]),
      ),
    );
  }
}

/// Small live head-pose indicator (dot moves with yaw/pitch, ring = trigger zone).
class _PosePainter extends CustomPainter {
  final double yaw;
  final double pitch;
  _PosePainter(this.yaw, this.pitch);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black12
      ..strokeWidth = 2;
    canvas.drawOval(Rect.fromCenter(center: c, width: size.width * 0.9, height: size.height * 0.9), ring);
    canvas.drawCircle(c, 6, Paint()..color = Colors.black12);
    final dx = (yaw / 30).clamp(-1.0, 1.0).toDouble() * size.width * 0.42;
    final dy = -(pitch / 22).clamp(-1.0, 1.0).toDouble() * size.height * 0.42;
    canvas.drawCircle(c.translate(dx, dy), 9, Paint()..color = const Color(0xFF0066FF));
  }

  @override
  bool shouldRepaint(covariant _PosePainter old) => old.yaw != yaw || old.pitch != pitch;
}
