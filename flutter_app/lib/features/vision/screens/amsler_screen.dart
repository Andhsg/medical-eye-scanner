import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/vision_models.dart';
import '../services/distance_service.dart';
import '../services/screen_profile_service.dart';
import '../services/test_environment.dart';
import '../services/vision_repository.dart';
import '../widgets/distance_hud.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';

/// Amsler grid at 33 cm: each square = 5 mm ≈ 1° of visual field.
/// The patient taps the squares where lines look wavy, blurred or missing.
class AmslerScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  const AmslerScreen({super.key, this.patientName, this.patientId});

  @override
  State<AmslerScreen> createState() => _AmslerScreenState();
}

class _AmslerScreenState extends State<AmslerScreen> {
  static const double targetMm = 330;
  static const double cellMm = 5.0;

  ScreenProfile? _p;
  final _dist = DistanceService();
  StreamSubscription<DistanceReading>? _sub;
  DistanceReading? _reading;
  bool _live = false;

  final List<EyeSide> _eyes = const [EyeSide.right, EyeSide.left];
  int _i = 0;
  bool _testing = false;
  final Set<int> _marked = {};
  bool _dotVisible = true;
  final List<AmslerEyeResult> _results = [];
  bool _done = false;

  @override
  void initState() {
    super.initState();
    VisionTestEnvironment.enter();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ScreenProfileService.instance.load(context);
      if (mounted) setState(() => _p = p);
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
    VisionTestEnvironment.exit();
    super.dispose();
  }

  int _cells(ScreenProfile p, double availableLogicalWidth, double dpr) {
    final cellLogical = cellMm * p.pxPerMm / dpr;
    var n = (availableLogicalWidth / cellLogical).floor();
    n = math.min(20, n);
    if (n.isOdd) n -= 1;
    return math.max(8, n);
  }

  void _finishEye(int gridCells) {
    _results.add(AmslerEyeResult(
      eye: _eyes[_i],
      gridCells: gridCells,
      marked: _marked.toList()..sort(),
      centralDotVisible: _dotVisible,
    ));
    if (_i < _eyes.length - 1) {
      setState(() {
        _i++;
        _testing = false;
        _marked.clear();
        _dotVisible = true;
      });
    } else {
      _save();
    }
  }

