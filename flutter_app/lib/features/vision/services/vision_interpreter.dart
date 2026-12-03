import '../models/vision_models.dart';
import 'vision_math.dart';

/// Clinical-style interpretation of vision results (screening, not diagnosis).
/// منطق التفسير والتوصيات — فرز وإحالة وليس تشخيصاً.
class VisionInterpreter {
  VisionInterpreter._();

  /// Thresholds (logMAR)
  static const double normalMax = 0.10; // 6/7.5 or better
  static const double screeningFail = 0.30; // worse than 6/12 = WHO visual impairment
  static const double nearFail = 0.30; // ≈ N6 at 40 cm (WHO near-vision impairment)
  static const double pinholeMeaningfulGain = 0.20; // ≥ 2 lines
  static const double interocularFlag = 0.20; // ≥ 2 lines difference

  static VisionSeverity eyeSeverity(EyeAcuityResult e, AcuityMode mode) {
    final v = e.effectiveLogMAR;
    if (e.offChart || v > 0.70) return VisionSeverity.urgent;
    if (v > screeningFail) return VisionSeverity.refer;
    if (v > normalMax) return VisionSeverity.watch;
    return VisionSeverity.normal;
  }

  static List<VisionRecommendation> forAcuity({
    required AcuityMode mode,
    required List<EyeAcuityResult> eyes,
    required bool withCorrection,
    int? age,
  }) {
    final recs = <VisionRecommendation>[];
    if (eyes.isEmpty) return recs;

    if (mode == AcuityMode.near) {
      final e = eyes.first;
      final v = e.effectiveLogMAR;
      if (v > nearFail) {
        final presbyopiaAge = age != null && age >= 40;
        recs.add(VisionRecommendation(
          'ضعف في الإبصار القريب',
          presbyopiaAge
              ? 'النتيجة ${e.displayLogMAR} logMAR أسوأ من حد القراءة الطبيعية (N6 تقريباً). في عمر 40 فما فوق يكون السبب غالباً طول النظر الشيخوخي؛ يُنصح بقياس إضافة القراءة (ADD) بالهاتف من «أرقام النظارة» ثم تأكيدها عند أخصائي البصريات.'
              : 'النتيجة ${e.displayLogMAR} logMAR أسوأ من حد القراءة الطبيعية (N6 تقريباً). يُنصح بفحص عند أخصائي البصريات لمعرفة السبب.',
          VisionSeverity.refer,
        ));
      } else {
        recs.add(VisionRecommendation(
          'الإبصار القريب ضمن الطبيعي',
          'النتيجة ${e.displayLogMAR} logMAR تكفي للقراءة العادية على مسافة 40 سم.',
          VisionSeverity.normal,
        ));
      }
      return recs;
    }

    // ── distance ──
    final r = eyes.where((e) => e.eye == EyeSide.right).toList();
    final l = eyes.where((e) => e.eye == EyeSide.left).toList();
    final better = eyes.map((e) => e.effectiveLogMAR).reduce((a, b) => a < b ? a : b);
    final cat = WhoCategoryX.fromLogMAR(better);

    if (cat != WhoCategory.none) {
      recs.add(VisionRecommendation(
        cat.ar,
        'حسب تصنيف منظمة الصحة العالمية للعين الأفضل (${cat.range})${withCorrection ? ' مع النظارة الحالية' : ''}. يحتاج فحصاً عند مختص العيون.',
        cat.index >= WhoCategory.moderate.index ? VisionSeverity.urgent : VisionSeverity.refer,
      ));
    }

    for (final e in eyes) {
      final v = e.effectiveLogMAR;
      if (v > screeningFail || e.offChart) {
        if (e.pinholeDone) {
          final gain = e.pinholeGain ?? 0;
          if (gain >= pinholeMeaningfulGain - 1e-9) {
            recs.add(VisionRecommendation(
              '${e.eye.ar}: تحسّن واضح مع الثقب',
              'تحسنت الرؤية ${(gain / 0.1).round()} سطر مع الثقب، والسبب غالباً عيب انكسار (قصر أو طول نظر أو استجماتيزم). الخطوة التالية: قياس أرقام النظارة بالهاتف من هذا التبويب، ثم تأكيدها عند أخصائي البصريات.',
              VisionSeverity.refer,
            ));
          } else {
            recs.add(VisionRecommendation(
              '${e.eye.ar}: لم تتحسن الرؤية مع الثقب',
              'عدم التحسن مع الثقب قد يعني سبباً غير النظارة (مثل الماء الأبيض أو مشكلة في الشبكية أو العصب). يُنصح بمراجعة طبيب العيون، ويمكن إجراء فحص العين بالذكاء الاصطناعي في التطبيق.',
              VisionSeverity.urgent,
            ));
          }
        } else {
          recs.add(VisionRecommendation(
            '${e.eye.ar}: الرؤية أقل من 6/12',
            'يُنصح بإجراء اختبار الثقب لمعرفة هل السبب نظارة أم مشكلة مرضية، ثم مراجعة مختص.',
            VisionSeverity.refer,
          ));
        }
      } else if (v > normalMax) {
        recs.add(VisionRecommendation(
          '${e.eye.ar}: انخفاض بسيط',
          'النتيجة ${e.displaySnellen6} قريبة من الطبيعي. يُنصح بإعادة الاختبار في إضاءة جيدة، وبفحص دوري.',
          VisionSeverity.watch,
        ));
      }
    }

    if (r.isNotEmpty && l.isNotEmpty) {
      final diff = (r.first.effectiveLogMAR - l.first.effectiveLogMAR).abs();
      if (diff >= interocularFlag - 1e-9) {
        recs.add(VisionRecommendation(
          'فرق واضح بين العينين',
          'الفرق ${(diff / 0.1).round()} سطر بين العينين. الفرق الكبير قد يدل على كسل عين أو مشكلة في عين واحدة، ويحتاج تقييماً عند المختص${(age != null && age < 12) ? '، وبشكل أسرع عند الأطفال' : ''}.',
          VisionSeverity.refer,
        ));
      }
    }

    if (recs.isEmpty) {
      recs.add(const VisionRecommendation(
        'الإبصار البعيد ضمن الطبيعي',
        'حدة الإبصار في العينين ضمن الحدود الطبيعية. يُنصح بفحص دوري كل سنة إلى سنتين، وفوراً عند ظهور أي تغيّر.',
        VisionSeverity.normal,
      ));
    }
    recs.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return recs;
  }

