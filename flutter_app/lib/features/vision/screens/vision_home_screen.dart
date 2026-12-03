import 'package:flutter/material.dart';

import '../models/vision_models.dart';
import '../services/screen_profile_service.dart';
import '../services/vision_repository.dart';
import '../services/voice_guide.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';
import 'acuity_setup_screen.dart';
import 'amsler_screen.dart';
import 'astigmatism_screen.dart';
import 'color_vision_screen.dart';
import 'contrast_screen.dart';
import 'distance_calibration_screen.dart';
import 'eyeque_screen.dart';
import 'phone_refraction_screen.dart';
import 'screen_calibration_screen.dart';
import 'validation_screen.dart';
import 'vision_guide_screen.dart';
import 'vision_history_screen.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// قياس النظر — Vision tab hub (fully on-device: no website, no server)
/// ═══════════════════════════════════════════════════════════════════════════
class VisionHomeScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  final int? age;
  const VisionHomeScreen({super.key, this.patientName, this.patientId, this.age});

  @override
  State<VisionHomeScreen> createState() => _VisionHomeScreenState();
}

class _VisionHomeScreenState extends State<VisionHomeScreen> {
  ScreenProfile? _profile;
  VisionRecord? _lastDistance;
  VisionRecord? _lastRefraction;
  bool _voice = VoiceGuide.instance.enabled;

