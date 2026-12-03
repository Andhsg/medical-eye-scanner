import 'package:flutter/material.dart';

import '../services/distance_service.dart';
import 'vision_ui.dart';

/// Compact live-distance indicator (shown to the examiner during tests).
class DistanceHud extends StatelessWidget {
  final DistanceReading? reading;
  final double targetMm;
  final double tolerance; // e.g. 0.15 = ±15 %
  final bool liveEnabled;
  const DistanceHud({
    super.key,
    required this.reading,
    required this.targetMm,
    this.tolerance = 0.15,
    this.liveEnabled = true,
  });

  static String fmt(double mm) => mm >= 1000 ? '${(mm / 1000).toStringAsFixed(2)} م' : '${(mm / 10).round()} سم';

  @override
  Widget build(BuildContext context) {
    if (!liveEnabled) {
      return VChip('مسافة ثابتة ${fmt(targetMm)}', color: VColors.muted, icon: Icons.straighten);
    }
    final r = reading;
    if (r == null || !r.faceFound || r.distanceMm == null) {
      return VChip('ابحث عن الوجه…', color: VColors.amber, icon: Icons.face_retouching_off);
    }
    final d = r.distanceMm!;
    final ratio = d / targetMm;
    final ok = (ratio - 1).abs() <= tolerance;
    final color = ok ? VColors.green : VColors.orange;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        VChip('${fmt(d)}${ok ? ' ✓' : ''}', color: color, icon: Icons.social_distance),
        if (r.lowLight) ...[
          const SizedBox(width: 6),
          VChip('إضاءة ضعيفة', color: VColors.amber, icon: Icons.light_mode_outlined),
        ],
      ],
    );
  }
}

/// Big blocking message when the patient is too close / too far / not visible.
class DistanceGuardOverlay extends StatelessWidget {
  final DistanceReading? reading;
  final double targetMm;
  final double tolerance;
  final bool checkYaw;
  final VoidCallback onUseFixed;
  const DistanceGuardOverlay({
    super.key,
    required this.reading,
    required this.targetMm,
    required this.onUseFixed,
    this.tolerance = 0.15,
    this.checkYaw = true,
  });

  /// null when the distance is acceptable.
  static String? problem(DistanceReading? r, double target, double tol, {bool checkYaw = true}) {
    if (r == null || !r.faceFound || r.distanceMm == null) return 'لا يظهر وجه المفحوص للكاميرا الأمامية';
    final ratio = r.distanceMm! / target;
    if (ratio < 1 - tol) return 'ابتعد قليلاً — المسافة الحالية ${DistanceHud.fmt(r.distanceMm!)}';
    if (ratio > 1 + tol) return 'اقترب قليلاً — المسافة الحالية ${DistanceHud.fmt(r.distanceMm!)}';
    if (checkYaw && r.yawDeg.abs() > 25) return 'انظر مباشرة إلى الشاشة';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final msg = problem(reading, targetMm, tolerance, checkYaw: checkYaw) ?? '';
    return Container(
      color: Colors.white.withOpacity(0.96),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.social_distance_rounded, size: 64, color: Color(0xFF0066FF)),
          const SizedBox(height: 16),
          Text(msg, textAlign: TextAlign.center, style: vText(22, color: Colors.black87, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('المسافة المطلوبة ${DistanceHud.fmt(targetMm)}', style: vText(16, color: Colors.black54)),
          const SizedBox(height: 24),
          TextButton.icon(
            onPressed: onUseFixed,
            icon: const Icon(Icons.straighten, color: Color(0xFF0066FF)),
            label: Text('المتابعة بمسافة ثابتة مقاسة بالشريط', style: vText(14, color: const Color(0xFF0066FF))),
          ),
        ],
      ),
    );
  }
}