  static List<VisionRecommendation> forRefraction(
    RefractionEye right,
    RefractionEye left, {
    EyeAcuityResult? recentRight,
    EyeAcuityResult? recentLeft,
    bool recentWithCorrection = true,
  }) {
    final recs = <VisionRecommendation>[];
    String type(RefractionEye e) {
      final se = e.sphericalEquivalent;
      final parts = <String>[];
      if (se <= -0.50) parts.add('قصر نظر');
      if (se >= 0.75) parts.add('طول نظر');
      if (e.cyl.abs() >= 0.75) parts.add('استجماتيزم');
      return parts.isEmpty ? 'قريب من الطبيعي' : parts.join(' + ');
    }

    recs.add(VisionRecommendation(
      'العين اليمنى: ${type(right)}',
      'الأرقام ${right.formatted} — المكافئ الكروي ${right.sphericalEquivalent.toStringAsFixed(2)}.',
      VisionSeverity.watch,
    ));
    recs.add(VisionRecommendation(
      'العين اليسرى: ${type(left)}',
      'الأرقام ${left.formatted} — المكافئ الكروي ${left.sphericalEquivalent.toStringAsFixed(2)}.',
      VisionSeverity.watch,
    ));

    final aniso = (right.sphericalEquivalent - left.sphericalEquivalent).abs();
    if (aniso >= 1.0) {
      recs.add(VisionRecommendation(
        'اختلاف كبير بين العينين',
        'الفرق ${aniso.toStringAsFixed(2)} ديوبتر. يحتاج تأكيداً عند أخصائي البصريات قبل طلب النظارة.',
        VisionSeverity.refer,
      ));
    }
    for (final pair in [('اليمنى', right), ('اليسرى', left)]) {
      if (pair.$2.sphericalEquivalent <= -6.0) {
        recs.add(VisionRecommendation(
          'قصر نظر شديد في العين ${pair.$1}',
          'قصر النظر الشديد يرفع خطر مشاكل الشبكية؛ يُنصح بفحص قاع العين عند طبيب العيون.',
          VisionSeverity.refer,
        ));
      }
    }

    // consistency check with the latest uncorrected acuity
    if (!recentWithCorrection) {
      for (final pair in [(right, recentRight, 'اليمنى'), (left, recentLeft, 'اليسرى')]) {
        final acuity = pair.$2;
        if (acuity == null) continue;
        final se = pair.$1.sphericalEquivalent;
        if (se <= -1.25 && acuity.effectiveLogMAR <= 0.1) {
          recs.add(VisionRecommendation(
            'عدم توافق في العين ${pair.$3}',
            'الأرقام تشير إلى قصر نظر واضح بينما كانت حدة الإبصار بدون نظارة طبيعية. أعد القياس عدة مرات أو راجع أخصائي البصريات.',
            VisionSeverity.watch,
          ));
        }
      }
    }

    recs.add(const VisionRecommendation(
      'تنبيه مهم',
      'أرقام EyeQue (EyeGlass Numbers) ليست وصفة طبية، ولا تغني عن فحص العين الشامل.',
      VisionSeverity.watch,
    ));
    recs.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return recs;
  }

