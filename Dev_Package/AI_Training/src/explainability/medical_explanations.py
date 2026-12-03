#!/usr/bin/env python3
"""
Medical-Safe Explanations Module (Updated Format)
Provides legally compliant, multi-language explanations for AI diagnoses.
Direct professional wording with disease name and confidence percentage.
"""
from typing import Dict, List, Optional, Tuple
from dataclasses import dataclass
from enum import Enum
import numpy as np


class Language(Enum):
    ENGLISH = "en"
    ARABIC = "ar"       


@dataclass
class MedicalExplanation:
    """Medical-safe explanation for a prediction"""
    language: Language
    # Primary heading: Disease Name (Arabic Name) - XX.X%
    primary_heading: str
    # Direct result statement
    result_statement: str
    # Clinical observation detail
    clinical_observation: str
    # Area focus for GradCAM
    area_focus: str
    # Recommendation
    recommendation: str
    # Disclaimer
    disclaimer: str
    # Confidence percentage (for UI gauge)
    confidence_percent: float
    # Disease name for display
    disease_name: str
    disease_name_arabic: str
    
    def to_dict(self) -> Dict:
        return {
            'language': self.language.value,
            'primary_heading': self.primary_heading,
            'result_statement': self.result_statement,
            'clinical_observation': self.clinical_observation,
            'area_focus': self.area_focus,
            'recommendation': self.recommendation,
            'disclaimer': self.disclaimer,
            'confidence_percent': self.confidence_percent,
            'disease_name': self.disease_name,
            'disease_name_arabic': self.disease_name_arabic,
        }


class MedicalExplanationGenerator:
    """
    Generates legally compliant, medical-safe explanations.
    Format: [Disease Name] (Arabic) - [Confidence]%
    Direct professional wording with clinical observations.
    """
    
    def __init__(self):
        self._init_templates()
    
    def _init_templates(self):
        """Initialize explanation templates for all conditions"""
        
        self.conditions = {
            'anemia': {
                'name_en': 'Anemia',
                'name_ar': 'فقر الدم',
                'observation_en': 'noticeable paleness in the conjunctival tissue',
                'observation_ar': 'شحوب واضح في الملتحمة',
                'area_en': 'The highlighted area shows paleness detected in the conjunctival tissue.',
                'area_ar': 'المنطقة المُظللة توضح الشحوب المرصود في نسيج الملتحمة.',
                'recommendation_en': 'A complete blood count (CBC) test is recommended.',
                'recommendation_ar': 'يُنصح بإجراء فحص تعداد الدم الكامل (CBC).',
            },
            'jaundice': {
                'name_en': 'Jaundice',
                'name_ar': 'اليرقان',
                'observation_en': 'yellowish discoloration in the sclera (white of the eye)',
                'observation_ar': 'تلون أصفر في صُلبة العين (الجزء الأبيض)',
                'area_en': 'The highlighted area shows yellow discoloration detected in the sclera.',
                'area_ar': 'المنطقة المُظللة توضح التلون الأصفر المرصود في صُلبة العين.',
                'recommendation_en': 'Liver function tests are recommended.',
                'recommendation_ar': 'يُنصح بإجراء فحوصات وظائف الكبد.',
            },
            'conjunctivitis': {
                'name_en': 'Conjunctivitis',
                'name_ar': 'التهاب الملتحمة',
                'observation_en': 'redness and inflammation in the eye',
                'observation_ar': 'احمرار والتهاب في العين',
                'area_en': 'The highlighted area shows redness and inflammation detected.',
                'area_ar': 'المنطقة المُظللة توضح الاحمرار والالتهاب المرصود.',
                'recommendation_en': 'Consult an eye care specialist if symptoms persist.',
                'recommendation_ar': 'يُنصح بمراجعة أخصائي العيون إذا استمرت الأعراض.',
            },
            'normal': {
                'name_en': 'Normal',
                'name_ar': 'طبيعي',
                'observation_en': 'no significant abnormalities',
                'observation_ar': 'لا تغيرات غير طبيعية ملحوظة',
                'area_en': 'No areas of concern were highlighted.',
                'area_ar': 'لم تُظلل أي مناطق مثيرة للقلق.',
                'recommendation_en': 'Continue regular health monitoring.',
                'recommendation_ar': 'استمر في المتابعة الصحية الدورية.',
            },
        }
        
        self.disclaimer_en = "⚠️ This is an AI-assisted screening tool and does not constitute a medical diagnosis. Always consult a qualified healthcare professional."
        self.disclaimer_ar = "⚠️ هذه أداة فحص مدعومة بالذكاء الاصطناعي ولا تُشكل تشخيصاً طبياً. يُرجى دائماً استشارة متخصص رعاية صحية مؤهل."
    
    def generate(self,
                 prediction: str,
                 confidence: float,
                 language: Language = Language.ENGLISH) -> MedicalExplanation:
        """
        Generate medical-safe explanation with updated format.
        
        Args:
            prediction: Predicted condition ('anemia', 'jaundice', 'conjunctivitis', 'normal')
            confidence: Prediction confidence (0-1)
            language: Output language
            
        Returns:
            MedicalExplanation object with new format
        """
        condition = self.conditions.get(prediction, self.conditions['normal'])
        confidence_percent = round(confidence * 100, 1)
        
        if language == Language.ARABIC:
            return self._generate_arabic(condition, confidence_percent)
        else:
            return self._generate_english(condition, confidence_percent)
    
    def _generate_english(self, condition: Dict, confidence_percent: float) -> MedicalExplanation:
        """Generate English explanation"""
        name_en = condition['name_en']
        name_ar = condition['name_ar']
        
        # Primary heading: Disease Name (Arabic) - XX.X%
        primary_heading = f"{name_en} ({name_ar}) - {confidence_percent}%"
        
        # Direct result statement
        if name_en == 'Normal':
            result_statement = f"Result: No abnormalities detected. System analysis shows {confidence_percent}% confidence that the eye appears healthy."
        else:
            result_statement = f"Result: Signs of {name_en} detected. System analysis shows a {confidence_percent}% confidence level based on {condition['observation_en']}."
        
        return MedicalExplanation(
            language=Language.ENGLISH,
            primary_heading=primary_heading,
            result_statement=result_statement,
            clinical_observation=condition['observation_en'],
            area_focus=condition['area_en'],
            recommendation=condition['recommendation_en'],
            disclaimer=self.disclaimer_en,
            confidence_percent=confidence_percent,
            disease_name=name_en,
            disease_name_arabic=name_ar,
        )
    
    def _generate_arabic(self, condition: Dict, confidence_percent: float) -> MedicalExplanation:
        """Generate Arabic explanation"""
        name_en = condition['name_en']
        name_ar = condition['name_ar']
        
        # Primary heading: Arabic Name (English) - XX.X%
        primary_heading = f"{name_ar} ({name_en}) - {confidence_percent}%"
        
        # Direct result statement in Arabic
        if name_en == 'Normal':
            result_statement = f"النتيجة: لم تُرصد أي تغيرات غير طبيعية. يشير تحليل النظام بنسبة ثقة {confidence_percent}% إلى أن العين تبدو سليمة."
        else:
            result_statement = f"النتيجة: رصد علامات {name_ar}. يشير تحليل النظام بنسبة ثقة {confidence_percent}% إلى وجود {condition['observation_ar']}."
        
        return MedicalExplanation(
            language=Language.ARABIC,
            primary_heading=primary_heading,
            result_statement=result_statement,
            clinical_observation=condition['observation_ar'],
            area_focus=condition['area_ar'],
            recommendation=condition['recommendation_ar'],
            disclaimer=self.disclaimer_ar,
            confidence_percent=confidence_percent,
            disease_name=name_en,
            disease_name_arabic=name_ar,
        )
    
    def generate_bilingual(self,
                          prediction: str,
                          confidence: float) -> Dict[str, MedicalExplanation]:
        """Generate explanations in both Arabic and English."""
        return {
            'en': self.generate(prediction, confidence, Language.ENGLISH),
            'ar': self.generate(prediction, confidence, Language.ARABIC)
        }
    
    def format_for_display(self, explanation: MedicalExplanation) -> str:
        """Format explanation for terminal/display"""
        lines = [
            f"═══════════════════════════════════════════════════",
            f"  {explanation.primary_heading}",
            f"═══════════════════════════════════════════════════",
            "",
            explanation.result_statement,
            "",
            f"🔍 {explanation.area_focus}",
            "",
            f"💡 {explanation.recommendation}",
            "",
            explanation.disclaimer,
        ]
        return "\n".join(lines)


