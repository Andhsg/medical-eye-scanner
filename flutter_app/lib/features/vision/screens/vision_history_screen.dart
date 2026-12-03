import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../models/vision_models.dart';
import '../services/vision_report_service.dart';
import '../services/vision_repository.dart';
import '../widgets/trend_chart.dart';
import '../widgets/vision_ui.dart';
import 'acuity_result_screen.dart';

class VisionHistoryScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  const VisionHistoryScreen({super.key, this.patientName, this.patientId});

  @override
  State<VisionHistoryScreen> createState() => _VisionHistoryScreenState();
}

class _VisionHistoryScreenState extends State<VisionHistoryScreen> {
  List<VisionRecord> _all = [];
  VisionRecordType? _filter;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = (await VisionRepository.instance.list(patient: widget.patientName, patientId: widget.patientId))
        .where((r) => r.type != VisionRecordType.validationPair)
        .toList();
    if (!mounted) return;
    setState(() {
      _all = l;
      _loading = false;
    });
  }

  List<VisionRecord> get _shown => _filter == null ? _all : _all.where((r) => r.type == _filter).toList();

  List<TrendSeries> _trend() {
    final right = <TrendPoint>[];
    final left = <TrendPoint>[];
    for (final r in _all.where((r) => r.type == VisionRecordType.acuityDistance)) {
      final s = AcuitySession.fromJson(r.payload);
      final od = s.eye(EyeSide.right);
      final os = s.eye(EyeSide.left);
      if (od != null) right.add(TrendPoint(s.createdAt, od.effectiveLogMAR));
      if (os != null) left.add(TrendPoint(s.createdAt, os.effectiveLogMAR));
    }
    return [
      TrendSeries('اليمنى OD', VColors.cyan, right),
      TrendSeries('اليسرى OS', VColors.purple, left),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return VScaffold(
      title: 'سجل قياس النظر',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  VCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('تطور حدة الإبصار البعيد (logMAR — الأعلى أفضل)', style: vText(14, weight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      LogMarTrendChart(series: _trend()),
                      Text('الخط البرتقالي = حد 6/12', style: vText(11, color: VColors.muted)),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      _chip(null, 'الكل'),
                      ...VisionRecordType.values
                          .where((t) => t != VisionRecordType.validationPair)
                          .map((t) => _chip(t, t.ar)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (_shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(30),
                      child: Center(child: Text('لا توجد نتائج بعد', style: vText(14, color: VColors.muted))),
                    ),
                  ..._shown.map(_tile),
                ],
              ),
            ),
    );
  }

  Widget _chip(VisionRecordType? t, String label) {
    final sel = _filter == t;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: ChoiceChip(
        selected: sel,
        onSelected: (_) => setState(() => _filter = t),
        label: Text(label, style: vText(12.5, color: sel ? Colors.white : VColors.text)),
        selectedColor: VColors.blue,
        backgroundColor: VColors.card,
      ),
    );
  }

  String _summary(VisionRecord r) {
    try {
      switch (r.type) {
        case VisionRecordType.acuityDistance:
        case VisionRecordType.acuityNear:
          final s = AcuitySession.fromJson(r.payload);
          return s.eyes.map((e) => '${e.eye.code} ${e.displaySnellen6}').join('  ·  ');
        case VisionRecordType.refraction:
        case VisionRecordType.phoneRefraction:
          final x = RefractionRecord.fromJson(r.payload);
          return 'OD ${x.right.formatted}\nOS ${x.left.formatted}';
        case VisionRecordType.amsler:
          final eyes = ((r.payload['eyes'] as List?) ?? const [])
              .map((e) => AmslerEyeResult.fromJson(Map<String, dynamic>.from(e as Map)));
          return eyes.map((e) => '${e.eye.code} ${e.abnormal ? 'تشوّه' : 'طبيعي'}').join('  ·  ');
        case VisionRecordType.astigmatism:
          final eyes = ((r.payload['eyes'] as List?) ?? const [])
              .map((e) => AstigmatismEyeResult.fromJson(Map<String, dynamic>.from(e as Map)));
          return eyes.map((e) => '${e.eye.code} ${e.suspected ? 'محور ~${e.estimatedAxis}°' : 'طبيعي'}').join('  ·  ');
        case VisionRecordType.contrast:
          final eyes = ((r.payload['eyes'] as List?) ?? const [])
              .map((e) => ContrastEyeResult.fromJson(Map<String, dynamic>.from(e as Map)));
          return eyes.map((e) => '${e.eye.code} ${e.logCS.toStringAsFixed(2)} logCS').join('  ·  ');
        case VisionRecordType.colorVision:
          final c = ColorVisionResult.fromJson(r.payload);
          if (c.invalid) return 'غير صالح (لوحة التجربة)';
          return 'أحمر–أخضر ${c.rgCorrect}/${c.rgTotal}  ·  أزرق–أصفر ${c.tritanCorrect}/${c.tritanTotal}';
        case VisionRecordType.validationPair:
          final v = ValidationPair.fromJson(r.payload);
          return '${v.eye.code} تطبيق ${v.appLogMAR.toStringAsFixed(2)} / لوحة ${v.chartLogMAR.toStringAsFixed(2)}';
      }
    } catch (_) {
      return '—';
    }
    // ignore: dead_code
    return '—';
  }

  Widget _tile(VisionRecord r) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: VCard(
        onTap: () => _open(r),
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(r.type.ar, style: vText(14, weight: FontWeight.w700)),
                const SizedBox(width: 8),
                if (r.patientName != null) VChip(r.patientName!, color: VColors.muted),
              ]),
              const SizedBox(height: 4),
              Text(_summary(r), style: vText(13, color: VColors.cyan)),
              Text(DateFormat('yyyy/MM/dd – HH:mm').format(r.createdAt), style: vText(11.5, color: VColors.muted)),
            ]),
          ),
          PopupMenuButton<String>(
            color: VColors.card,
            icon: Icon(Icons.more_vert_rounded, color: VColors.muted),
            onSelected: (v) async {
              if (v == 'pdf') await _pdf(r);
              if (v == 'del') {
                final ok = await vConfirm(context, 'حذف النتيجة؟', 'لا يمكن التراجع عن الحذف.', ok: 'حذف');
                if (ok) {
                  await VisionRepository.instance.delete(r.id);
                  await _load();
                }
              }
            },
            itemBuilder: (_) => [
              if (r.type == VisionRecordType.acuityDistance ||
                  r.type == VisionRecordType.acuityNear ||
                  r.type == VisionRecordType.refraction ||
                  r.type == VisionRecordType.phoneRefraction)
                PopupMenuItem(value: 'pdf', child: Text('تقرير PDF', style: vText(13))),
              PopupMenuItem(value: 'del', child: Text('حذف', style: vText(13, color: VColors.red))),
            ],
          ),
        ]),
      ),
    );
  }

  void _open(VisionRecord r) {
    if (r.type == VisionRecordType.acuityDistance || r.type == VisionRecordType.acuityNear) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AcuityResultScreen(session: AcuitySession.fromJson(r.payload), savedId: r.id)),
      );
      return;
    }
    final recs = ((r.payload['recommendations'] as List?) ?? const [])
        .map((e) => VisionRecommendation.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    showModalBottomSheet(
      context: context,
      backgroundColor: VColors.bg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (_, ctrl) => ListView(controller: ctrl, padding: const EdgeInsets.all(16), children: [
            Text(r.type.ar, style: vText(18, weight: FontWeight.w800)),
            Text(DateFormat('yyyy/MM/dd – HH:mm').format(r.createdAt), style: vText(12, color: VColors.muted)),
            const SizedBox(height: 10),
            VCard(child: Text(_summary(r), style: vText(15, color: VColors.cyan, weight: FontWeight.w700, height: 1.6))),
            const SizedBox(height: 12),
            if (recs.isEmpty) Text('لا توجد توصيات محفوظة لهذه النتيجة.', style: vText(13, color: VColors.muted)),
            ...recs.map((x) => VRecommendationTile(x)),
          ]),
        ),
      ),
    );
  }

  Future<void> _pdf(VisionRecord r) async {
    try {
      if (r.type == VisionRecordType.refraction || r.type == VisionRecordType.phoneRefraction) {
        final x = RefractionRecord.fromJson(r.payload);
        await VisionReportService.share(await VisionReportService.buildRefraction(x), 'refraction.pdf');
      } else {
        final s = AcuitySession.fromJson(r.payload);
        await VisionReportService.share(await VisionReportService.buildAcuity(s), 'vision_${s.mode.code}.pdf');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إنشاء التقرير: $e', style: vText(13))));
      }
    }
  }
}
