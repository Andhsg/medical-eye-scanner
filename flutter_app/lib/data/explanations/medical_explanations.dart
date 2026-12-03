/// Medical Explanations - Updated Format (Arabic/English)
/// Direct professional wording with disease name and confidence percentage
/// Format: [Disease Name] (Arabic Name) - [Confidence]%

class MedicalExplanations {
  static const Map<String, ConditionData> conditions = {
    'anemia': ConditionData(
      nameEn: 'Anemia',
      nameAr: 'فقر الدم',
      observationEn: 'noticeable paleness in the conjunctival tissue',
      observationAr: 'شحوب واضح في الملتحمة',
      areaEn: 'The highlighted area shows paleness detected in the conjunctival tissue.',
      areaAr: 'المنطقة المُظللة توضح الشحوب المرصود في نسيج الملتحمة.',
      recommendationEn: 'A complete blood count (CBC) test is recommended.',
      recommendationAr: 'يُنصح بإجراء فحص تعداد الدم الكامل (CBC).',
    ),
    'jaundice': ConditionData(
      nameEn: 'Jaundice',
      nameAr: 'اليرقان',
      observationEn: 'yellowish discoloration in the sclera (white of the eye)',
      observationAr: 'تلون أصفر في صُلبة العين (الجزء الأبيض)',
      areaEn: 'The highlighted area shows yellow discoloration detected in the sclera.',
      areaAr: 'المنطقة المُظللة توضح التلون الأصفر المرصود في صُلبة العين.',
      recommendationEn: 'Liver function tests are recommended.',
      recommendationAr: 'يُنصح بإجراء فحوصات وظائف الكبد.',
    ),
    'conjunctivitis': ConditionData(
      nameEn: 'Conjunctivitis',
      nameAr: 'التهاب الملتحمة',
      observationEn: 'redness and inflammation in the eye',
      observationAr: 'احمرار والتهاب في العين',
      areaEn: 'The highlighted area shows redness and inflammation detected.',
      areaAr: 'المنطقة المُظللة توضح الاحمرار والالتهاب المرصود.',
      recommendationEn: 'Consult an eye care specialist if symptoms persist.',
      recommendationAr: 'يُنصح بمراجعة أخصائي العيون إذا استمرت الأعراض.',
    ),
    'normal': ConditionData(
      nameEn: 'Normal',
      nameAr: 'طبيعي',
      observationEn: 'no significant abnormalities',
      observationAr: 'لا تغيرات غير طبيعية ملحوظة',
      areaEn: 'No areas of concern were highlighted.',
      areaAr: 'لم تُظلل أي مناطق مثيرة للقلق.',
      recommendationEn: 'Continue regular health monitoring.',
      recommendationAr: 'استمر في المتابعة الصحية الدورية.',
    ),
  };

  static const String disclaimerEn = 
      "⚠️ This is an AI-assisted screening tool and does not constitute a medical diagnosis. Always consult a qualified healthcare professional.";
  static const String disclaimerAr = 
      "⚠️ هذه أداة فحص مدعومة بالذكاء الاصطناعي ولا تُشكل تشخيصاً طبياً. يُرجى دائماً استشارة متخصص رعاية صحية مؤهل.";

  /// Generate explanation with updated format
  static ExplanationResult getExplanation(
    String prediction,
    double confidence,
    bool isArabic,
  ) {
    final condition = conditions[prediction] ?? conditions['normal']!;
    final confidencePercent = (confidence * 100).toStringAsFixed(1);
    
    if (isArabic) {
      return _generateArabic(condition, confidencePercent, confidence);
    } else {
      return _generateEnglish(condition, confidencePercent, confidence);
    }
  }

  static ExplanationResult _generateEnglish(
    ConditionData condition,
    String confidencePercent,
    double confidence,
  ) {
    // Primary heading: Disease Name (Arabic) - XX.X%
    final primaryHeading = '${condition.nameEn} (${condition.nameAr}) - $confidencePercent%';
    
    // Direct result statement
    String resultStatement;
    if (condition.nameEn == 'Normal') {
      resultStatement = 'Result: No abnormalities detected. System analysis shows $confidencePercent% confidence that the eye appears healthy.';
    } else {
      resultStatement = 'Result: Signs of ${condition.nameEn} detected. System analysis shows a $confidencePercent% confidence level based on ${condition.observationEn}.';
    }
    
    return ExplanationResult(
      primaryHeading: primaryHeading,
      resultStatement: resultStatement,
      clinicalObservation: condition.observationEn,
      areaFocus: condition.areaEn,
      recommendation: condition.recommendationEn,
      disclaimer: disclaimerEn,
      confidencePercent: confidence * 100,
      diseaseName: condition.nameEn,
      diseaseNameArabic: condition.nameAr,
      isRTL: false,
    );
  }

  static ExplanationResult _generateArabic(
    ConditionData condition,
    String confidencePercent,
    double confidence,
  ) {
    // Primary heading: Arabic Name (English) - XX.X%
    final primaryHeading = '${condition.nameAr} (${condition.nameEn}) - $confidencePercent%';
    
    // Direct result statement in Arabic
    String resultStatement;
    if (condition.nameEn == 'Normal') {
      resultStatement = 'النتيجة: لم تُرصد أي تغيرات غير طبيعية. يشير تحليل النظام بنسبة ثقة $confidencePercent% إلى أن العين تبدو سليمة.';
    } else {
      resultStatement = 'النتيجة: رصد علامات ${condition.nameAr}. يشير تحليل النظام بنسبة ثقة $confidencePercent% إلى وجود ${condition.observationAr}.';
    }
    
    return ExplanationResult(
      primaryHeading: primaryHeading,
      resultStatement: resultStatement,
      clinicalObservation: condition.observationAr,
      areaFocus: condition.areaAr,
      recommendation: condition.recommendationAr,
      disclaimer: disclaimerAr,
      confidencePercent: confidence * 100,
      diseaseName: condition.nameEn,
      diseaseNameArabic: condition.nameAr,
      isRTL: true,
    );
  }
}

/// Condition data template
class ConditionData {
  final String nameEn;
  final String nameAr;
  final String observationEn;
  final String observationAr;
  final String areaEn;
  final String areaAr;
  final String recommendationEn;
  final String recommendationAr;

  const ConditionData({
    required this.nameEn,
    required this.nameAr,
    required this.observationEn,
    required this.observationAr,
    required this.areaEn,
    required this.areaAr,
    required this.recommendationEn,
    required this.recommendationAr,
  });
}

/// Result for UI display with updated format
class ExplanationResult {
  /// Primary heading: Disease Name (Arabic) - XX.X%
  final String primaryHeading;
  /// Direct result statement with confidence
  final String resultStatement;
  /// Clinical observation detail
  final String clinicalObservation;
  /// Area focus for GradCAM
  final String areaFocus;
  /// Medical recommendation
  final String recommendation;
  /// Legal disclaimer
  final String disclaimer;
  /// Confidence percentage for gauge display
  final double confidencePercent;
  /// Disease name in English
  final String diseaseName;
  /// Disease name in Arabic
  final String diseaseNameArabic;
  /// RTL text direction
  final bool isRTL;

  const ExplanationResult({
    required this.primaryHeading,
    required this.resultStatement,
    required this.clinicalObservation,
    required this.areaFocus,
    required this.recommendation,
    required this.disclaimer,
    required this.confidencePercent,
    required this.diseaseName,
    required this.diseaseNameArabic,
    required this.isRTL,
  });
}
