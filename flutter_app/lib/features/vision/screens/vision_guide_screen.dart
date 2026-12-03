import 'package:flutter/material.dart';

import '../services/voice_guide.dart';
import '../widgets/instruction_scene.dart';
import '../widgets/vision_ui.dart';

class GuidePage {
  final SceneKind scene;
  final String title;
  final List<String> points;
  final String? label;
  const GuidePage(this.scene, this.title, this.points, {this.label});
}

/// Illustrated step-by-step user guide (animated 3D scenes + spoken guidance).
class VisionGuideScreen extends StatefulWidget {
  final List<GuidePage>? pages;
  final String title;
  const VisionGuideScreen({super.key, this.pages, this.title = 'دليل الاستخدام المصوّر'});

  static const List<GuidePage> all = [
    GuidePage(SceneKind.lighting, 'الإضاءة والمكان', [
      'غرفة مضاءة جيداً، والضوء من الجانب أو من خلفك.',
      'لا يوجد انعكاس ضوء أو شمس على الشاشة.',
      'نظّف الشاشة. التطبيق يرفع السطوع إلى الأقصى تلقائياً.',
    ]),
    GuidePage(SceneKind.cardCalibration, 'معايرة الشاشة (مرة واحدة)', [
      'يتعرف التطبيق على أبعاد شاشتك تلقائياً.',
      'للتأكيد: ضع بطاقة بنكية على الشاشة وطابق الإطار مع حوافها.',
      'تُحفظ المعايرة وتُستخدم في كل الفحوصات.',
    ]),
    GuidePage(SceneKind.distanceHelper, 'الفحص البعيد مع مساعد', [
      'يقف المفحوص على بعد 2 متر من الشاشة (التطبيق يحسب المسافة الأنسب لهاتفك).',
      'المساعد يمسك الهاتف بمستوى العينين، والكاميرا الأمامية تقيس المسافة باستمرار.',
      'يشير المفحوص لاتجاه أذرع الحرف E، والمساعد يسحب بنفس الاتجاه.',
    ], label: '2 م'),
    GuidePage(SceneKind.distanceSelf, 'الفحص البعيد بدون مساعد', [
      'ضع الهاتف على حامل أو مسنده على رف بمستوى العينين.',
      'قف على المسافة التي يعرضها التطبيق.',
      'أجب بحركة رأسك: يمين/يسار/أعلى/أسفل، وأغمض عينيك ثانية إذا لم ترَ الحرف.',
    ], label: '2 م'),
    GuidePage(SceneKind.headGestures, 'حركات الرأس للإجابة', [
      'قبل البدء: معايرة سريعة للحركات (يمين ثم أعلى).',
      'حرّك رأسك بوضوح ثم عد للوضع المستقيم قبل الحرف التالي.',
      'إغماض العينين ثانية كاملة = لا أرى.',
    ]),
    GuidePage(SceneKind.coverEye, 'تغطية العين', [
      'غطِّ العين الأخرى بالكف دون ضغط، أو بغطاء عين.',
      'أبقِ العينين مفتوحتين خلف الكف.',
      'لا تنظر من بين الأصابع.',
    ]),
    GuidePage(SceneKind.pinhole, 'اختبار الثقب', [
      'اثقب ورقة مقوّاة بسن قلم: ثقب واحد بقطر 1–2 ملم.',
      'انظر من الثقب إلى الشاشة مع تغطية العين الأخرى.',
      'إذا تحسنت الرؤية فالسبب غالباً يُصحَّح بالنظارة.',
    ]),
    GuidePage(SceneKind.nearHold, 'الإبصار القريب', [
      'أمسك الهاتف على مسافة القراءة 40 سم.',
      'البس نظارة القراءة إن كنت تستخدمها.',
      'الكاميرا تعرض المسافة الفعلية وتعدّل حجم الحرف.',
    ], label: '40 سم'),
    GuidePage(SceneKind.farPoint, 'قياس أرقام النظارة: نقطة البعد', [
      'بدون نظارة، وغطِّ عيناً واحدة.',
      'ابدأ والهاتف قريب والخطوط واضحة، ثم أبعده ببطء.',
      'اضغط "بدأ يتشوش" عند أول تشوش للخطوط. نكرر 3 مرات لكل اتجاه.',
    ]),
    GuidePage(SceneKind.nearPoint, 'قياس إضافة القراءة: نقطة القُرب', [
      'بنظارتك البعيدة إن وُجدت، وبالعينين معاً.',
      'قرّب الهاتف ببطء حتى يبدأ النص الصغير بالتشوش ثم اضغط.',
      'يُحسب منها رقم ADD المناسب للقراءة.',
    ]),
    GuidePage(SceneKind.amsler, 'شبكة أمسلر', [
      'على مسافة 33 سم، مع تغطية عين.',
      'ثبّت نظرك على النقطة الوسطى.',
      'المس المربعات التي تبدو فيها الخطوط متموجة أو مفقودة.',
    ], label: '33 سم'),
  ];

  @override
  State<VisionGuideScreen> createState() => _VisionGuideScreenState();
}

class _VisionGuideScreenState extends State<VisionGuideScreen> {
  final _pc = PageController();
  int _i = 0;

  List<GuidePage> get _pages => widget.pages ?? VisionGuideScreen.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _speak(0));
  }

  @override
  void dispose() {
    VoiceGuide.instance.stop();
    _pc.dispose();
    super.dispose();
  }

  void _speak(int i) {
    final p = _pages[i];
    VoiceGuide.instance.say('${p.title}. ${p.points.join(' ')}', minGap: Duration.zero);
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    return VScaffold(
      title: widget.title,
      actions: [
        IconButton(
          tooltip: 'إعادة القراءة',
          icon: const Icon(Icons.volume_up_rounded),
          onPressed: () => _speak(_i),
        ),
      ],
      body: Column(children: [
        Expanded(
          child: PageView.builder(
            controller: _pc,
            itemCount: pages.length,
            onPageChanged: (i) {
              setState(() => _i = i);
              _speak(i);
            },
            itemBuilder: (_, i) {
              final p = pages[i];
              return ListView(padding: const EdgeInsets.all(16), children: [
                InstructionScene(kind: p.scene, distanceLabel: p.label, height: 240),
                const SizedBox(height: 16),
                Text(p.title, style: vText(20, weight: FontWeight.w800)),
                const SizedBox(height: 10),
                ...p.points.asMap().entries.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: VColors.cyan, shape: BoxShape.circle),
                          child: Text('${e.key + 1}', style: vText(12, color: Colors.white, weight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(e.value, style: vText(15, height: 1.6))),
                      ]),
                    )),
              ]);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(children: [
            Text('${_i + 1} / ${pages.length}', style: vText(13, color: VColors.muted)),
            const Spacer(),
            if (_i > 0)
              TextButton(
                onPressed: () => _pc.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                child: Text('السابق', style: vText(14, color: VColors.muted)),
              ),
            const SizedBox(width: 8),
            SizedBox(
              width: 140,
              child: VPrimaryButton(
                label: _i == pages.length - 1 ? 'فهمت' : 'التالي',
                onPressed: () {
                  if (_i == pages.length - 1) {
                    Navigator.pop(context);
                  } else {
                    _pc.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                  }
                },
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