  static List<VisionRecommendation> forContrast(List<ContrastEyeResult> eyes, {int? age}) {
    final recs = <VisionRecommendation>[];
    for (final e in eyes) {
      final label = ContrastMath.interpret(e.logCS, age);
      if (label == 'طبيعي') continue;
      recs.add(VisionRecommendation(
        '${e.eye.ar}: حساسية تباين ${label}',
        'النتيجة ${e.logCS.toStringAsFixed(2)} log. انخفاض حساسية التباين قد يظهر مبكراً في الماء الأبيض والجلوكوما وأمراض الشبكية '
            'حتى لو كانت حدة الإبصار طبيعية، ويؤثر على القيادة ليلاً والدرج. يُنصح بفحص عند طبيب العيون.',
        e.logCS < 1.05 ? VisionSeverity.urgent : VisionSeverity.refer,
      ));
    }
    if (eyes.any((e) => e.atScreenLimit)) {
      recs.add(const VisionRecommendation(
        'وصلت لحد الشاشة',
        'قرأت أخفت مستوى تستطيع شاشة هذا الجهاز عرضه؛ حساسيتك الحقيقية قد تكون أعلى.',
        VisionSeverity.normal,
      ));
    }
    if (recs.isEmpty) {
      recs.add(const VisionRecommendation('حساسية التباين ضمن الطبيعي', 'لا توجد علامات انخفاض في رؤية التباين.', VisionSeverity.normal));
    }
    recs.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return recs;
  }

