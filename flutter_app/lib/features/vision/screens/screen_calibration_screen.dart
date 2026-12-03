import 'package:flutter/material.dart';

import '../services/screen_profile_service.dart';
import '../widgets/vision_ui.dart';

/// Credit-card calibration (ISO/IEC 7810 ID-1: 85.60 × 53.98 mm).
/// The automatic value is the starting point; the user only fine-tunes it.
class ScreenCalibrationScreen extends StatefulWidget {
  const ScreenCalibrationScreen({super.key});

  @override
  State<ScreenCalibrationScreen> createState() => _ScreenCalibrationScreenState();
}

class _ScreenCalibrationScreenState extends State<ScreenCalibrationScreen> {
  static const double cardW = 85.60;
  static const double cardH = 53.98;

  ScreenProfile? _p;
  double _ppm = 0; // physical px per mm being adjusted
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ScreenProfileService.instance.load(context, refresh: true);
      if (!mounted) return;
      setState(() {
        _p = p;
        _ppm = p.pxPerMm;
      });
    });
  }

  void _nudge(double deltaPercent) =>
      setState(() => _ppm = (_ppm * (1 + deltaPercent / 100)).clamp(3.0, 40.0).toDouble());

  Future<void> _save() async {
    setState(() => _saving = true);
    await ScreenProfileService.instance.saveCardCalibration(context, _ppm);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم حفظ معايرة الشاشة', style: vText(14)), backgroundColor: VColors.green),
    );
    Navigator.pop(context, true);
  }

  Future<void> _reset() async {
    await ScreenProfileService.instance.clearCardCalibration(context);
    final p = ScreenProfileService.instance.cached;
    if (!mounted || p == null) return;
    setState(() {
      _p = p;
      _ppm = p.pxPerMm;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return VScaffold(
      title: 'معايرة الشاشة',
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                VCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('القراءة التلقائية للجهاز', style: vText(15, weight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    VInfoRow('الجهاز', '${p.manufacturer} ${p.model}'),
                    VInfoRow('الدقة', '${p.widthPx} × ${p.heightPx} بكسل'),
                    if (p.xdpi != null) VInfoRow('الكثافة (xdpi / ydpi)', '${p.xdpi!.toStringAsFixed(1)} / ${p.ydpi!.toStringAsFixed(1)}'),
                    VInfoRow('المصدر الحالي', p.source.ar,
                        valueColor: p.source == ScreenSource.estimated ? VColors.red : VColors.green),
                    ...p.notes.map((n) => Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $n', style: vText(12, color: VColors.muted)),
                        )),
                  ]),
                ),
                const SizedBox(height: 16),
                Text('ضع بطاقة بنكية أو بطاقة هوية على الشاشة داخل الإطار، ثم كبّر أو صغّر الإطار حتى يطابق حواف البطاقة تماماً.',
                    style: vText(14, height: 1.6)),
                const SizedBox(height: 16),
                Center(child: _cardFrame(dpr)),
                const SizedBox(height: 16),
                Builder(builder: (_) {
                  final base = p.autoPxPerMm ?? p.pxPerMm;
                  final lo = base * 0.6;
                  final hi = base * 1.4;
                  return Slider(
                    value: _ppm.clamp(lo, hi).toDouble(),
                    min: lo,
                    max: hi,
                    activeColor: VColors.cyan,
                    onChanged: (v) => setState(() => _ppm = v),
                  );
                }),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _fine(Icons.remove, () => _nudge(-0.2)),
                  const SizedBox(width: 16),
                  Text('${(_ppm * 25.4).toStringAsFixed(1)} PPI', style: vText(16, weight: FontWeight.w700)),
                  const SizedBox(width: 16),
                  _fine(Icons.add, () => _nudge(0.2)),
                ]),
                if (p.autoPxPerMm != null)
                  Center(
                    child: Text(
                      'الفرق عن القيمة التلقائية: ${((_ppm - p.autoPxPerMm!) / p.autoPxPerMm! * 100).toStringAsFixed(1)}%',
                      style: vText(12, color: VColors.muted),
                    ),
                  ),
                const SizedBox(height: 20),
                VPrimaryButton(label: 'حفظ المعايرة', icon: Icons.check_rounded, busy: _saving, onPressed: _save),
                const SizedBox(height: 10),
                VSecondaryButton(label: 'العودة للقيمة التلقائية', icon: Icons.restart_alt_rounded, onPressed: _reset),
                const VDisclaimer(text: 'المعايرة تُحفظ لهذا الجهاز وتُستخدم في كل الفحوصات لضمان حجم الأحرف الصحيح بدقة الملّيمتر.'),
              ],
            ),
    );
  }

  Widget _fine(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(border: Border.all(color: VColors.border), shape: BoxShape.circle),
          child: Icon(icon, color: VColors.text),
        ),
      );

  Widget _cardFrame(double dpr) {
    final perMm = _ppm / dpr;
    // the card is shown rotated (long side vertical) so that it fits on narrow phones
    final w = cardH * perMm;
    final h = cardW * perMm;
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3.18 * perMm),
        border: Border.all(color: VColors.cyan, width: 2),
        color: VColors.cyan.withOpacity(0.06),
      ),
      child: Center(
        child: RotatedBox(
          quarterTurns: 1,
          child: Text('85.60 × 53.98 ملم', style: vText(14, color: VColors.cyan)),
        ),
      ),
    );
  }
}