# Convenience functions
def get_safe_explanation(prediction: str, 
                        confidence: float, 
                        language: str = "en") -> Dict:
    """Get medical-safe explanation for a prediction."""
    lang = Language.ARABIC if language == "ar" else Language.ENGLISH
    generator = MedicalExplanationGenerator()
    explanation = generator.generate(prediction, confidence, lang)
    return explanation.to_dict()


def get_bilingual_explanation(prediction: str, confidence: float) -> Dict:
    """Get explanation in both English and Arabic"""
    generator = MedicalExplanationGenerator()
    explanations = generator.generate_bilingual(prediction, confidence)
    return {
        'en': explanations['en'].to_dict(),
        'ar': explanations['ar'].to_dict()
    }


def main():
    """Test the updated medical explanation generator"""
    print("=" * 60)
    print("UPDATED MEDICAL EXPLANATION FORMAT TEST")
    print("=" * 60)
    
    generator = MedicalExplanationGenerator()
    
    test_cases = [
        ('anemia', 0.985),
        ('jaundice', 0.876),
        ('conjunctivitis', 0.723),
        ('normal', 0.945)
    ]
    
    for prediction, confidence in test_cases:
        print(f"\n{'='*60}")
        print(f"CONDITION: {prediction.upper()} | CONFIDENCE: {confidence*100:.1f}%")
        print("="*60)
        
        # English
        exp_en = generator.generate(prediction, confidence, Language.ENGLISH)
        print("\n📌 ENGLISH:")
        print(generator.format_for_display(exp_en))
        
        # Arabic
        exp_ar = generator.generate(prediction, confidence, Language.ARABIC)
        print("\n📌 ARABIC:")
        print(generator.format_for_display(exp_ar))
    
    print("\n" + "="*60)
    print("✓ Updated format test complete!")


if __name__ == '__main__':
    main()
