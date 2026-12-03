import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/vision_models.dart';
import '../screens/vision_history_screen.dart';
import '../screens/vision_home_screen.dart';
import '../services/vision_repository.dart';
import 'vision_ui.dart';

/// "قياس النظر" block inside the patient file (doctor mode): latest results of
/// this patient + quick access to all vision tests linked to his record.
class PatientVisionSection extends StatefulWidget {
  final String patientId;
  final String patientName;
  final int? age;
  const PatientVisionSection({super.key, required this.patientId, required this.patientName, this.age});

  @override
  State<PatientVisionSection> createState() => _PatientVisionSectionState();
}

class _PatientVisionSectionState extends State<PatientVisionSection> {
  VisionRecord? _acuity;
  VisionRecord? _refraction;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = VisionRepository.instance;
    final all = await repo.list(patientId: widget.patientId, limit: 500);
    VisionRecord? acuity;
    VisionRecord? refr;
    for (final r in all) {
      if (acuity == null && r.type == VisionRecordType.acuityDistance) acuity = r;
      if (refr == null && (r.type == VisionRecordType.refraction || r.type == VisionRecordType.phoneRefraction)) refr = r;
    }
    if (!mounted) return;
    setState(() {
      _acuity = acuity;
      _refraction = refr;
      _count = all.length;
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final a = _acuity == null ? null : AcuitySession.fromJson(_acuity!.payload);
    final r = _refraction == null ? null : RefractionRecord.fromJson(_refraction!.payload);
    return VCard(
      borderColor: VColors.purple.withOpacity(0.4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.visibility_rounded, color: VColors.purple),
          const SizedBox(width: 8),
          Expanded(child: Text('قياس النظر', style: vText(16, weight: FontWeight.w800))),
          if (_count > 0)
            TextButton(
              onPressed: () => _open(VisionHistoryScreen(patientId: widget.patientId, patientName: widget.patientName)),
              child: Text('السجل ($_count)', style: vText(13, color: VColors.cyan)),
            ),
        ]),
        const SizedBox(height: 6),
        if (a == null && r == null)
          Text('لا توجد قياسات نظر لهذا المريض بعد.', style: vText(13, color: VColors.muted)),
        if (a != null)
          VInfoRow(
            'حدة الإبصار (${DateFormat('yyyy/MM/dd').format(a.createdAt)})',
            'OD ${a.eye(EyeSide.right)?.displaySnellen6 ?? '—'} · OS ${a.eye(EyeSide.left)?.displaySnellen6 ?? '—'}',
          ),
        if (r != null) VInfoRow('أرقام النظارة', 'OD ${r.right.formatted}'),
        if (r != null) VInfoRow('', 'OS ${r.left.formatted}'),
        const SizedBox(height: 10),
        VPrimaryButton(
          label: 'قياس النظر لهذا المريض',
          icon: Icons.remove_red_eye_rounded,
          onPressed: () => _open(VisionHomeScreen(
            patientName: widget.patientName,
            patientId: widget.patientId,
            age: widget.age,
          )),
        ),
      ]),
    );
  }
}
