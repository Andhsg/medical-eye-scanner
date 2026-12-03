import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vision_models.dart';
import '../services/distance_service.dart';
import '../services/screen_profile_service.dart';
import '../services/test_environment.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_math.dart';
import '../services/vision_repository.dart';
import '../services/voice_guide.dart';
import '../widgets/distance_hud.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/tumbling_e.dart';
import '../widgets/vision_ui.dart';

/// Contrast sensitivity (Pelli-Robson principle): a large tumbling E at fixed size
/// fades in 0.15-log steps; 3 optotypes per level, a level is passed with ≥2/3.
/// Grey levels are computed in linear light (sRGB gamma) for true contrast.
class ContrastScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  final int? age;
  const ContrastScreen({super.key, this.patientName, this.patientId, this.age});

  @override
  State<ContrastScreen> createState() => _ContrastScreenState();
}

class _ContrastScreenState extends State<ContrastScreen> {
  static const double targetMm = 500;
  static const double letterMm = 36;

  ScreenProfile? _p;
  final _dist = DistanceService();
  StreamSubscription<DistanceReading>? _sub;
  DistanceReading? _reading;
  bool _live = false;

  final List<EyeSide> _eyes = const [EyeSide.right, EyeSide.left];
  int _eyeIdx = 0;
  bool _testing = false;
  late final List<double> _levels = ContrastMath.renderableLevels();
  int _lvl = 0;
  int _shown = 0;
  int _correct = 0;
  final List<LineScore> _lines = [];
  final _rng = math.Random();
  EOrientation _o = EOrientation.right;
  EOrientation? _prev;
  bool _blank = false;
  final List<ContrastEyeResult> _results = [];
  bool _done = false;

