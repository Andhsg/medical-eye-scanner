/// Medical Conflict Resolution Engine
/// Final safety gate before displaying diagnosis results to user
/// Ensures clinical safety and flags cases requiring human review

import '../services/inference_service.dart';

class MedicalConflictResolutionEngine {
  /// Confidence thresholds for safety classification
  static const double highConfidenceThreshold = 0.85;
  static const double lowConfidenceThreshold = 0.60;
  static const double modalityDisagreementThreshold = 0.30;

  /// Validate diagnosis result before display
  static SafetyResult validate(DiagnosisResult result) {
    List<String> warnings = [];
    bool requiresReview = false;
    SafetyLevel level = SafetyLevel.safe;

    // Check 1: Low confidence
    if (result.confidence < lowConfidenceThreshold) {
      warnings.add('Low confidence in prediction. Consider retaking image.');
      level = SafetyLevel.caution;
      requiresReview = true;
    } else if (result.confidence < highConfidenceThreshold) {
      warnings.add('Moderate confidence. Additional verification recommended.');
      level = SafetyLevel.caution;
    }

    // Check 2: Close probabilities (uncertain classification)
    final sortedProbs = List<double>.from(result.probabilities)..sort((a, b) => b.compareTo(a));
    if (sortedProbs.length >= 2 && (sortedProbs[0] - sortedProbs[1]) < 0.15) {
      warnings.add('Classification uncertainty detected between conditions.');
      level = SafetyLevel.caution;
    }

    // Check 3: Critical condition detection
    if (result.prediction == 'anemia' || result.prediction == 'jaundice') {
      if (result.confidence > highConfidenceThreshold) {
        warnings.add('Potential serious condition detected. Medical consultation strongly recommended.');
        level = SafetyLevel.warning;
      }
    }

    // Check 4: Consistency with historical data
    // TODO: Compare with patient's historical results

    return SafetyResult(
      canDisplay: true, // Always show, but with appropriate warnings
      safetyLevel: level,
      warnings: warnings,
      requiresHumanReview: requiresReview,
      recommendation: _getRecommendation(result, level),
    );
  }

  static String _getRecommendation(DiagnosisResult result, SafetyLevel level) {
    if (level == SafetyLevel.safe && result.prediction == 'normal') {
      return 'No immediate action required. Continue regular health monitoring.';
    } else if (level == SafetyLevel.warning) {
      return 'Please consult a healthcare provider as soon as possible.';
    } else if (result.requiresAttention) {
      return 'We recommend consulting a healthcare provider for proper evaluation.';
    } else {
      return 'Consider retaking the image in better conditions for more accurate results.';
    }
  }
}

/// Safety validation result
class SafetyResult {
  final bool canDisplay;
  final SafetyLevel safetyLevel;
  final List<String> warnings;
  final bool requiresHumanReview;
  final String recommendation;

  const SafetyResult({
    required this.canDisplay,
    required this.safetyLevel,
    required this.warnings,
    required this.requiresHumanReview,
    required this.recommendation,
  });

  bool get hasWarnings => warnings.isNotEmpty;

  /// Get color for UI display
  String get colorHex {
    switch (safetyLevel) {
      case SafetyLevel.safe:
        return '#4CAF50'; // Green
      case SafetyLevel.caution:
        return '#FF9800'; // Orange
      case SafetyLevel.warning:
        return '#F44336'; // Red
    }
  }
}

/// Safety classification levels
enum SafetyLevel {
  safe,     // Can proceed normally
  caution,  // Show with warnings
  warning,  // Urgent medical attention suggested
}
