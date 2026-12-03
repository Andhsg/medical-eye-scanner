import 'package:flutter/material.dart';

import '../models/vision_models.dart';
import '../services/screen_profile_service.dart';
import '../services/voice_guide.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';
import 'acuity_test_screen.dart';
import 'screen_calibration_screen.dart';
import 'vision_guide_screen.dart';

/// Configuration passed to the test screen.
class AcuityTestConfig {
  final AcuityMode mode;
  final double distanceMm;
  final bool liveDistance;
  final bool withCorrection;
  final bool crowding;
  final int? age;
  final String? patientName;
  final String? patientId;
  final List<EyeSide> eyes;
  final ScreenProfile profile;
  final OptotypeType optotype;
  final ResponseMode responseMode;
  final bool voice;

  const AcuityTestConfig({
    required this.mode,
    required this.distanceMm,
    required this.liveDistance,
    required this.withCorrection,
    required this.crowding,
    required this.age,
    required this.patientName,
    required this.eyes,
    required this.profile,
    this.patientId,
    this.optotype = OptotypeType.tumblingE,
    this.responseMode = ResponseMode.examiner,
    this.voice = true,
  });
}

class AcuitySetupScreen extends StatefulWidget {
  final AcuityMode mode;
  final String? patientName;
  final String? patientId;
  final int? age;
  const AcuitySetupScreen({super.key, required this.mode, this.patientName, this.patientId, this.age});

  @override
  State<AcuitySetupScreen> createState() => _AcuitySetupScreenState();
}

class _AcuitySetupScreenState extends State<AcuitySetupScreen> {
  ScreenProfile? _p;
  double _distance = 2000;
  bool _live = true;
  bool _glasses = false;
  bool _crowding = true;
  bool _rightFirst = true;
  bool _voice = true;
  ResponseMode _response = ResponseMode.examiner;
  OptotypeType _optotype = OptotypeType.tumblingE;
  bool _optotypeManual = false;
  late final TextEditingController _ageCtrl = TextEditingController(text: widget.age?.toString() ?? '');
  late final TextEditingController _nameCtrl = TextEditingController(text: widget.patientName ?? '');

  bool get _near => widget.mode == AcuityMode.near;
  int? get _age => int.tryParse(_ageCtrl.text.trim());