  @override
  void initState() {
    super.initState();
    VisionTestEnvironment.enter();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ScreenProfileService.instance.load(context);
      if (mounted) setState(() => _p = p);
      VoiceGuide.instance.say('فحص حساسية التباين. أمسك الهاتف على بعد خمسين سنتيمتراً.');
    });
    _dist.start().then((ok) {
      if (!mounted) return;
      setState(() => _live = ok);
      if (ok) {
        _sub = _dist.readings.listen((r) {
          if (mounted) setState(() => _reading = r);
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _dist.dispose();
    VoiceGuide.instance.stop();
    VisionTestEnvironment.exit();
    super.dispose();
  }

  static double _achieved(double nominal) =>
      double.parse(ContrastMath.achievedLogCS(ContrastMath.greyFor(nominal)).toStringAsFixed(2));

  void _nextO() {
    EOrientation o;
    do {
      o = EOrientation.values[_rng.nextInt(4)];
    } while (o == _prev);
    _prev = o;
    _o = o;
  }

  void _begin() {
    setState(() {
      _testing = true;
      _lvl = 0;
      _shown = 0;
      _correct = 0;
      _lines.clear();
      _nextO();
    });
  }

  Future<void> _answer(EOrientation? a) async {
    if (_blank) return;
    HapticFeedback.selectionClick();
    _shown++;
    if (a == _o) _correct++;
    if (_shown >= 3) {
      // score with the contrast the screen REALLY produced (8-bit quantisation)
      _lines.add(LineScore(_achieved(_levels[_lvl]), _correct, _shown));
      final passed = _correct >= 2;
      if (passed && _lvl < _levels.length - 1) {
        _lvl++;
        _shown = 0;
        _correct = 0;
      } else {
        _finishEye();
        return;
      }
    }
    setState(() {
      _blank = true;
      _nextO();
    });
    await Future.delayed(const Duration(milliseconds: 300));
    if (mounted) setState(() => _blank = false);
  }

  void _finishEye() {
    double score = 0;
    for (final l in _lines) {
      if (l.correct >= 2) score = l.logMAR;
    }
    _results.add(ContrastEyeResult(
      eye: _eyes[_eyeIdx],
      logCS: score,
      maxRenderableLogCS: _achieved(_levels.last),
      levels: List<LineScore>.from(_lines),
    ));
    if (_eyeIdx < _eyes.length - 1) {
      setState(() {
        _eyeIdx++;
        _testing = false;
      });
      VoiceGuide.instance.say('الآن ${_eyes[_eyeIdx].ar}.');
    } else {
      _save();
    }
  }

  Future<void> _save() async {
    final recs = VisionInterpreter.forContrast(_results, age: widget.age);
    try {
      await VisionRepository.instance.save(
        VisionRecordType.contrast,
        {
          'eyes': _results.map((e) => e.toJson()).toList(),
          'recommendations': recs.map((r) => r.toJson()).toList(),
          'age': widget.age,
          'createdAt': DateTime.now().toIso8601String(),
        },
        patientName: widget.patientName,
        patientId: widget.patientId,
      );
    } catch (_) {}
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) return const VScaffold(title: 'حساسية التباين', body: Center(child: CircularProgressIndicator()));
    if (_done) return _resultView();
    if (!_testing) return _intro();
    return _testView(p);
  }

  Widget _intro() {
    final eye = _eyes[_eyeIdx];
    return VScaffold(
      title: 'حساسية التباين',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        InstructionScene(kind: SceneKind.nearHold, distanceLabel: '50 سم', height: 200),
        const SizedBox(height: 12),
        Text('فحص ${eye.ar}', textAlign: TextAlign.center, style: vText(22, weight: FontWeight.w800)),
        const SizedBox(height: 10),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('سيظهر حرف E كبير يبهت تدريجياً. حدد اتجاه أذرعه حتى لو كان باهتاً جداً — خمّن إذا لزم.',
                style: vText(14, height: 1.6)),
            const SizedBox(height: 6),
            Text('بنظارتك البعيدة إن وُجدت، على بعد 50 سم، مع تغطية العين الأخرى.', style: vText(13, color: VColors.muted, height: 1.6)),
            const SizedBox(height: 6),
            Text('تكشف حساسية التباين مبكراً الماء الأبيض والجلوكوما وأمراض الشبكية حتى مع حدة إبصار طبيعية.',
                style: vText(13, color: VColors.muted, height: 1.6)),
          ]),
        ),
        const SizedBox(height: 16),
        VPrimaryButton(label: 'ابدأ', icon: Icons.play_arrow_rounded, onPressed: _begin),
        VDisclaimer(text: 'أقصى مستوى تعرضه هذه الشاشة: ${_achieved(_levels.last).toStringAsFixed(2)} log (محدود بعمق ألوان الشاشة 8-بت؛ تُحسب النتيجة بالتباين الفعلي المعروض).'),
      ]),
    );
  }

  Widget _testView(ScreenProfile p) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final size = math.min(letterMm * p.pxPerMm / dpr, MediaQuery.of(context).size.width * 0.55);
    final g = ContrastMath.greyFor(_levels[_lvl]);
    final color = Color.fromARGB(255, g, g, g);
    Widget arrow(IconData i, EOrientation o) => Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: const Color(0xFFF1F4F8),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _answer(o),
              child: SizedBox(width: 56, height: 56, child: Icon(i, color: Colors.black54, size: 30)),
            ),
          ),
        );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.black54)),
                Expanded(child: Text(_eyes[_eyeIdx].ar, style: vText(15, color: Colors.black87, weight: FontWeight.w700))),
                DistanceHud(reading: _reading, targetMm: targetMm, tolerance: 0.3, liveEnabled: _live),
              ]),
            ),
            LinearProgressIndicator(
              value: (_lvl + _shown / 3) / _levels.length,
              minHeight: 3,
              backgroundColor: Colors.black12,
              valueColor: const AlwaysStoppedAnimation(Color(0xFF0066FF)),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanEnd: (d) {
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
                      : TumblingE(sizeLogical: size, orientation: _o, color: color, crowding: false),
                ),
              ),
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Column(children: [
                arrow(Icons.keyboard_arrow_up_rounded, EOrientation.up),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  arrow(Icons.keyboard_arrow_left_rounded, EOrientation.left),
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => _answer(null), child: Text('لا أرى', style: vText(14, color: Colors.black54))),
                  const SizedBox(width: 8),
                  arrow(Icons.keyboard_arrow_right_rounded, EOrientation.right),
                ]),
                arrow(Icons.keyboard_arrow_down_rounded, EOrientation.down),
              ]),
            ),
            const SizedBox(height: 10),
          ]),
        ),
      ),
    );
  }

  Widget _resultView() {
    final recs = VisionInterpreter.forContrast(_results, age: widget.age);
    return VScaffold(
      title: 'نتيجة حساسية التباين',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: _results.map((r) {
          final label = ContrastMath.interpret(r.logCS, widget.age);
          final c = label == 'طبيعي' ? VColors.green : (r.logCS >= 1.05 ? VColors.orange : VColors.red);
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: VCard(
                borderColor: c.withOpacity(0.5),
                child: Column(children: [
                  Text('${r.eye.ar} · ${r.eye.code}', style: vText(12.5, color: VColors.muted)),
                  Text(r.logCS.toStringAsFixed(2), style: vText(30, weight: FontWeight.w800, color: c)),
                  Text('log CS — $label', style: vText(12.5)),
                  Text('تباين ${(math.pow(10, -r.logCS) * 100).toStringAsFixed(1)}%', style: vText(12, color: VColors.muted)),
                ]),
              ),
            ),
          );
        }).toList()),
        const SizedBox(height: 14),
        ...recs.map((x) => VRecommendationTile(x)),
        Text('المرجع: طبيعي ≥ 1.65 (≥ 1.50 فوق 60 سنة)، منخفض < 1.50، منخفض بوضوح < 1.05', style: vText(12, color: VColors.muted)),
        const SizedBox(height: 12),
        VPrimaryButton(label: 'تم', icon: Icons.check_rounded, onPressed: () => Navigator.pop(context)),
        const VDisclaimer(),
      ]),
    );
  }
}
