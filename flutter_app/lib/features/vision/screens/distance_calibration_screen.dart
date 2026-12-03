import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../services/distance_service.dart';
import '../widgets/distance_hud.dart';
import '../widgets/vision_ui.dart';

/// Personalises the camera distance estimate:
///  1) your own inter-pupillary distance (from an optician / EyeQue PDCheck)
///  2) a ruler check at exactly 40 cm → correction factor.
class DistanceCalibrationScreen extends StatefulWidget {
  const DistanceCalibrationScreen({super.key});

  @override
  State<DistanceCalibrationScreen> createState() => _DistanceCalibrationScreenState();
}

class _DistanceCalibrationScreenState extends State<DistanceCalibrationScreen> {
  final _svc = DistanceService();
  final _ipdCtrl = TextEditingController();
  StreamSubscription<DistanceReading>? _sub;
  DistanceReading? _reading;
  bool _starting = true;
  bool _ok = false;
  bool _measuring = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final personal = await DistanceService.loadPersonal();
    _ipdCtrl.text = personal.$1.toStringAsFixed(1);
    final ok = await _svc.start();
    _sub = _svc.readings.listen((r) {
      if (mounted) setState(() => _reading = r);
    });
    if (mounted) {
      setState(() {
        _ok = ok;
        _starting = false;
        _msg = ok ? null : _svc.error;
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _svc.dispose();
    _ipdCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveIpd() async {
    final v = double.tryParse(_ipdCtrl.text.replaceAll(',', '.'));
    if (v == null || v < 48 || v > 78) {
      setState(() => _msg = 'المسافة بين الحدقتين يجب أن تكون بين 48 و78 ملم');
      return;
    }
    await DistanceService.savePersonal(ipdMm: v);
    _svc.ipdMm = v;
    setState(() => _msg = 'تم حفظ المسافة بين الحدقتين: ${v.toStringAsFixed(1)} ملم');
  }

  Future<void> _rulerCalibrate() async {
    setState(() {
      _measuring = true;
      _msg = 'ثبّت الهاتف على بعد 40 سم بالضبط… جارٍ القياس';
    });
    final measured = await _svc.averageDistance(samples: 20);
    if (!mounted) return;
    if (measured == null) {
      setState(() {
        _measuring = false;
        _msg = 'لم نتمكن من رؤية العينين بوضوح. حسّن الإضاءة وانظر مباشرة إلى الشاشة.';
      });
      return;
    }
    final raw = _svc.unfactored(measured);
    final factor = (400.0 / raw).clamp(0.7, 1.4).toDouble();
    await DistanceService.savePersonal(factor: factor);
    _svc.factor = factor;
    setState(() {
      _measuring = false;
      _msg = 'تمت المعايرة. معامل التصحيح ${factor.toStringAsFixed(3)} (القياس قبل التصحيح ${(raw / 10).toStringAsFixed(1)} سم)';
    });
  }

  Future<void> _reset() async {
    await DistanceService.resetPersonal();
    _svc.ipdMm = DistanceService.defaultIpdMm;
    _svc.factor = 1.0;
    _ipdCtrl.text = DistanceService.defaultIpdMm.toStringAsFixed(1);
    setState(() => _msg = 'تمت إعادة الضبط للقيم الافتراضية');
  }

  @override
  Widget build(BuildContext context) {
    final c = _svc.controller;
    return VScaffold(
      title: 'معايرة المسافة',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          VCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('كيف نقيس المسافة؟', style: vText(15, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'تكتشف الكاميرا الأمامية العينين وتحسب المسافة من المسافة بين الحدقتين (المتوسط 63 ملم) والبعد البؤري الحقيقي للكاميرا. '
                'إدخال المسافة الخاصة بك ومعايرة المسطرة يرفعان الدقة.',
                style: vText(13, height: 1.6),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                VChip(_svc.intrinsicsFromDevice ? 'عدسة الكاميرا: قراءة حقيقية' : 'عدسة الكاميرا: تقدير',
                    color: _svc.intrinsicsFromDevice ? VColors.green : VColors.amber, icon: Icons.camera_front_rounded),
                VChip('IPD ${_svc.ipdMm.toStringAsFixed(1)} ملم', icon: Icons.remove_red_eye_outlined),
                VChip('معامل ${_svc.factor.toStringAsFixed(3)}', icon: Icons.tune_rounded),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          if (_starting)
            const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
          else if (_ok && c != null && c.value.isInitialized)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: Stack(fit: StackFit.expand, children: [
                  CameraPreview(c),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: DistanceHud(reading: _reading, targetMm: 400, tolerance: 0.1),
                  ),
                ]),
              ),
            )
          else
            VCard(child: Text(_msg ?? 'الكاميرا غير متاحة', style: vText(13, color: VColors.red))),
          const SizedBox(height: 16),
          const VSectionTitle('1) المسافة بين الحدقتين (اختياري)', sub: 'من وصفة النظارة أو من أخصائي البصريات أو EyeQue PDCheck'),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ipdCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: vText(15),
                decoration: InputDecoration(
                  suffixText: 'ملم',
                  filled: true,
                  fillColor: VColors.card,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(width: 110, child: VSecondaryButton(label: 'حفظ', icon: Icons.save_rounded, onPressed: _saveIpd)),
          ]),
          const SizedBox(height: 18),
          const VSectionTitle('2) معايرة المسطرة (موصى بها)', sub: 'ضع مسطرة أو شريط قياس، وثبّت الهاتف على بعد 40 سم من عينيك'),
          VPrimaryButton(
            label: 'قِس الآن على 40 سم',
            icon: Icons.straighten_rounded,
            busy: _measuring,
            onPressed: _ok ? _rulerCalibrate : null,
          ),
          if (_msg != null) ...[
            const SizedBox(height: 12),
            Text(_msg!, style: vText(13, color: VColors.cyan, height: 1.5)),
          ],
          const SizedBox(height: 12),
          VSecondaryButton(label: 'إعادة الضبط', icon: Icons.restart_alt_rounded, color: VColors.muted, onPressed: _reset),
        ],
      ),
    );
  }
}
