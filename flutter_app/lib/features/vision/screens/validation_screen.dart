import 'package:flutter/material.dart';

import '../models/vision_models.dart';
import '../services/vision_math.dart';
import '../services/vision_report_service.dart';
import '../services/vision_repository.dart';
import '../widgets/vision_ui.dart';

/// Clinical validation mode: print an exact-size reference chart, test the same
/// people with the chart and with the app, and get Bland–Altman agreement
/// statistics — real evidence for the "assumptions & evidence" section.
class ValidationScreen extends StatefulWidget {
  const ValidationScreen({super.key});

  @override
  State<ValidationScreen> createState() => _ValidationScreenState();
}

class _ValidationScreenState extends State<ValidationScreen> {
  List<VisionRecord> _records = [];
  final _code = TextEditingController();
  final _app = TextEditingController();
  EyeSide _eye = EyeSide.right;
  double _chartLine = 0.0;
  int _missed = 0;
  bool _busy = false;
  double _chartDistance = 3000;

  List<ValidationPair> get _pairs => _records.map((r) => ValidationPair.fromJson(r.payload)).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    _app.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await VisionRepository.instance.list(type: VisionRecordType.validationPair, limit: 1000);
    if (mounted) setState(() => _records = l);
  }

  Future<void> _fillFromLatest() async {
    final last = await VisionRepository.instance.latest(VisionRecordType.acuityDistance);
    if (last == null) return;
    final s = AcuitySession.fromJson(last.payload);
    final e = s.eye(_eye);
    if (e != null && !e.offChart && mounted) {
      setState(() {
        _app.text = e.logMAR!.toStringAsFixed(2);
        if (_code.text.trim().isEmpty && s.patientName != null) _code.text = s.patientName!;
      });
    }
  }

  Future<void> _add() async {
    final app = double.tryParse(_app.text.trim().replaceAll(',', '.'));
    if (_code.text.trim().isEmpty || app == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أدخل رمز المشارك ونتيجة التطبيق', style: vText(13))));
      return;
    }
    final chart = double.parse((_chartLine + 0.02 * _missed).toStringAsFixed(2));
    final pair = ValidationPair(_code.text.trim(), _eye, app, chart);
    await VisionRepository.instance.save(VisionRecordType.validationPair, pair.toJson(), patientName: pair.participant);
    _app.clear();
    setState(() => _missed = 0);
    await _load();
  }

  Future<void> _printChart() async {
    setState(() => _busy = true);
    try {
      final bytes = await VisionReportService.buildReferenceChart(_chartDistance);
      await VisionReportService.share(bytes, 'reference_chart_${(_chartDistance / 1000).toStringAsFixed(0)}m.pdf');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _report() async {
    final pairs = _pairs;
    final bytes = await VisionReportService.buildValidation(pairs, AgreementStats.of(pairs));
    await VisionReportService.share(bytes, 'validation_report.pdf');
  }

  @override
  Widget build(BuildContext context) {
    final pairs = _pairs;
    final st = AgreementStats.of(pairs);
    return VScaffold(
      title: 'وضع التحقق السريري',
      body: ListView(padding: const EdgeInsets.all(16), children: [
        VCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('لماذا؟', style: vText(15, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              'افحص نفس الأشخاص (10 على الأقل) باللوحة المطبوعة وبالتطبيق، ثم احصل على متوسط الفرق وحدود الاتفاق 95% (Bland–Altman). '
              'هذه النتيجة دليل حقيقي على دقة التطبيق.',
              style: vText(13, height: 1.6),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        const VSectionTitle('1) اطبع اللوحة المرجعية', sub: 'بمقياس 100% — تحقق من مسطرة 10 سم على الورقة'),
        Row(children: [
          for (final d in const [3000.0, 2000.0])
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(
                selected: _chartDistance == d,
                onSelected: (_) => setState(() => _chartDistance = d),
                label: Text('${(d / 1000).toStringAsFixed(0)} م', style: vText(13, color: _chartDistance == d ? Colors.white : VColors.text)),
                selectedColor: VColors.blue,
                backgroundColor: VColors.card,
              ),
            ),
          const Spacer(),
          SizedBox(width: 150, child: VSecondaryButton(label: 'PDF اللوحة', icon: Icons.print_rounded, onPressed: _busy ? null : _printChart)),
        ]),
        const SizedBox(height: 18),
        const VSectionTitle('2) سجّل المقارنة'),
        VCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: _field(_code, 'رمز المشارك')),
              const SizedBox(width: 8),
              DropdownButton<EyeSide>(
                value: _eye,
                dropdownColor: VColors.card,
                items: const [EyeSide.right, EyeSide.left]
                    .map((e) => DropdownMenuItem(value: e, child: Text(e.code, style: vText(14))))
                    .toList(),
                onChanged: (v) => setState(() => _eye = v ?? EyeSide.right),
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _field(_app, 'نتيجة التطبيق (logMAR)', number: true)),
              TextButton(onPressed: _fillFromLatest, child: Text('من آخر فحص', style: vText(12.5, color: VColors.cyan))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Text('آخر سطر قرأه باللوحة:', style: vText(13, color: VColors.muted)),
              const Spacer(),
              DropdownButton<double>(
                value: _chartLine,
                dropdownColor: VColors.card,
                items: AcuityMath.ladder
                    .where((l) => l >= -0.2)
                    .map((l) => DropdownMenuItem(value: l, child: Text('${AcuityMath.snellen6(l)} (${l.toStringAsFixed(1)})', style: vText(13))))
                    .toList(),
                onChanged: (v) => setState(() => _chartLine = v ?? 0),
              ),
            ]),
            Row(children: [
              Text('أحرف أخطأها في ذلك السطر:', style: vText(13, color: VColors.muted)),
              const Spacer(),
              IconButton(onPressed: _missed > 0 ? () => setState(() => _missed--) : null, icon: const Icon(Icons.remove_circle_outline)),
              Text('$_missed', style: vText(16, weight: FontWeight.w700)),
              IconButton(onPressed: _missed < 4 ? () => setState(() => _missed++) : null, icon: const Icon(Icons.add_circle_outline)),
            ]),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('نتيجة اللوحة = ${(_chartLine + 0.02 * _missed).toStringAsFixed(2)} logMAR', style: vText(12.5, color: VColors.cyan)),
            ),
            const SizedBox(height: 10),
            VPrimaryButton(label: 'إضافة', icon: Icons.add_rounded, onPressed: _add),
          ]),
        ),
        const SizedBox(height: 18),
        const VSectionTitle('3) النتائج'),
        if (st == null)
          Text('أضف قياسين على الأقل لعرض الإحصاءات.', style: vText(13, color: VColors.muted))
        else
          VCard(
            borderColor: VColors.green.withOpacity(0.4),
            child: Column(children: [
              VInfoRow('عدد القياسات', '${st.n}'),
              VInfoRow('متوسط الفرق (التطبيق − اللوحة)', '${st.bias.toStringAsFixed(3)} logMAR'),
              VInfoRow('الانحراف المعياري', st.sd.toStringAsFixed(3)),
              VInfoRow('حدود الاتفاق 95%', '${st.loaLow.toStringAsFixed(2)} → ${st.loaHigh.toStringAsFixed(2)}'),
              VInfoRow('ضمن ±0.1 (سطر واحد)', '${(st.within01 * 100).round()}%'),
              VInfoRow('ضمن ±0.2 (سطران)', '${(st.within02 * 100).round()}%'),
            ]),
          ),
        const SizedBox(height: 10),
        ...pairs.take(30).map((p) => ListTile(
              dense: true,
              title: Text('${p.participant} · ${p.eye.code}', style: vText(13.5)),
              trailing: Text('${p.appLogMAR.toStringAsFixed(2)} / ${p.chartLogMAR.toStringAsFixed(2)}  (${p.diff >= 0 ? '+' : ''}${p.diff.toStringAsFixed(2)})',
                  style: vText(13, color: p.diff.abs() <= 0.1 ? VColors.green : VColors.orange)),
            )),
        const SizedBox(height: 10),
        if (pairs.isNotEmpty) VPrimaryButton(label: 'تقرير التحقق PDF', icon: Icons.picture_as_pdf_rounded, onPressed: _report),
      ]),
    );
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) => TextField(
        controller: c,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
        style: vText(14),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: vText(12.5, color: VColors.muted),
          isDense: true,
          filled: true,
          fillColor: VColors.cardHi,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
}