  @override
  void initState() {
    super.initState();
    final a = widget.age;
    if (a != null && a < 8) _optotype = OptotypeType.hotv;
    _ageCtrl.addListener(_autoOptotype);
    VoiceGuide.instance.init().then((_) {
      if (mounted) setState(() => _voice = VoiceGuide.instance.enabled);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _autoOptotype() {
    if (_optotypeManual) return;
    final a = _age;
    final next = (a != null && a < 8) ? OptotypeType.hotv : OptotypeType.tumblingE;
    if (next != _optotype) {
      setState(() {
        _optotype = next;
        if (next == OptotypeType.hotv) _response = ResponseMode.examiner;
      });
    }
  }

  Future<void> _load() async {
    final p = await ScreenProfileService.instance.load(context);
    if (!mounted) return;
    setState(() {
      _p = p;
      _distance = _near ? 400 : p.recommendedDistanceMm();
    });
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _start() {
    final p = _p;
    if (p == null) return;
    final a = _age;
    if (a != null && a < 3) {
      vConfirm(context, 'العمر غير مناسب',
          'فحص حدة الإبصار بالرموز يحتاج عمر 3 سنوات فأكثر. للأطفال الأصغر يلزم فحص عند طبيب عيون الأطفال.',
          ok: 'حسناً');
      return;
    }
    final levels = p.levelsAt(_distance);
    if (levels.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('هذه المسافة لا تناسب شاشة جهازك. اختر مسافة أخرى.', style: vText(14)),
        backgroundColor: VColors.red,
      ));
      return;
    }
    VoiceGuide.instance.setEnabled(_voice);
    final gesture = !_near && _response == ResponseMode.headGesture;
    final cfg = AcuityTestConfig(
      mode: widget.mode,
      distanceMm: _distance,
      liveDistance: _live || gesture,
      withCorrection: _glasses,
      crowding: _crowding,
      age: a,
      patientName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
      patientId: widget.patientId,
      eyes: _near ? const [EyeSide.both] : (_rightFirst ? const [EyeSide.right, EyeSide.left] : const [EyeSide.left, EyeSide.right]),
      profile: p,
      optotype: _optotype,
      responseMode: _near ? ResponseMode.self : _response,
      voice: _voice,
    );
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => AcuityTestScreen(config: cfg)));
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final gesture = _response == ResponseMode.headGesture;
    return VScaffold(
      title: widget.mode.ar,
      actions: [
        IconButton(
          tooltip: 'الدليل المصوّر',
          icon: const Icon(Icons.menu_book_rounded),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisionGuideScreen())),
        ),
      ],
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                InstructionScene(
                  kind: _near ? SceneKind.nearHold : (gesture ? SceneKind.distanceSelf : SceneKind.distanceHelper),
                  distanceLabel: _near ? '40 سم' : '${(_distance / 1000).toStringAsFixed(1)} م',
                ),
                const SizedBox(height: 14),
                _planCard(p),
                const SizedBox(height: 16),
                if (!_near) ...[
                  const VSectionTitle('طريقة الإجابة'),
                  Row(children: [
                    Expanded(child: _modeCard(ResponseMode.examiner, Icons.people_alt_rounded, 'مع مساعد', 'يسحب حسب إشارة المفحوص')),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _modeCard(ResponseMode.headGesture, Icons.face_retouching_natural_rounded, 'بدون مساعد',
                          'حركة الرأس أمام الكاميرا',
                          enabled: _optotype == OptotypeType.tumblingE),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  const VSectionTitle('مسافة الفحص', sub: 'حسبناها تلقائياً من أبعاد شاشتك — الأبعد أدق'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [3000.0, 2000.0, 1500.0, 1000.0].map((d) {
                      final lv = p.levelsAt(d);
                      final usable = lv.length >= 4 && lv.first >= 0.7;
                      final sel = (_distance - d).abs() < 1;
                      final rec = (p.recommendedDistanceMm() - d).abs() < 1;
                      return ChoiceChip(
                        selected: sel,
                        onSelected: usable ? (_) => setState(() => _distance = d) : null,
                        label: Text('${(d / 1000).toStringAsFixed(1)} م${rec ? ' (موصى)' : ''}',
                            style: vText(13, color: sel ? Colors.white : (usable ? VColors.text : VColors.muted))),
                        selectedColor: VColors.blue,
                        backgroundColor: VColors.card,
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                ],
                const VSectionTitle('نوع الرموز', sub: 'يُختار تلقائياً حسب العمر'),
                Row(children: [
                  Expanded(child: _optCard(OptotypeType.tumblingE, 'E', 'حرف E المتقلب', '8 سنوات فأكثر')),
                  const SizedBox(width: 10),
                  Expanded(child: _optCard(OptotypeType.hotv, 'HOTV', 'حروف HOTV', 'الأطفال 3–7 سنوات')),
                ]),
                const SizedBox(height: 16),
                VCard(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Column(children: [
                    _switch('ضبط المسافة تلقائياً بالكاميرا', gesture ? 'مطلوب لطريقة حركة الرأس' : 'يقيس المسافة باستمرار ويعدّل حجم الحرف لحظياً',
                        _live || gesture, gesture ? null : (v) => setState(() => _live = v), Icons.camera_front_rounded),
                    _switch('الإرشاد الصوتي', 'يقرأ التعليمات بصوت عالٍ (محرك النطق في الهاتف)', _voice,
                        (v) => setState(() => _voice = v), Icons.record_voice_over_rounded),
                    _switch('الفحص بالنظارة / العدسات', 'شغّله إذا كان المفحوص يلبس نظارته الآن', _glasses,
                        (v) => setState(() => _glasses = v), Icons.remove_red_eye_rounded),
                    _switch('أشرطة الإحاطة حول الحرف', 'تزيد الدقة وتكشف كسل العين', _crowding,
                        (v) => setState(() => _crowding = v), Icons.crop_free_rounded),
                    if (!_near)
                      _switch('البدء بالعين اليمنى', 'الترتيب السريري المعتاد', _rightFirst,
                          (v) => setState(() => _rightFirst = v), Icons.swap_horiz_rounded),
                  ]),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _field(_nameCtrl, 'اسم/رقم المفحوص (اختياري)', TextInputType.text)),
                  const SizedBox(width: 10),
                  SizedBox(width: 110, child: _field(_ageCtrl, 'العمر', TextInputType.number)),
                ]),
                const SizedBox(height: 18),
                _checklist(),
                const SizedBox(height: 18),
                VPrimaryButton(label: 'ابدأ الفحص', icon: Icons.play_arrow_rounded, onPressed: _start),
                const VDisclaimer(),
              ],
            ),
    );
  }

