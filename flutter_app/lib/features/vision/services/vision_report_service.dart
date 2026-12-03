import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/vision_models.dart';
import 'vision_math.dart';

/// Arabic PDF reports for vision tests (shareable referral document).
class VisionReportService {
  VisionReportService._();

  static Future<pw.ThemeData> _theme() async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'));
    pw.Font bold;
    try {
      bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansArabic-Bold.ttf'));
    } catch (_) {
      bold = regular;
    }
    return pw.ThemeData.withFont(base: regular, bold: bold);
  }

  static PdfColor _sevColor(VisionSeverity s) {
    switch (s) {
      case VisionSeverity.normal:
        return PdfColor.fromHex('#2E7D32');
      case VisionSeverity.watch:
        return PdfColor.fromHex('#F9A825');
      case VisionSeverity.refer:
        return PdfColor.fromHex('#EF6C00');
      case VisionSeverity.urgent:
        return PdfColor.fromHex('#C62828');
    }
  }

  static pw.Widget _header(String title, DateTime date, String? patient) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex('#1A237E'),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Medical Eye Scanner — الفاحص الذكي للعين',
                  style: pw.TextStyle(color: PdfColors.white, fontSize: 10)),
              pw.SizedBox(height: 4),
              pw.Text(title, style: pw.TextStyle(color: PdfColors.white, fontSize: 18, fontWeight: pw.FontWeight.bold)),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(DateFormat('yyyy/MM/dd  HH:mm').format(date),
                  style: pw.TextStyle(color: PdfColors.white, fontSize: 10)),
              if (patient != null && patient.isNotEmpty)
                pw.Text('المريض: $patient', style: pw.TextStyle(color: PdfColors.white, fontSize: 10)),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _recs(List<VisionRecommendation> recs) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text('التفسير والتوصيات', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        ...recs.map((r) => pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 6),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border(right: pw.BorderSide(color: _sevColor(r.severity), width: 4)),
                color: PdfColor.fromHex('#F5F7FA'),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(r.title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
                  pw.SizedBox(height: 2),
                  pw.Text(r.detail, style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
            )),
      ],
    );
  }

  static pw.Widget _disclaimer() => pw.Container(
        margin: const pw.EdgeInsets.only(top: 12),
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
        child: pw.Text(
          'هذا التقرير ناتج عن أداة فحص (Screening) ولا يُعد تشخيصاً طبياً أو وصفة نظارة. '
          'يُرجى مراجعة مختص العيون لتأكيد النتائج.',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      );

  static Future<Uint8List> buildAcuity(AcuitySession s) async {
    final theme = await _theme();
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => [
        _header(s.mode.ar, s.createdAt, s.patientName),
        pw.SizedBox(height: 14),
        pw.Text(
          'طريقة الفحص: حرف E المتقلب، مقياس logMAR مع حساب كل حرف، '
          'المسافة ${(s.targetDistanceMm / 1000).toStringAsFixed(2)} م'
          '${s.liveDistance ? ' مع ضبط تلقائي للمسافة بالكاميرا' : ''}، '
          '${s.withCorrection ? 'بالنظارة/العدسات' : 'بدون نظارة'}.',
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.Text('الجهاز: ${s.screenSummary}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 10),
          headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#E8EAF6')),
          cellAlignment: pw.Alignment.center,
          headers: ['العين', 'logMAR', 'Snellen (م)', 'Snellen (قدم)', 'مع الثقب', 'المسافة المقاسة'],
          data: s.eyes
              .map((e) => [
                    '${e.eye.ar} (${e.eye.code})',
                    e.displayLogMAR,
                    e.displaySnellen6,
                    e.displaySnellen20,
                    e.pinholeDone
                        ? (e.pinholeOffChart ? '> ${e.topLevel.toStringAsFixed(1)}' : AcuityMath.formatLogMAR(e.pinholeLogMAR!))
                        : '—',
                    e.meanDistanceMm != null ? '${(e.meanDistanceMm! / 1000).toStringAsFixed(2)} م' : '—',
                  ])
              .toList(),
        ),
        pw.SizedBox(height: 10),
        if (s.mode == AcuityMode.distance)
          pw.Text('تصنيف منظمة الصحة العالمية (العين الأفضل): ${s.whoCategory.ar} — ${s.whoCategory.range}',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 12),
        _recs(s.recommendations),
        _disclaimer(),
      ],
    ));
    return doc.save();
  }

  static Future<Uint8List> buildRefraction(RefractionRecord r) async {
    final theme = await _theme();
    final doc = pw.Document();
    String f(double v) => (v > 0 ? '+' : '') + v.toStringAsFixed(2);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => [
        _header(r.source == 'phone_farpoint' ? 'أرقام النظارة — قياس تقديري بالهاتف' : 'أرقام النظارة — EyeQue VisionCheck 2',
            r.testDate, r.patientName),
        pw.SizedBox(height: 14),
        pw.Text(
          r.source == 'phone_farpoint'
              ? 'الطريقة: نقطة البعد (Far point) بقياس المسافة بالكاميرا الأمامية، قوة مستوى النظارة (12 ملم)، '
                  'عدد القراءات لكل خط طولي: ${r.testsCount}. القياس تقديري ولا يغني عن فحص الانكسار عند المختص.'
              : 'المصدر: جهاز EyeQue VisionCheck 2 (${r.source == 'eyeque_scan' ? 'مسح شاشة النتائج' : 'إدخال يدوي'})، '
                  'عدد القراءات: ${r.testsCount}.',
          style: const pw.TextStyle(fontSize: 10),
        ),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 11),
          headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#E8EAF6')),
          cellAlignment: pw.Alignment.center,
          headers: ['العين', 'SPH', 'CYL', 'AXIS', 'ADD', 'SE'],
          data: [
            for (final e in [('اليمنى (OD)', r.right), ('اليسرى (OS)', r.left)])
              [
                e.$1,
                f(e.$2.sph),
                e.$2.cyl == 0 ? 'DS' : f(e.$2.cyl),
                e.$2.cyl == 0 ? '—' : '${e.$2.axis}°',
                e.$2.add != null ? f(e.$2.add!) : '—',
                f(e.$2.sphericalEquivalent),
              ],
          ],
        ),
        if (r.pdMm != null) pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Text('المسافة بين الحدقتين PD: ${r.pdMm!.toStringAsFixed(1)} ملم', style: const pw.TextStyle(fontSize: 10)),
        ),
        pw.SizedBox(height: 12),
        _recs(r.recommendations),
        _disclaimer(),
      ],
    ));
    return doc.save();
  }

  /// Printable tumbling-E reference chart at real size for [distanceMm]
  /// (used to validate the app against a physical chart). Print at 100 % scale.
  static Future<Uint8List> buildReferenceChart(double distanceMm) async {
    final theme = await _theme();
    final doc = pw.Document();
    final rng = <int>[0, 1, 2, 3, 1, 3, 0, 2, 3, 0, 2, 1, 2, 0, 3, 1, 0, 3, 1, 2];
    var k = 0;
    const usableMm = 180.0;
    final lines = <pw.Widget>[];
    for (final l in AcuityMath.ladder) {
      if (l < -0.1 - 1e-9) break;
      final size = AcuityMath.optotypeHeightMm(l, distanceMm);
      if (size < 1.2) break; // below reliable laser-print resolution
      final n = ((usableMm / size + 1) / 2).floor().clamp(1, 5).toInt();
      final es = <pw.Widget>[];
      for (var i = 0; i < n; i++) {
        if (i > 0) es.add(pw.SizedBox(width: size * PdfPageFormat.mm));
        es.add(_pdfE(size, rng[k++ % rng.length]));
      }
      lines.add(pw.Padding(
        padding: pw.EdgeInsets.only(bottom: math.max(size * 0.6, 4.0) * PdfPageFormat.mm),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(
              width: 22 * PdfPageFormat.mm,
              child: pw.Text('${AcuityMath.snellen6(l)}\nlogMAR ${l.toStringAsFixed(1)}',
                  style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
            ),
            pw.Expanded(child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: es)),
          ],
        ),
      ));
    }
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(12 * PdfPageFormat.mm),
      build: (ctx) => [
        pw.Text('لوحة E مرجعية للمقارنة — مسافة ${(distanceMm / 1000).toStringAsFixed(1)} م',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.Text('اطبع بمقياس 100% (بدون "ملاءمة للصفحة"). تحقق أن المسطرة أدناه طولها 10 سم بالضبط.',
            style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 4),
        _ruler(),
        pw.SizedBox(height: 10),
        ...lines,
      ],
    ));
    return doc.save();
  }

  static pw.Widget _ruler() {
    return pw.Container(
      width: 100 * PdfPageFormat.mm,
      height: 6 * PdfPageFormat.mm,
      child: pw.CustomPaint(
        size: const PdfPoint(100 * PdfPageFormat.mm, 6 * PdfPageFormat.mm),
        painter: (PdfGraphics g, PdfPoint size) {
          g.setStrokeColor(PdfColors.black);
          g.setLineWidth(0.5);
          g.drawLine(0, 0, size.x, 0);
          g.strokePath();
          for (var i = 0; i <= 100; i++) {
            final x = i * PdfPageFormat.mm;
            final h = i % 10 == 0 ? 6.0 : (i % 5 == 0 ? 4.0 : 2.0);
            g.drawLine(x, 0, x, h * PdfPageFormat.mm);
          }
          g.strokePath();
        },
      ),
    );
  }

  /// Vector tumbling E: o = 0 right, 1 down, 2 left, 3 up.
  static pw.Widget _pdfE(double sizeMm, int o) {
    final s = sizeMm * PdfPageFormat.mm;
    final u = s / 5;
    // rectangles in grid units (x, y-from-top, w, h) for arms pointing right
    const base = [
      [0, 0, 1, 5],
      [0, 0, 5, 1],
      [0, 2, 5, 1],
      [0, 4, 5, 1],
    ];
    List<double> rot(List<int> r) {
      final x = r[0].toDouble(), y = r[1].toDouble(), w = r[2].toDouble(), h = r[3].toDouble();
      switch (o) {
        case 1: // down: rotate 90° clockwise
          return [5 - y - h, x, h, w];
        case 2: // left: 180°
          return [5 - x - w, 5 - y - h, w, h];
        case 3: // up: 270°
          return [y, 5 - x - w, h, w];
        default:
          return [x, y, w, h];
      }
    }

    return pw.SizedBox(
      width: s,
      height: s,
      child: pw.CustomPaint(
        size: PdfPoint(s, s),
        painter: (PdfGraphics g, PdfPoint size) {
          g.setFillColor(PdfColors.black);
          for (final r in base) {
            final q = rot(r);
            // PDF origin is bottom-left
            g.drawRect(q[0] * u, size.y - (q[1] + q[3]) * u, q[2] * u, q[3] * u);
          }
          g.fillPath();
        },
      ),
    );
  }

  static Future<Uint8List> buildValidation(List<ValidationPair> pairs, AgreementStats? st) async {
    final theme = await _theme();
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => [
        _header('مقارنة التطبيق مع لوحة مطبوعة', DateTime.now(), null),
        pw.SizedBox(height: 12),
        if (st != null)
          pw.Text(
            'عدد القياسات: ${st.n} — متوسط الفرق (التطبيق − اللوحة): ${st.bias.toStringAsFixed(3)} logMAR — '
            'الانحراف المعياري: ${st.sd.toStringAsFixed(3)} — حدود الاتفاق 95%: '
            '${st.loaLow.toStringAsFixed(2)} إلى ${st.loaHigh.toStringAsFixed(2)} — '
            'ضمن ±0.1: ${(st.within01 * 100).round()}% — ضمن ±0.2: ${(st.within02 * 100).round()}%',
            style: const pw.TextStyle(fontSize: 11),
          ),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 10),
          cellAlignment: pw.Alignment.center,
          headers: ['المشارك', 'العين', 'التطبيق', 'اللوحة', 'الفرق'],
          data: pairs
              .map((p) => [
                    p.participant,
                    p.eye.code,
                    p.appLogMAR.toStringAsFixed(2),
                    p.chartLogMAR.toStringAsFixed(2),
                    p.diff.toStringAsFixed(2),
                  ])
              .toList(),
        ),
      ],
    ));
    return doc.save();
  }

  static Future<void> share(Uint8List bytes, String filename) async {
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }
}