  static List<VisionRecommendation> forColor(ColorVisionResult r) {
    if (r.invalid) {
      return const [
        VisionRecommendation('النتيجة غير صالحة',
            'لم تُقرأ لوحة التجربة الواضحة. تأكد من الإضاءة وحدة الإبصار ثم أعد الفحص.', VisionSeverity.watch),
      ];
    }
    final recs = <VisionRecommendation>[];
    if (r.redGreenSuspected) {
      recs.add(VisionRecommendation(
        'اشتباه ضعف تمييز الأحمر والأخضر',
        'أُخطئ في ${r.rgTotal - r.rgCorrect} من ${r.rgTotal} لوحات. هذا النوع شائع وغالباً وراثي، ويحتاج تأكيداً بفحص ألوان معياري عند المختص. '
            'ملاحظة: جهاز EyeQue غير مناسب لمن لديه صعوبة في تمييز الأحمر والأخضر.',
        VisionSeverity.refer,
      ));
    }
    if (r.tritanSuspected) {
      recs.add(const VisionRecommendation(
        'اشتباه ضعف تمييز الأزرق والأصفر',
        'هذا النوع نادر وقد يكون مكتسباً (مثل أمراض الشبكية أو العصب البصري أو بعض الأدوية)؛ يُنصح بمراجعة طبيب العيون.',
        VisionSeverity.refer,
      ));
    }
    if (recs.isEmpty) {
      recs.add(const VisionRecommendation('تمييز الألوان ضمن الطبيعي', 'قُرئت اللوحات بشكل صحيح.', VisionSeverity.normal));
    }
    recs.add(const VisionRecommendation(
      'حدود الفحص',
      'اللوحات مصممة داخل التطبيق وتعتمد على ألوان الشاشة؛ هي فحص أولي وليست بديلاً عن اختبار الألوان المعياري.',
      VisionSeverity.watch,
    ));
    return recs;
  }

  static List<VisionRecommendation> forPhoneRefraction(
    RefractionEye right,
    RefractionEye left, {
    required List<FarPointEye> raw,
    EyeAcuityResult? recentRight,
    EyeAcuityResult? recentLeft,
    bool recentWithCorrection = true,
  }) {
    final recs = forRefraction(right, left,
        recentRight: recentRight, recentLeft: recentLeft, recentWithCorrection: recentWithCorrection);
    // replace the EyeQue-specific disclaimer
    recs.removeWhere((r) => r.title == 'تنبيه مهم');
    // little/no myopia measured but poor uncorrected acuity → hyperopia or another cause
    if (!recentWithCorrection) {
      for (final pair in [(right, recentRight, 'اليمنى'), (left, recentLeft, 'اليسرى')]) {
        final acuity = pair.$2;
        if (acuity == null) continue;
        if (pair.$1.sphericalEquivalent > -0.75 && acuity.effectiveLogMAR >= 0.30) {
          recs.add(VisionRecommendation(
            'العين ${pair.$3}: ضعف إبصار غير مفسَّر بقصر النظر',
            'حدة الإبصار بدون نظارة ${acuity.displaySnellen6} بينما لم يظهر قصر نظر يفسّرها. قد يكون السبب طول نظر (لا تقيسه هذه الطريقة) أو سبباً مرضياً — راجع أخصائي البصريات / طبيب العيون، واستخدم فحص العين بالذكاء الاصطناعي.',
            VisionSeverity.refer,
          ));
        }
      }
    }
    for (final e in raw) {
      if (e.spreadD > 0.5) {
        recs.add(VisionRecommendation(
          '${e.eye.ar}: قراءات غير ثابتة',
          'الفرق بين القراءات المتكررة ${e.spreadD.toStringAsFixed(2)} ديوبتر. أعد القياس ببطء وفي إضاءة جيدة.',
          VisionSeverity.watch,
        ));
      }
      if (e.reachLimitedA && (e.farPointsB.isEmpty || e.reachLimitedB)) {
        recs.add(VisionRecommendation(
          '${e.eye.ar}: لم يحدث تشوش حتى نهاية المسافة',
          'هذا يعني عدم وجود قصر نظر يُذكر، أو وجود طول نظر لا تقيسه هذه الطريقة. إذا كانت حدة الإبصار ضعيفة فراجع أخصائي البصريات.',
          VisionSeverity.watch,
        ));
      }
    }
    recs.add(const VisionRecommendation(
      'تنبيه مهم',
      'هذا قياس تقديري بطريقة نقطة البعد (دقته المتوقعة نحو ±0.50 ديوبتر في قصر النظر والاستجماتيزم)، '
          'ولا يقيس طول النظر بدقة، ولا يُعد وصفة نظارة. أكّد الأرقام عند أخصائي البصريات قبل طلب النظارة.',
      VisionSeverity.watch,
    ));
    recs.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return recs;
  }
}
