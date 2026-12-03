import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/vision_models.dart';
import '../services/screen_profile_service.dart';
import '../services/test_environment.dart';
import '../services/vision_repository.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';

/// Clock-dial (fan) astigmatism screening. The patient picks the line that looks
/// darker/sharper; rule of 30 gives an approximate minus-cylinder axis.
class AstigmatismScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  const AstigmatismScreen({super.key, this.patientName, this.patientId});

  @override
  State<AstigmatismScreen> createState() => _AstigmatismScreenState();
}

class _AstigmatismScreenState extends State<AstigmatismScreen> {
  static const double dialMm = 55; // physical diameter of the dial

  ScreenProfile? _p;
  final List<EyeSide> _eyes = const [EyeSide.right, EyeSide.left];
  int _i = 0;
  bool _testing = false;
  bool _glasses = false;
  final List<AstigmatismEyeResult> _results = [];
  bool _done = false;

  @override
  void initState() {
    super.initState();
    VisionTestEnvironment.enter();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ScreenProfileService.instance.load(context);
      if (mounted) setState(() => _p = p);
    });
  }

  @override
  void dispose() {
    VisionTestEnvironment.exit();
    super.dispose();
  }

  void _pick(int? hour) {
    _results.add(AstigmatismEyeResult(eye: _eyes[_i], darkestClockHour: hour));
    if (_i < _eyes.length - 1) {
      setState(() {
        _i++;
        _testing = false;
      });
    } else {
      _save();
    }
  }

  Future<void> _save() async {
    try {
      await VisionRepository.instance.save(
        VisionRecordType.astigmatism,
        {
          'eyes': _results.map((e) => e.toJson()).toList(),
          'withCorrection': _glasses,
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
    if (p == null) return const VScaffold(title: 'فحص الاستجماتيزم', body: Center(child: CircularProgressIndicator()));
    if (_done) return _resultView();
    if (!_testing) return _instructions();
    return _dialView(p);
  }

  Widget _instructions() {
    final eye = _eyes[_i];
    return VScaffold(
      title: 'فحص الاستجماتيزم',
      body: ListView(padding: const EdgeInsets.all(20), children: [
        InstructionScene(kind: SceneKind.coverEye, coverLeft: eye == EyeSide.right, height: 200),
        const SizedBox(height: 12),
        Text('فحص ${eye.ar}', textAlign: TextAlign.center, style: vText(22, weight: FontWeight.w800)),
        const SizedBox(height: 14),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('أمسك الهاتف بطول ذراعك (50–60 سم) وغطِّ العين ${eye == EyeSide.right ? 'اليسرى' : 'اليمنى'}.',
                style: vText(14, height: 1.6)),
            const SizedBox(height: 6),
            Text('انظر إلى مركز الدائرة: هل يبدو أحد الخطوط أغمق أو أوضح من البقية؟', style: vText(14, height: 1.6)),
          ]),
        ),
        if (_i == 0)
          SwitchListTile(
            value: _glasses,
            onChanged: (v) => setState(() => _glasses = v),
            activeColor: VColors.cyan,
            title: Text('أفحص بالنظارة', style: vText(14)),
            subtitle: Text('بدون نظارة لاكتشاف الاستجماتيزم، وبالنظارة للتحقق من تصحيحها', style: vText(12, color: VColors.muted)),
          ),
        const SizedBox(height: 16),
        VPrimaryButton(label: 'ابدأ', icon: Icons.play_arrow_rounded, onPressed: () => setState(() => _testing = true)),
        const VDisclaimer(text: 'فحص أولي فقط: يكشف احتمال وجود استجماتيزم ومحوره التقريبي، ولا يعطي قيمة CYL. للأرقام استخدم «أرقام النظارة بالهاتف» أو أخصائي البصريات.'),
      ]),
    );
  }

  Widget _dialView(ScreenProfile p) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: LayoutBuilder(builder: (ctx, box) {
            final d = math.min(dialMm * p.pxPerMm / dpr, box.maxWidth * 0.86);
            return Column(children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.black54)),
                Text(_eyes[_i].ar, style: vText(15, color: Colors.black87, weight: FontWeight.w700)),
              ]),
              Expanded(child: Center(child: CustomPaint(size: Size(d, d), painter: _DialPainter()))),
              Text('اختر الخط الأغمق أو الأوضح:', style: vText(14, color: Colors.black87, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [for (var h = 1; h <= 6; h++) _hourBtn(h)],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => _pick(null),
                  child: Text('كل الخطوط بنفس الوضوح', style: vText(15, color: Colors.white, weight: FontWeight.w700)),
                ),
              ),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _hourBtn(int h) => OutlinedButton(
        onPressed: () => _pick(h),
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: Color(0xFF0066FF)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        child: Text('$h – ${h + 6}', style: vText(15, color: const Color(0xFF0066FF), weight: FontWeight.w700)),
      );

  Widget _resultView() {
    final suspected = _results.any((r) => r.suspected);
    return VScaffold(
      title: 'نتيجة الاستجماتيزم',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ..._results.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VCard(
                borderColor: (r.suspected ? VColors.orange : VColors.green).withOpacity(0.5),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r.eye.ar} (${r.eye.code})', style: vText(15, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                    r.suspected
                        ? 'اشتباه استجماتيزم — الخط ${r.darkestClockHour}–${r.darkestClockHour! + 6}، المحور التقريبي ${r.estimatedAxis}°'
                        : 'لا توجد علامات استجماتيزم واضحة',
                    style: vText(14, color: r.suspected ? VColors.orange : VColors.green, weight: FontWeight.w700),
                  ),
                ]),
              ),
            )),
        VRecommendationTile(suspected
            ? const VisionRecommendation(
                'يُنصح بقياس النظر',
                'ظهور خط أغمق من البقية يدل غالباً على استجماتيزم. لمعرفة القيمة الدقيقة (CYL والمحور) استخدم «أرقام النظارة بالهاتف» في هذا التبويب أو راجع أخصائي البصريات.',
                VisionSeverity.refer)
            : const VisionRecommendation('ضمن الطبيعي', 'لم تظهر علامات استجماتيزم في هذا الفحص الأولي.', VisionSeverity.normal)),
        const SizedBox(height: 10),
        VPrimaryButton(label: 'تم', icon: Icons.check_rounded, onPressed: () => Navigator.pop(context)),
        const VDisclaimer(),
      ]),
    );
  }
}

class _DialPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 * 0.80;
    final stroke = math.max(1.6, size.width / 150);
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    for (var h = 1; h <= 6; h++) {
      // clock hour h: 12 o'clock is straight up
      final ang = (90 - h * 30) * math.pi / 180;
      final dir = Offset(math.cos(ang), -math.sin(ang));
      final normal = Offset(-dir.dy, dir.dx);
      for (final k in const [-1.0, 0.0, 1.0]) {
        final off = normal * (k * stroke * 2.4);
        canvas.drawLine(c + dir * radius + off, c - dir * radius + off, paint);
      }
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var h = 1; h <= 12; h++) {
      final ang = (90 - h * 30) * math.pi / 180;
      final pos = c + Offset(math.cos(ang), -math.sin(ang)) * (size.width / 2 * 0.93);
      tp.text = TextSpan(text: '$h', style: TextStyle(color: Colors.black87, fontSize: size.width / 16, fontWeight: FontWeight.w700));
      tp.layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
    canvas.drawCircle(c, stroke * 3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
