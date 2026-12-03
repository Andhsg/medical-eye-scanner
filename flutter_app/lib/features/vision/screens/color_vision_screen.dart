import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vision_models.dart';
import '../services/color_plates.dart';
import '../services/screen_profile_service.dart';
import '../services/test_environment.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_repository.dart';
import '../services/voice_guide.dart';
import '../widgets/vision_ui.dart';

/// Colour-vision screening with app-generated plates (control + red-green + tritan).
class ColorVisionScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  const ColorVisionScreen({super.key, this.patientName, this.patientId});

  @override
  State<ColorVisionScreen> createState() => _ColorVisionScreenState();
}

class _ColorVisionScreenState extends State<ColorVisionScreen> {
  ScreenProfile? _p;
  late final List<ColorPlate> _plates = ColorPlateFactory.sequence(DateTime.now().millisecondsSinceEpoch % 100000);
  int _i = 0;
  bool _started = false;
  final List<ColorPlateAnswer> _answers = [];
  ColorVisionResult? _result;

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
    VoiceGuide.instance.stop();
    VisionTestEnvironment.exit();
    super.dispose();
  }

  void _answer(int? n) {
    HapticFeedback.selectionClick();
    final plate = _plates[_i];
    _answers.add(ColorPlateAnswer(plate.kind, plate.digit, n));
    if (_i < _plates.length - 1) {
      setState(() => _i++);
    } else {
      _save();
    }
  }

  Future<void> _save() async {
    final r = ColorVisionResult(List<ColorPlateAnswer>.from(_answers));
    final recs = VisionInterpreter.forColor(r);
    try {
      await VisionRepository.instance.save(
        VisionRecordType.colorVision,
        {
          ...r.toJson(),
          'recommendations': recs.map((x) => x.toJson()).toList(),
          'createdAt': DateTime.now().toIso8601String(),
        },
        patientName: widget.patientName,
        patientId: widget.patientId,
      );
    } catch (_) {}
    if (mounted) setState(() => _result = r);
  }

  @override
  Widget build(BuildContext context) {
    if (_p == null) return const VScaffold(title: 'تمييز الألوان', body: Center(child: CircularProgressIndicator()));
    if (_result != null) return _resultView(_result!);
    if (!_started) return _intro();
    return _plateView();
  }

  Widget _intro() {
    return VScaffold(
      title: 'تمييز الألوان',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: SizedBox(
            width: 180,
            height: 180,
            child: CustomPaint(painter: PlatePainter(ColorPlateFactory.build('control', 8, 7))),
          ),
        ),
        const SizedBox(height: 14),
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('سترى 9 لوحات من النقاط الملونة، في كل لوحة رقم. اكتب الرقم الذي تراه، أو اختر "لا أرى رقماً".',
                style: vText(14, height: 1.6)),
            const SizedBox(height: 6),
            Text('بالعينين معاً، على بعد 50 سم، في إضاءة نهارية جيدة. أطفئ وضع الإضاءة الليلية / فلتر الضوء الأزرق.',
                style: vText(13, color: VColors.muted, height: 1.6)),
          ]),
        ),
        const SizedBox(height: 16),
        VPrimaryButton(
          label: 'ابدأ',
          icon: Icons.play_arrow_rounded,
          onPressed: () {
            setState(() => _started = true);
            VoiceGuide.instance.say('ما الرقم الذي تراه؟');
          },
        ),
        const VDisclaimer(text: 'لوحات مصممة داخل التطبيق (ليست لوحات Ishihara)، وتعتمد على دقة ألوان الشاشة — فحص أولي فقط.'),
      ]),
    );
  }

  Widget _plateView() {
    final p = _p!;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final size = math.min(62 * p.pxPerMm / dpr, MediaQuery.of(context).size.width * 0.82);
    Widget numKey(int? n) => Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            width: n == null ? 150 : 62,
            height: 54,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF1F4F8),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _answer(n),
              child: Text(n == null ? 'لا أرى رقماً' : '$n', style: vText(n == null ? 14 : 22, color: Colors.black87, weight: FontWeight.w800)),
            ),
          ),
        );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.black54)),
              Text('اللوحة ${_i + 1} من ${_plates.length}', style: vText(15, color: Colors.black87, weight: FontWeight.w700)),
            ]),
            Expanded(
              child: Center(child: SizedBox(width: size, height: size, child: CustomPaint(painter: PlatePainter(_plates[_i])))),
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(alignment: WrapAlignment.center, children: [
                for (var n = 0; n <= 9; n++) numKey(n),
                numKey(null),
              ]),
            ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
  }

  Widget _resultView(ColorVisionResult r) {
    final recs = VisionInterpreter.forColor(r);
    return VScaffold(
      title: 'نتيجة تمييز الألوان',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        VCard(
          child: Column(children: [
            VInfoRow('لوحة التجربة', '${r.controlCorrect}/${r.controlTotal}'),
            VInfoRow('الأحمر–الأخضر', '${r.rgCorrect}/${r.rgTotal}',
                valueColor: r.redGreenSuspected ? VColors.orange : VColors.green),
            VInfoRow('الأزرق–الأصفر', '${r.tritanCorrect}/${r.tritanTotal}',
                valueColor: r.tritanSuspected ? VColors.orange : VColors.green),
          ]),
        ),
        const SizedBox(height: 12),
        ...recs.map((x) => VRecommendationTile(x)),
        const SizedBox(height: 10),
        VPrimaryButton(label: 'تم', icon: Icons.check_rounded, onPressed: () => Navigator.pop(context)),
      ]),
    );
  }
}

class PlatePainter extends CustomPainter {
  final ColorPlate plate;
  PlatePainter(this.plate);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF5F1E8));
    for (final d in plate.dots) {
      canvas.drawCircle(c + Offset(d.x * r, d.y * r), d.r * r, Paint()..color = d.color);
    }
  }

  @override
  bool shouldRepaint(covariant PlatePainter old) => old.plate != plate;
}