  Future<void> _save() async {
    try {
      await VisionRepository.instance.save(
        VisionRecordType.amsler,
        {'eyes': _results.map((e) => e.toJson()).toList(), 'createdAt': DateTime.now().toIso8601String()},
        patientName: widget.patientName,
        patientId: widget.patientId,
      );
    } catch (_) {}
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) return const VScaffold(title: 'شبكة أمسلر', body: Center(child: CircularProgressIndicator()));
    if (_done) return _resultView();
    if (!_testing) return _instructions();
    return _gridView(p);
  }

  Widget _instructions() {
    final eye = _eyes[_i];
    return VScaffold(
      title: 'شبكة أمسلر',
      body: ListView(padding: const EdgeInsets.all(20), children: [
        InstructionScene(kind: SceneKind.amsler, distanceLabel: '33 سم', coverLeft: eye == EyeSide.right, height: 200),
        const SizedBox(height: 12),
        Text('فحص ${eye.ar}', textAlign: TextAlign.center, style: vText(22, weight: FontWeight.w800)),
        const SizedBox(height: 14),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _li('أمسك الهاتف على بعد 33 سم تقريباً (مسافة القراءة) — الكاميرا تعرض المسافة.'),
            _li('البس نظارة القراءة إن كنت تستخدمها.'),
            _li('غطِّ العين ${eye == EyeSide.right ? 'اليسرى' : 'اليمنى'}.'),
            _li('ثبّت نظرك على النقطة في المنتصف طوال الفحص، ولا تحرّك عينك.'),
            _li('المس المربعات التي تبدو فيها الخطوط متموجة أو باهتة أو مفقودة.'),
          ]),
        ),
        const SizedBox(height: 20),
        VPrimaryButton(label: 'ابدأ', icon: Icons.play_arrow_rounded, onPressed: () => setState(() => _testing = true)),
        const VDisclaimer(text: 'شبكة أمسلر تكشف مشاكل مركز الشبكية (مثل الضمور البقعي). أي تغيّر جديد يحتاج مراجعة عاجلة لطبيب العيون.'),
      ]),
    );
  }

  Widget _li(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.circle, size: 7, color: VColors.amber),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: vText(14, height: 1.5))),
        ]),
      );

  Widget _gridView(ScreenProfile p) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: LayoutBuilder(builder: (ctx, box) {
            final n = _cells(p, box.maxWidth - 24, dpr);
            final cell = cellMm * p.pxPerMm / dpr;
            final side = cell * n;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.black54)),
                  Expanded(child: Text(_eyes[_i].ar, style: vText(15, color: Colors.black87, weight: FontWeight.w700))),
                  DistanceHud(reading: _reading, targetMm: targetMm, tolerance: 0.2, liveEnabled: _live),
                ]),
              ),
              Expanded(
                child: Center(
                  child: GestureDetector(
                    onTapUp: (d) {
                      final c = (d.localPosition.dx / cell).floor().clamp(0, n - 1).toInt();
                      final r = (d.localPosition.dy / cell).floor().clamp(0, n - 1).toInt();
                      final idx = r * n + c;
                      setState(() {
                        if (!_marked.remove(idx)) _marked.add(idx);
                      });
                    },
                    child: CustomPaint(size: Size(side, side), painter: _AmslerPainter(n, cell, _marked)),
                  ),
                ),
              ),
              Text('${n * 5 ~/ 10} سم · كل مربع ≈ درجة واحدة من مجال الرؤية', style: vText(11, color: Colors.black38)),
              CheckboxListTile(
                value: !_dotVisible,
                onChanged: (v) => setState(() => _dotVisible = !(v ?? false)),
                activeColor: Colors.red,
                title: Text('لا أستطيع رؤية النقطة المركزية', style: vText(14, color: Colors.black87)),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        _marked.clear();
                        _finishEye(n);
                      },
                      child: Text('كل الخطوط مستقيمة', style: vText(14, color: Colors.white, weight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF6C00),
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => _finishEye(n),
                      child: Text('حفظ ما حددته (${_marked.length})', style: vText(14, color: Colors.white, weight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _resultView() {
    final abnormal = _results.any((r) => r.abnormal);
    return VScaffold(
      title: 'نتيجة شبكة أمسلر',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ..._results.map((r) => VCard(
              borderColor: (r.abnormal ? VColors.red : VColors.green).withOpacity(0.5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r.eye.ar} (${r.eye.code})', style: vText(15, weight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(r.abnormal ? 'تم رصد تشوّه/فقد في ${r.marked.length} مربع' : 'الخطوط مستقيمة — طبيعي',
                    style: vText(14, color: r.abnormal ? VColors.red : VColors.green, weight: FontWeight.w700)),
                if (!r.centralDotVisible) Text('النقطة المركزية غير مرئية', style: vText(13, color: VColors.red)),
                if (r.quadrants.isNotEmpty) Text('المناطق: ${r.quadrants.join('، ')}', style: vText(13)),
              ]),
            )),
        const SizedBox(height: 12),
        VRecommendationTile(abnormal
            ? const VisionRecommendation(
                'يحتاج مراجعة عاجلة',
                'تشوّه الخطوط أو فقدها في شبكة أمسلر قد يدل على مشكلة في مركز الشبكية (البقعة). يُنصح بمراجعة طبيب العيون خلال أيام، وبشكل فوري إذا كان التغير مفاجئاً.',
                VisionSeverity.urgent)
            : const VisionRecommendation(
                'ضمن الطبيعي',
                'لا توجد علامات تشوه. يُنصح بتكرار الفحص أسبوعياً لمن هم فوق 50 سنة أو مرضى السكري.',
                VisionSeverity.normal)),
        const SizedBox(height: 10),
        VPrimaryButton(label: 'تم', icon: Icons.check_rounded, onPressed: () => Navigator.pop(context)),
        const VDisclaimer(),
      ]),
    );
  }
}

class _AmslerPainter extends CustomPainter {
  final int n;
  final double cell;
  final Set<int> marked;
  _AmslerPainter(this.n, this.cell, this.marked);

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = const Color(0xFFFFCDD2);
    for (final i in marked) {
      final r = i ~/ n;
      final c = i % n;
      canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell, cell), fill);
    }
    final line = Paint()
      ..color = Colors.black
      ..strokeWidth = math.max(1.0, cell * 0.06);
    for (var k = 0; k <= n; k++) {
      final o = k * cell;
      canvas.drawLine(Offset(o, 0), Offset(o, n * cell), line);
      canvas.drawLine(Offset(0, o), Offset(n * cell, o), line);
    }
    final center = Offset(n * cell / 2, n * cell / 2);
    canvas.drawCircle(center, math.max(3.0, cell * 0.35), Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(covariant _AmslerPainter old) => true;
}