  String? get _pn => widget.patientName;
  String? get _pid => widget.patientId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    VoiceGuide.instance.init().then((_) {
      if (mounted) setState(() => _voice = VoiceGuide.instance.enabled);
    });
  }

  Future<void> _load() async {
    final p = await ScreenProfileService.instance.load(context, refresh: true);
    final d = await VisionRepository.instance.latest(VisionRecordType.acuityDistance, patient: _pn, patientId: _pid);
    final pr = await VisionRepository.instance.latest(VisionRecordType.phoneRefraction, patient: _pn, patientId: _pid);
    final er = await VisionRepository.instance.latest(VisionRecordType.refraction, patient: _pn, patientId: _pid);
    VisionRecord? r = pr;
    if (er != null && (r == null || er.createdAt.isAfter(r.createdAt))) r = er;
    if (!mounted) return;
    setState(() {
      _profile = p;
      _lastDistance = d;
      _lastRefraction = r;
    });
  }

  static bool _noCardNeeded(Widget page) =>
      page is ScreenCalibrationScreen ||
      page is EyeQueScreen ||
      page is VisionHistoryScreen ||
      page is VisionGuideScreen ||
      page is ValidationScreen ||
      page is DistanceCalibrationScreen;

  Future<void> _go(Widget page) async {
    final p = _profile;
    if (p != null && p.needsCard && !_noCardNeeded(page)) {
      final ok = await vConfirm(
        context,
        'معايرة الشاشة مطلوبة',
        'لم نتمكن من قراءة أبعاد شاشة هذا الجهاز تلقائياً. معايرة سريعة ببطاقة بنكية (30 ثانية) ضرورية لرسم الأحرف بالحجم الصحيح.',
        ok: 'معايرة الآن',
      );
      if (!ok || !mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const ScreenCalibrationScreen()));
      await _load();
      return;
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _load();
  }

  Future<void> _toggleVoice() async {
    final v = !_voice;
    await VoiceGuide.instance.setEnabled(v);
    if (v) await VoiceGuide.instance.say('تم تفعيل الإرشاد الصوتي', minGap: Duration.zero);
    if (mounted) setState(() => _voice = v);
  }

  @override
  Widget build(BuildContext context) {
    return VScaffold(
      title: _pn == null ? 'قياس النظر' : 'قياس النظر — $_pn',
      actions: [
        IconButton(
          tooltip: _voice ? 'إيقاف الإرشاد الصوتي' : 'تشغيل الإرشاد الصوتي',
          icon: Icon(_voice ? Icons.volume_up_rounded : Icons.volume_off_rounded),
          onPressed: _toggleVoice,
        ),
        IconButton(
          tooltip: 'الدليل المصوّر',
          icon: const Icon(Icons.menu_book_rounded),
          onPressed: () => _go(const VisionGuideScreen()),
        ),
        IconButton(
          tooltip: 'السجل',
          icon: const Icon(Icons.history_rounded),
          onPressed: () => _go(VisionHistoryScreen(patientName: _pn, patientId: _pid)),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _deviceCard(),
            const SizedBox(height: 18),
            const VSectionTitle('ماذا تحتاج؟', sub: 'اختر حسب هدفك — كل شيء يعمل داخل التطبيق بدون إنترنت'),
            _choiceCard(
              icon: Icons.visibility_rounded,
              color: VColors.cyan,
              title: 'هل نظري سليم؟',
              subtitle: 'حدة الإبصار البعيد لكل عين — بالهاتف فقط',
              bullets: const [
                'حرف E المتقلب بمقياس logMAR، أو حروف HOTV للأطفال 3–7 سنوات',
                'مع مساعد، أو وحدك بحركات الرأس والهاتف على حامل',
                'ضبط المسافة بالكاميرا + اختبار الثقب لمعرفة السبب',
              ],
              tag: 'منهج ETDRS / WHO',
              onTap: () => _go(AcuitySetupScreen(mode: AcuityMode.distance, patientName: _pn, patientId: _pid, age: widget.age)),
            ),
            const SizedBox(height: 12),
            _choiceCard(
              icon: Icons.blur_on_rounded,
              color: VColors.purple,
              title: 'أريد أرقام النظارة',
              subtitle: 'تقدير SPH · CYL · AXIS · ADD بالهاتف نفسه',
              bullets: const [
                'طريقة نقطة البعد: تُبعد الهاتف حتى تتشوش الخطوط والكاميرا تقيس المسافة',
                'دائرة الساعة تحدد محور الاستجماتيزم، ونقطة القرب تعطي إضافة القراءة',
                'اختياري: استيراد نتائج جهاز EyeQue يدوياً أو بمسح الشاشة',
              ],
              tag: 'بدون جهاز إضافي',
              onTap: () => _go(PhoneRefractionScreen(patientName: _pn, patientId: _pid, age: widget.age)),
            ),
            const SizedBox(height: 18),
            const VSectionTitle('فحوصات إضافية'),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.25,
              children: [
                _tile(Icons.menu_book_rounded, 'الإبصار القريب', 'القراءة على 40 سم', VColors.green,
                    () => _go(AcuitySetupScreen(mode: AcuityMode.near, patientName: _pn, patientId: _pid, age: widget.age))),
                _tile(Icons.grid_on_rounded, 'شبكة أمسلر', 'مركز الشبكية', VColors.amber,
                    () => _go(AmslerScreen(patientName: _pn, patientId: _pid))),
                _tile(Icons.brightness_7_rounded, 'الاستجماتيزم', 'دائرة الساعة', VColors.orange,
                    () => _go(AstigmatismScreen(patientName: _pn, patientId: _pid))),
                _tile(Icons.contrast_rounded, 'حساسية التباين', 'الماء الأبيض والجلوكوما', VColors.blue,
                    () => _go(ContrastScreen(patientName: _pn, patientId: _pid, age: widget.age))),
                _tile(Icons.palette_rounded, 'تمييز الألوان', 'عمى الألوان', VColors.red,
                    () => _go(ColorVisionScreen(patientName: _pn, patientId: _pid))),
                _tile(Icons.insights_rounded, 'السجل والتطور', 'كل النتائج + PDF', VColors.cyan,
                    () => _go(VisionHistoryScreen(patientName: _pn, patientId: _pid))),
              ],
            ),
            const SizedBox(height: 18),
            _visualGuideCard(),
            const SizedBox(height: 18),
            _pathCard(),
            const SizedBox(height: 18),
            const VSectionTitle('أدوات الدقة'),
            _toolRow(Icons.credit_card_rounded, 'معايرة الشاشة بالبطاقة', 'تحقق من حجم الأحرف بدقة ملّيمترية',
                () => _go(const ScreenCalibrationScreen())),
            const SizedBox(height: 10),
            _toolRow(Icons.straighten_rounded, 'معايرة المسافة والكاميرا', 'المسافة بين الحدقتين + مسطرة 40 سم',
                () => _go(const DistanceCalibrationScreen())),
            const SizedBox(height: 10),
            _toolRow(Icons.fact_check_rounded, 'وضع التحقق السريري', 'لوحة مرجعية مطبوعة + مقارنة Bland–Altman',
                () => _go(const ValidationScreen())),
            const VDisclaimer(),
          ],
        ),
      ),
    );
  }

  Widget _visualGuideCard() {
    return VCard(
      onTap: () => _go(const VisionGuideScreen()),
      padding: EdgeInsets.zero,
      borderColor: VColors.cyan.withOpacity(0.35),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: const InstructionScene(kind: SceneKind.distanceHelper, distanceLabel: '2 م', height: 150),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Row(children: [
            Icon(Icons.play_circle_fill_rounded, color: VColors.cyan, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الدليل المصوّر المتحرك', style: vText(15, weight: FontWeight.w800)),
                Text('11 مشهداً: بُعد الهاتف، تغطية العين، حركات الرأس، الثقب، الإضاءة…',
                    style: vText(12, color: VColors.muted)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: VColors.muted),
          ]),
        ),
      ]),
    );
  }

  Widget _deviceCard() {
    final p = _profile;
    if (p == null) {
      return const VCard(child: SizedBox(height: 80, child: Center(child: CircularProgressIndicator())));
    }
    final Color statusColor;
    final String status;
    if (p.source == ScreenSource.card) {
      statusColor = VColors.green;
      status = 'معايَرة بالبطاقة ✓';
    } else if (p.source == ScreenSource.automatic && p.autoReliable) {
      statusColor = VColors.green;
      status = 'تم التعرف تلقائياً ✓';
    } else if (p.source == ScreenSource.automatic) {
      statusColor = VColors.amber;
      status = 'يُنصح بالتحقق بالبطاقة';
    } else {
      statusColor = VColors.red;
      status = 'المعايرة مطلوبة';
    }
    final dist = p.recommendedDistanceMm();
    final lv = p.levelsAt(dist);
    return VCard(
      gradient: const LinearGradient(colors: [Color(0xFF1A237E), Color(0xFF283593)]),
      borderColor: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.phone_android_rounded, color: Colors.white, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p.manufacturer} ${p.model}'.trim(), style: vText(16, color: Colors.white, weight: FontWeight.w700)),
                    Text('${p.diagonalInches.toStringAsFixed(1)} بوصة · ${p.ppi.round()} نقطة/بوصة · ${p.widthMm.toStringAsFixed(1)}×${p.heightMm.toStringAsFixed(1)} ملم',
                        style: vText(12, color: Colors.white70)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            VChip(status, color: statusColor, icon: Icons.verified_rounded),
            VChip('المسافة المثلى ${(dist / 1000).toStringAsFixed(1)} م', color: VColors.cyan, icon: Icons.social_distance),
            if (lv.isNotEmpty)
              VChip('المدى ${AcuityMath.snellen6(lv.first)} → ${AcuityMath.snellen6(lv.last)}',
                  color: Colors.white, icon: Icons.straighten),
          ]),
          if (_lastDistance != null || _lastRefraction != null) ...[
            const SizedBox(height: 12),
            const Divider(color: Colors.white24, height: 1),
            const SizedBox(height: 10),
            if (_lastDistance != null) _lastDistanceLine(),
            if (_lastRefraction != null) _lastRefractionLine(),
          ],
        ],
      ),
    );
  }

  Widget _lastDistanceLine() {
    final s = AcuitySession.fromJson(_lastDistance!.payload);
    final r = s.eye(EyeSide.right);
    final l = s.eye(EyeSide.left);
    return Text(
      'آخر حدة إبصار: يمين ${r?.displaySnellen6 ?? '—'} · يسار ${l?.displaySnellen6 ?? '—'}',
      style: vText(12.5, color: Colors.white),
    );
  }

  Widget _lastRefractionLine() {
    final r = RefractionRecord.fromJson(_lastRefraction!.payload);
    final src = r.source == 'phone_farpoint' ? 'بالهاتف' : 'EyeQue';
    return Text('آخر أرقام نظارة ($src): OD ${r.right.formatted} · OS ${r.left.formatted}',
        style: vText(12.5, color: Colors.white));
  }

  Widget _choiceCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required List<String> bullets,
    required String tag,
    required VoidCallback onTap,
  }) {
    return VCard(
      onTap: onTap,
      borderColor: color.withOpacity(0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: vText(18, weight: FontWeight.w800)),
                    Text(subtitle, style: vText(12.5, color: VColors.muted)),
                  ],
                ),
              ),
              Icon(Icons.arrow_back_ios_new_rounded, color: color, size: 18),
            ],
          ),
          const SizedBox(height: 10),
          ...bullets.map((b) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.check_rounded, size: 16, color: color),
                  const SizedBox(width: 6),
                  Expanded(child: Text(b, style: vText(13, height: 1.45))),
                ]),
              )),
          const SizedBox(height: 6),
          VChip(tag, color: color),
        ],
      ),
    );
  }

  Widget _tile(IconData icon, String title, String sub, Color color, VoidCallback onTap) {
    return VCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: vText(15, weight: FontWeight.w700)),
              Text(sub, style: vText(12, color: VColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pathCard() {
    return VCard(
      borderColor: VColors.cyan.withOpacity(0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.route_rounded, color: VColors.cyan),
            const SizedBox(width: 8),
            Text('المسار الموصى به', style: vText(15, weight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          _step('1', 'ابدأ بفحص حدة الإبصار البعيد لكل عين.'),
          _step('2', 'إذا كانت النتيجة أسوأ من 6/12 أجرِ اختبار الثقب.'),
          _step('3', 'تحسّن مع الثقب ← غالباً نظارة: قدّر أرقامها بالهاتف ثم أكّدها عند أخصائي البصريات.'),
          _step('4', 'لا تحسّن ← قد يكون سبباً مرضياً: راجع طبيب العيون واستخدم فحص العين بالذكاء الاصطناعي.'),
          _step('5', 'عمر 40 فأكثر: أضف الإبصار القريب وشبكة أمسلر وحساسية التباين.'),
        ],
      ),
    );
  }

  Widget _step(String n, String t) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: VColors.cyan, shape: BoxShape.circle),
            child: Text(n, style: vText(12, color: VColors.bg, weight: FontWeight.w800)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: vText(13, height: 1.5))),
        ]),
      );

  Widget _toolRow(IconData icon, String title, String sub, VoidCallback onTap) {
    return VCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        Icon(icon, color: VColors.cyan),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: vText(14, weight: FontWeight.w700)),
            Text(sub, style: vText(12, color: VColors.muted)),
          ]),
        ),
        Icon(Icons.chevron_left_rounded, color: VColors.muted),
      ]),
    );
  }
}
