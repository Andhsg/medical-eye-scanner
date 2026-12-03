import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../models/vision_models.dart';
import '../services/eyeque_parser.dart';
import '../services/vision_interpreter.dart';
import '../services/vision_report_service.dart';
import '../services/vision_repository.dart';
import '../widgets/vision_ui.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// أرقام النظارة — EyeQue VisionCheck 2 import
/// No direct connection (EyeQue offers no public SDK and its app is iPhone-only):
/// the user tests on the EyeQue app, then imports the EyeGlass Numbers here.
/// ═══════════════════════════════════════════════════════════════════════════
class EyeQueScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  const EyeQueScreen({super.key, this.patientName, this.patientId});

  @override
  State<EyeQueScreen> createState() => _EyeQueScreenState();
}

class _EyeQueScreenState extends State<EyeQueScreen> {
  final _r = {for (final k in ['sph', 'cyl', 'axis', 'add']) k: TextEditingController()};
  final _l = {for (final k in ['sph', 'cyl', 'axis', 'add']) k: TextEditingController()};
  final _pd = TextEditingController();
  late final _name = TextEditingController(text: widget.patientName ?? '');
  int _tests = 3;
  DateTime _date = DateTime.now();
  String _source = 'eyeque_manual';
  bool _scanning = false;
  bool _saving = false;
  bool _eyeDiseaseFlag = false;
  List<String> _errors = [];
  List<String> _notes = [];
  RefractionRecord? _saved;

  @override
  void dispose() {
    for (final c in [..._r.values, ..._l.values, _pd, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _scan(ImageSource src) async {
    final picked = await ImagePicker().pickImage(source: src, imageQuality: 95);
    if (picked == null) return;
    setState(() => _scanning = true);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(InputImage.fromFilePath(picked.path));
      final scan = EyeQueTextParser.parse(text.text);
      if (!scan.found) {
        _toast('لم نتعرف على الأرقام. صوّر شاشة النتائج بوضوح أو أدخلها يدوياً.');
      } else {
        setState(() {
          for (final e in scan.right.entries) {
            _r[e.key]?.text = e.value;
          }
          for (final e in scan.left.entries) {
            _l[e.key]?.text = e.value;
          }
          if (scan.pd != null) _pd.text = scan.pd!;
          _source = 'eyeque_scan';
        });
        _toast('تمت قراءة الأرقام — راجعها جيداً قبل الحفظ');
      }
    } catch (e) {
      _toast('تعذّرت قراءة الصورة: $e');
    } finally {
      await recognizer.close();
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m, style: vText(13))));
  }

