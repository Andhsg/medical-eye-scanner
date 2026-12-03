import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/vision_models.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_report_service.dart';
import '../widgets/vision_ui.dart';
import 'acuity_setup_screen.dart';
import 'phone_refraction_screen.dart';

class AcuityResultScreen extends StatefulWidget {
  final AcuitySession session;
  final String? savedId;
  const AcuityResultScreen({super.key, required this.session, this.savedId});

  @override
  State<AcuityResultScreen> createState() => _AcuityResultScreenState();
}

class _AcuityResultScreenState extends State<AcuityResultScreen> {
  bool _sharing = false;
  AcuitySession get s => widget.session;

  Future<void> _pdf() async {
    setState(() => _sharing = true);
    try {
      final bytes = await VisionReportService.buildAcuity(s);
      await VisionReportService.share(bytes, 'vision_${s.mode.code}_${DateFormat('yyyyMMdd_HHmm').format(s.createdAt)}.pdf');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إنشاء التقرير: $e', style: vText(13))));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  bool get _suggestRefraction => s.eyes.any((e) =>
      (e.pinholeDone && (e.pinholeGain ?? 0) >= VisionInterpreter.pinholeMeaningfulGain - 1e-9) ||
      (s.mode == AcuityMode.near && e.effectiveLogMAR > VisionInterpreter.nearFail));

  @override
  Widget build(BuildContext context) {
    return VScaffold(
      title: 'نتيجة ${s.mode.ar}',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.savedId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Icon(Icons.cloud_done_rounded, color: VColors.green, size: 18),
                const SizedBox(width: 6),
                Text('تم حفظ النتيجة في السجل', style: vText(12.5, color: VColors.green)),
              ]),
            ),
          if (s.mode == AcuityMode.distance)
            Row(children: [
              Expanded(child: _eyeCard(s.eye(EyeSide.right))),
              const SizedBox(width: 12),
              Expanded(child: _eyeCard(s.eye(EyeSide.left))),
            ])
          else
            _eyeCard(s.eye(EyeSide.both)),
          const SizedBox(height: 14),
          if (s.mode == AcuityMode.distance) _whoCard(),
          const SizedBox(height: 14),
          const VSectionTitle('التفسير والتوصيات'),
          ...s.recommendations.map((r) => VRecommendationTile(r)),
          const SizedBox(height: 6),
          _detailsCard(),
          const SizedBox(height: 16),
          if (_suggestRefraction) ...[
            VCard(
              borderColor: VColors.purple.withOpacity(0.5),
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => PhoneRefractionScreen(patientName: s.patientName, patientId: s.patientId, age: s.age))),
              child: Row(children: [
                Icon(Icons.blur_on_rounded, color: VColors.purple, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('الخطوة التالية: أرقام النظارة', style: vText(15, weight: FontWeight.w700)),
                    Text('قِس SPH/CYL/AXIS بالهاتف (نقطة البعد) أو استورد نتائج EyeQue', style: vText(12.5, color: VColors.muted)),
                  ]),
                ),
                Icon(Icons.chevron_left_rounded, color: VColors.muted),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          VPrimaryButton(label: 'مشاركة تقرير PDF', icon: Icons.picture_as_pdf_rounded, busy: _sharing, onPressed: _pdf),
          const SizedBox(height: 10),
          VSecondaryButton(
            label: 'إعادة الفحص',
            icon: Icons.replay_rounded,
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                  builder: (_) => AcuitySetupScreen(mode: s.mode, patientName: s.patientName, patientId: s.patientId, age: s.age)),
            ),
          ),
          const VDisclaimer(),
        ],
      ),
    );
  }

  Widget _eyeCard(EyeAcuityResult? e) {
    if (e == null) return const VCard(child: SizedBox(height: 120));
    final sev = VisionInterpreter.eyeSeverity(e, s.mode);
    final c = VColors.severity(sev);
    return VCard(
      borderColor: c.withOpacity(0.5),
      child: Column(children: [
        Text('${e.eye.ar} · ${e.eye.code}', style: vText(13, color: VColors.muted)),
        const SizedBox(height: 6),
        Text(e.displaySnellen6, style: vText(30, weight: FontWeight.w800, color: c)),
        Text('${e.displaySnellen20}  ·  logMAR ${e.displayLogMAR}', style: vText(12.5, color: VColors.text)),
        if (!e.offChart)
          Text('عشري ${AcuityMath.decimal(e.logMAR!).toStringAsFixed(2)}', style: vText(12, color: VColors.muted)),
        if (s.mode == AcuityMode.near && !e.offChart)
          Text('≈ ${AcuityMath.nearMUnits(e.logMAR!)} على 40 سم', style: vText(12, color: VColors.muted)),
        if (e.pinholeDone) ...[
          Divider(color: VColors.border),
          Text('مع الثقب: ${e.pinholeOffChart ? 'بدون تحسن' : AcuityMath.snellen6(e.pinholeLogMAR!)}',
              style: vText(13, weight: FontWeight.w700, color: (e.pinholeGain ?? 0) >= 0.2 ? VColors.green : VColors.orange)),
          if (e.pinholeGain != null)
            Text('التحسن ${(e.pinholeGain! / 0.1).round()} سطر', style: vText(12, color: VColors.muted)),
        ],
      ]),
    );
  }

  Widget _whoCard() {
    final cat = s.whoCategory;
    final c = cat == WhoCategory.none ? VColors.green : (cat == WhoCategory.mild ? VColors.orange : VColors.red);
    return VCard(
      borderColor: c.withOpacity(0.4),
      child: Row(children: [
        Icon(Icons.public_rounded, color: c, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('تصنيف منظمة الصحة العالمية (العين الأفضل)', style: vText(12.5, color: VColors.muted)),
            Text(cat.ar, style: vText(17, weight: FontWeight.w800, color: c)),
            Text(cat.range, style: vText(12.5)),
          ]),
        ),
      ]),
    );
  }

  Widget _detailsCard() {
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('تفاصيل الفحص', style: vText(15, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        VInfoRow('التاريخ', DateFormat('yyyy/MM/dd – HH:mm').format(s.createdAt)),
        if (s.patientName != null) VInfoRow('المفحوص', s.patientName!),
        if (s.age != null) VInfoRow('العمر', '${s.age} سنة'),
        VInfoRow('النظارة', s.withCorrection ? 'بالنظارة/العدسات' : 'بدون نظارة'),
        VInfoRow('الرموز', s.optotype.ar),
        if (s.mode == AcuityMode.distance) VInfoRow('طريقة الإجابة', s.responseMode.ar),
        VInfoRow('المسافة المطلوبة', '${(s.targetDistanceMm / 1000).toStringAsFixed(2)} م'),
        VInfoRow('ضبط المسافة', s.liveDistance ? 'تلقائي بالكاميرا' : 'ثابت'),
        ...s.eyes.where((e) => e.meanDistanceMm != null).map((e) =>
            VInfoRow('المسافة المقاسة (${e.eye.code})', '${(e.meanDistanceMm! / 1000).toStringAsFixed(2)} م')),
        ...s.eyes.map((e) => VInfoRow('عدد الأحرف (${e.eye.code})', '${e.trials} · ${e.durationSec} ث')),
        VInfoRow('الجهاز', s.screenSummary),
        const SizedBox(height: 8),
        ...s.eyes.map((e) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                Text('${e.eye.code}:', style: vText(12, color: VColors.muted)),
                ...e.lines.map((l) => VChip('${AcuityMath.snellen6(l.logMAR)}  ${l.correct}/${l.shown}',
                    color: l.correct >= 3 ? VColors.green : VColors.red)),
              ]),
            )),
      ]),
    );
  }
}