  Widget _modeCard(ResponseMode m, IconData icon, String title, String sub, {bool enabled = true}) {
    final sel = _response == m;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: VCard(
        onTap: enabled ? () => setState(() => _response = m) : null,
        padding: const EdgeInsets.all(12),
        borderColor: sel ? VColors.cyan : null,
        child: Column(children: [
          Icon(icon, color: sel ? VColors.cyan : VColors.muted, size: 30),
          const SizedBox(height: 6),
          Text(title, style: vText(14, weight: FontWeight.w700)),
          Text(sub, textAlign: TextAlign.center, style: vText(11.5, color: VColors.muted)),
        ]),
      ),
    );
  }

  Widget _optCard(OptotypeType t, String glyph, String title, String sub) {
    final sel = _optotype == t;
    return VCard(
      onTap: () => setState(() {
        _optotypeManual = true;
        _optotype = t;
        if (t == OptotypeType.hotv) _response = ResponseMode.examiner;
      }),
      padding: const EdgeInsets.all(12),
      borderColor: sel ? VColors.cyan : null,
      child: Column(children: [
        Text(glyph, style: vText(22, weight: FontWeight.w900, color: sel ? VColors.cyan : VColors.muted)),
        Text(title, style: vText(13.5, weight: FontWeight.w700)),
        Text(sub, style: vText(11.5, color: VColors.muted)),
      ]),
    );
  }

  Widget _planCard(ScreenProfile p) {
    final lv = p.levelsAt(_distance);
    return VCard(
      gradient: const LinearGradient(colors: [Color(0xFF0D3B4F), Color(0xFF14223A)]),
      borderColor: Colors.transparent,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.auto_awesome_rounded, color: Color(0xFF00D9FF)),
          const SizedBox(width: 8),
          Text('إعداد تلقائي حسب جهازك', style: vText(15, weight: FontWeight.w700, color: Colors.white)),
        ]),
        const SizedBox(height: 8),
        _wInfo('الشاشة', '${p.diagonalInches.toStringAsFixed(1)}" · ${p.ppi.round()} PPI (${p.source.ar})'),
        _wInfo('المسافة', _near ? '40 سم (مسافة القراءة)' : '${(_distance / 1000).toStringAsFixed(1)} متر'),
        if (lv.isNotEmpty) _wInfo('مدى القياس', '${AcuityMath.snellen6(lv.first)} حتى ${AcuityMath.snellen6(lv.last)}'),
        _wInfo('أكبر / أصغر حرف',
            '${AcuityMath.optotypeHeightMm(lv.isEmpty ? 1.0 : lv.first, _distance).toStringAsFixed(1)} / ${AcuityMath.optotypeHeightMm(lv.isEmpty ? 0.0 : lv.last, _distance).toStringAsFixed(2)} ملم'),
        _wInfo('السطوع', 'يُرفع إلى الأقصى تلقائياً أثناء الفحص'),
        if (p.cardRecommended || p.needsCard)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InkWell(
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const ScreenCalibrationScreen()));
                if (!mounted) return;
                await ScreenProfileService.instance.load(context, refresh: true);
                await _load();
              },
              child: Text('⚠️ يُنصح بمعايرة الشاشة بالبطاقة لدقة أعلى — اضغط هنا', style: vText(13, color: const Color(0xFFFFC107))),
            ),
          ),
      ]),
    );
  }

  Widget _wInfo(String l, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(l, style: vText(13, color: Colors.white70))),
          Flexible(child: Text(v, textAlign: TextAlign.left, style: vText(13, color: Colors.white, weight: FontWeight.w600))),
        ]),
      );

  Widget _switch(String title, String sub, bool v, ValueChanged<bool>? on, IconData icon) => SwitchListTile(
        value: v,
        onChanged: on,
        activeColor: VColors.cyan,
        secondary: Icon(icon, color: VColors.cyan),
        title: Text(title, style: vText(14, weight: FontWeight.w600)),
        subtitle: Text(sub, style: vText(12, color: VColors.muted)),
      );

  Widget _field(TextEditingController c, String hint, TextInputType type) => TextField(
        controller: c,
        keyboardType: type,
        style: vText(14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: vText(13, color: VColors.muted),
          filled: true,
          fillColor: VColors.card,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: VColors.border)),
        ),
      );

  Widget _checklist() {
    final List<String> items;
    final dist = (_distance / 1000).toStringAsFixed(1);
    if (_near) {
      items = const [
        'أمسك الهاتف أمام عينيك على مسافة القراءة (40 سم) — الكاميرا ستساعدك.',
        'إذا كنت تستخدم نظارة قراءة فالبسها وفعّل خيار النظارة.',
        'الفحص بالعينين معاً، وأجب بالسحب في اتجاه أذرع الحرف E.',
        'غرفة مضاءة جيداً، بدون انعكاس ضوء على الشاشة.',
      ];
    } else if (_response == ResponseMode.headGesture) {
      items = [
        'ضع الهاتف على حامل أو رف بمستوى العينين، والشاشة تواجهك.',
        'قف على بعد $dist م — التطبيق يعرض المسافة ويُنبّهك.',
        'قبل الفحص معايرة سريعة: انظر مستقيماً، ثم يميناً، ثم أعلى.',
        'أجب بتحريك رأسك في اتجاه أذرع الحرف، وأغمض عينيك ثانية إذا لم ترَه.',
        'غطِّ العين الأخرى بالكف أو بغطاء عين.',
      ];
    } else if (_optotype == OptotypeType.hotv) {
      items = [
        'أعطِ الطفل بطاقة عليها الحروف H O T V (يمكن رسمها على ورقة) ليشير إلى الحرف المطابق.',
        'المساعد يمسك الهاتف على بعد $dist م ويضغط الحرف الذي أشار إليه الطفل.',
        'غطِّ عين الطفل الأخرى بلاصق أو غطاء عين (الأطفال يختلسون النظر من بين الأصابع).',
      ];
    } else {
      items = [
        'المساعد يمسك الهاتف أو يضعه على حامل بارتفاع العينين.',
        'يقف المفحوص على بعد $dist م من الشاشة.',
        'يشير المفحوص بيده لاتجاه أذرع الحرف E، والمساعد يسحب على الشاشة بنفس الاتجاه.',
        'تُغطّى العين الأخرى بالكف (دون ضغط) أو بغطاء عين.',
        'غرفة مضاءة جيداً، بدون انعكاس ضوء على الشاشة.',
      ];
    }
    return VCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('قبل البدء', style: vText(15, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        ...items.map((t) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.check_circle_outline_rounded, color: VColors.green, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(t, style: vText(13, height: 1.5))),
              ]),
            )),
      ]),
    );
  }
}