  Future<void> _save() async {
    final rv = EyeQueRules.validateEye('العين اليمنى', _r['sph']!.text, _r['cyl']!.text, _r['axis']!.text, _r['add']!.text);
    final lv = EyeQueRules.validateEye('العين اليسرى', _l['sph']!.text, _l['cyl']!.text, _l['axis']!.text, _l['add']!.text);
    final pdErr = EyeQueRules.validatePd(_pd.text);
    final errors = [...rv.$2, ...lv.$2, if (pdErr != null) pdErr];
    final notes = [if (rv.$3 != null) rv.$3!, if (lv.$3 != null) lv.$3!];
    setState(() {
      _errors = errors;
      _notes = notes;
    });
    if (errors.isNotEmpty || rv.$1 == null || lv.$1 == null) return;

    setState(() => _saving = true);
    final right = rv.$1!;
    final left = lv.$1!;
    final pdText = _pd.text.trim();
    final patient = _name.text.trim().isEmpty ? null : _name.text.trim();

    // consistency check with the latest distance acuity of the same person
    EyeAcuityResult? accR;
    EyeAcuityResult? accL;
    var accWithCorrection = true;
    try {
      final last = await VisionRepository.instance.latest(VisionRecordType.acuityDistance, patient: patient);
      if (last != null) {
        final s = AcuitySession.fromJson(last.payload);
        accR = s.eye(EyeSide.right);
        accL = s.eye(EyeSide.left);
        accWithCorrection = s.withCorrection;
      }
    } catch (_) {}

    final recs = VisionInterpreter.forRefraction(
      right,
      left,
      recentRight: accR,
      recentLeft: accL,
      recentWithCorrection: accWithCorrection,
    );
    if (_tests < 3) {
      recs.insert(
        0,
        const VisionRecommendation(
          'عدد القراءات قليل',
          'توصي EyeQue بإجراء ثلاثة اختبارات على الأقل للحصول على أرقام ثابتة.',
          VisionSeverity.watch,
        ),
      );
    }
    if (_eyeDiseaseFlag) {
      recs.insert(
        0,
        const VisionRecommendation(
          'الجهاز غير مناسب مع وجود مرض في العين',
          'لا يُنصح باستخدام EyeQue عند وجود حالة مرضية تؤثر على العين. اعتمد على فحص طبيب العيون.',
          VisionSeverity.urgent,
        ),
      );
    }

    final record = RefractionRecord(
      right: right,
      left: left,
      pdMm: pdText.isEmpty ? null : EyeQueRules.parseNum(pdText),
      source: _source,
      testsCount: _tests,
      testDate: _date,
      patientName: patient,
      recommendations: recs,
    );
    try {
      await VisionRepository.instance.save(VisionRecordType.refraction, record.toJson(),
          patientName: patient, patientId: widget.patientId);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = record;
    });
  }

  Future<void> _pdf() async {
    final r = _saved;
    if (r == null) return;
    final bytes = await VisionReportService.buildRefraction(r);
    await VisionReportService.share(bytes, 'refraction_${DateFormat('yyyyMMdd').format(r.testDate)}.pdf');
  }

  @override
  Widget build(BuildContext context) {
    return VScaffold(
      title: 'أرقام النظارة — EyeQue',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: _saved != null ? _resultSection() : _formSection(),
      ),
    );
  }

  // ─────────────────────────── form ───────────────────────────

  List<Widget> _formSection() => [
        VCard(
          gradient: const LinearGradient(colors: [Color(0xFF2A1450), Color(0xFF161B22)]),
          borderColor: VColors.purple.withOpacity(0.4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.blur_on_rounded, color: VColors.purple, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text('EyeQue VisionCheck 2', style: vText(17, weight: FontWeight.w800))),
            ]),
            const SizedBox(height: 8),
            Text(
              'جهاز بصري صغير يُركّب على الهاتف ويقيس قصر النظر وطوله والاستجماتيزم، ويعطي SPH وCYL وAXIS (وADD للقراءة). '
              'إن كان لديك الجهاز: أجرِ الفحص بتطبيقه ثم استورد الأرقام هنا (بلا أي ربط بموقع أو خادم). وإن لم يكن لديك فاستخدم قياس أرقام النظارة بالهاتف.',
              style: vText(13, height: 1.6),
            ),
            const SizedBox(height: 10),
            _howStep('1', 'أجرِ الفحص في تطبيق VisionCheck 2 (يُفضَّل 3 اختبارات أو أكثر).'),
            _howStep('2', 'افتح شاشة النتائج (EyeGlass Numbers).'),
            _howStep('3', 'صوّرها هنا أو أدخل الأرقام يدوياً، ثم راجعها واحفظ.'),
          ]),
        ),
        const SizedBox(height: 12),
        _suitabilityCard(),
        const SizedBox(height: 16),
        const VSectionTitle('استيراد النتائج'),
        Row(children: [
          Expanded(
            child: VSecondaryButton(
              label: 'تصوير الشاشة',
              icon: Icons.document_scanner_rounded,
              onPressed: _scanning ? null : () => _scan(ImageSource.camera),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: VSecondaryButton(
              label: 'من صورة محفوظة',
              icon: Icons.photo_library_rounded,
              onPressed: _scanning ? null : () => _scan(ImageSource.gallery),
            ),
          ),
        ]),
        if (_scanning) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
        const SizedBox(height: 16),
        _eyeForm('العين اليمنى (OD)', _r),
        const SizedBox(height: 12),
        _eyeForm('العين اليسرى (OS)', _l),
        const SizedBox(height: 12),
        VCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: _numField(_pd, 'PD (ملم) اختياري')),
              const SizedBox(width: 10),
              Expanded(child: _numField(_name, 'اسم المفحوص', number: false)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Text('عدد الاختبارات', style: vText(13, color: VColors.muted)),
              const Spacer(),
              IconButton(onPressed: _tests > 1 ? () => setState(() => _tests--) : null, icon: const Icon(Icons.remove_circle_outline)),
              Text('$_tests', style: vText(16, weight: FontWeight.w700)),
              IconButton(onPressed: _tests < 10 ? () => setState(() => _tests++) : null, icon: const Icon(Icons.add_circle_outline)),
            ]),
            Row(children: [
              Text('تاريخ الفحص', style: vText(13, color: VColors.muted)),
              const Spacer(),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2018),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => _date = d);
                },
                child: Text(DateFormat('yyyy/MM/dd').format(_date), style: vText(14, color: VColors.cyan)),
              ),
            ]),
          ]),
        ),
        if (_notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          ..._notes.map((n) => Text('ℹ️ $n', style: vText(12.5, color: VColors.cyan))),
        ],
        if (_errors.isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            borderColor: VColors.red.withOpacity(0.5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _errors.map((e) => Text('• $e', style: vText(13, color: VColors.red))).toList(),
            ),
          ),
        ],
        const SizedBox(height: 16),
        VPrimaryButton(label: 'تحقق واحفظ', icon: Icons.verified_rounded, busy: _saving, onPressed: _save),
        const VDisclaimer(text: 'أرقام EyeQue (EyeGlass Numbers) ليست وصفة طبية ولا تغني عن فحص العين الشامل.'),
      ];

  Widget _howStep(String n, String t) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$n.', style: vText(13, color: VColors.purple, weight: FontWeight.w800)),
          const SizedBox(width: 6),
          Expanded(child: Text(t, style: vText(13, height: 1.5))),
        ]),
      );

  Widget _suitabilityCard() {
    return VCard(
      borderColor: VColors.amber.withOpacity(0.35),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('هل الجهاز مناسب لهذا الشخص؟', style: vText(14.5, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        _fit('العمر 25 سنة فأكثر'),
        _fit('SPH بين +8.00 و−10.00، وCYL حتى −4.00 تقريباً'),
        _fit('يميّز الأحمر من الأخضر، ولا يعاني حساسية من الضوء'),
        _fit('لا يحتاج منشوراً (Prism)'),
        CheckboxListTile(
          value: _eyeDiseaseFlag,
          onChanged: (v) => setState(() => _eyeDiseaseFlag = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: VColors.red,
          title: Text('يوجد مرض في العين (مثلاً اكتشفه فحص الذكاء الاصطناعي)', style: vText(13)),
        ),
      ]),
    );
  }

  Widget _fit(String t) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          Icon(Icons.check_rounded, size: 16, color: VColors.amber),
          const SizedBox(width: 6),
          Expanded(child: Text(t, style: vText(12.5))),
        ]),
      );

  Widget _eyeForm(String title, Map<String, TextEditingController> c) {
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: vText(15, weight: FontWeight.w700)),
        const SizedBox(height: 10),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            Expanded(child: _numField(c['sph']!, 'SPH', signed: true)),
            const SizedBox(width: 8),
            Expanded(child: _numField(c['cyl']!, 'CYL', signed: true)),
            const SizedBox(width: 8),
            Expanded(child: _numField(c['axis']!, 'AXIS°')),
            const SizedBox(width: 8),
            Expanded(child: _numField(c['add']!, 'ADD', signed: true)),
          ]),
        ),
      ]),
    );
  }

  Widget _numField(TextEditingController c, String label, {bool signed = false, bool number = true}) {
    return TextField(
      controller: c,
      keyboardType: number ? TextInputType.numberWithOptions(decimal: true, signed: signed) : TextInputType.text,
      textAlign: TextAlign.center,
      style: vText(15, weight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: vText(12, color: VColors.muted),
        isDense: true,
        filled: true,
        fillColor: VColors.cardHi,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VColors.border)),
      ),
    );
  }

  // ─────────────────────────── result ───────────────────────────

  List<Widget> _resultSection() {
    final r = _saved!;
    return [
      Row(children: [
        Icon(Icons.cloud_done_rounded, color: VColors.green, size: 18),
        const SizedBox(width: 6),
        Text('تم حفظ الأرقام في السجل', style: vText(12.5, color: VColors.green)),
      ]),
      const SizedBox(height: 10),
      VCard(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Table(
            columnWidths: const {0: FlexColumnWidth(1.3)},
            children: [
              _row(['', 'SPH', 'CYL', 'AXIS', 'ADD'], header: true),
              _row(['OD', _f(r.right.sph), r.right.cyl == 0 ? 'DS' : _f(r.right.cyl), r.right.cyl == 0 ? '—' : '${r.right.axis}°',
                  r.right.add != null ? _f(r.right.add!) : '—']),
              _row(['OS', _f(r.left.sph), r.left.cyl == 0 ? 'DS' : _f(r.left.cyl), r.left.cyl == 0 ? '—' : '${r.left.axis}°',
                  r.left.add != null ? _f(r.left.add!) : '—']),
            ],
          ),
        ),
      ),
      if (r.pdMm != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('PD: ${r.pdMm!.toStringAsFixed(1)} ملم', style: vText(13)),
        ),
      const SizedBox(height: 14),
      const VSectionTitle('التفسير'),
      ...r.recommendations.map((x) => VRecommendationTile(x)),
      const SizedBox(height: 10),
      VPrimaryButton(label: 'مشاركة تقرير PDF', icon: Icons.picture_as_pdf_rounded, onPressed: _pdf),
      const SizedBox(height: 10),
      VSecondaryButton(label: 'إدخال جديد', icon: Icons.edit_rounded, onPressed: () => setState(() => _saved = null)),
      const VDisclaimer(),
    ];
  }

  static String _f(double v) => (v > 0 ? '+' : '') + v.toStringAsFixed(2);

  TableRow _row(List<String> cells, {bool header = false}) => TableRow(
        children: cells
            .map((t) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(t,
                      textAlign: TextAlign.center,
                      style: vText(header ? 12 : 16,
                          color: header ? VColors.muted : VColors.text, weight: header ? FontWeight.w600 : FontWeight.w800)),
                ))
            .toList(),
      );
}
