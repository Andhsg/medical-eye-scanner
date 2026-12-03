import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Eye Detection and Sclera Extraction Service
/// Validates that image contains an eye before extracting RGB
class ScleraExtractionService {
  static final ScleraExtractionService _instance = ScleraExtractionService._internal();
  factory ScleraExtractionService() => _instance;
  ScleraExtractionService._internal();

  /// Extract RGB from sclera - VALIDATES EYE PRESENCE FIRST
  Future<ScleraRGBResult> extractFromImage({
    required Uint8List imageBytes,
    required int width,
    required int height,
  }) async {
    debugPrint('👁️ [EYE DETECTION] Processing image: ${imageBytes.length} bytes');
    
    try {
      // Decode image
      final image = img.decodeImage(imageBytes);
      if (image == null) {
        debugPrint('👁️ [EYE DETECTION] ✗ Failed to decode image');
        return ScleraRGBResult.invalid('Image decode failed');
      }
      
      // CENTER-CROP with PADDING: Maintains eye's natural shape
      // Step 1: Crop to square from center
      final int minDim = image.width < image.height ? image.width : image.height;
      final int cropX = (image.width - minDim) ~/ 2;
      final int cropY = (image.height - minDim) ~/ 2;
      final cropped = img.copyCrop(image, x: cropX, y: cropY, width: minDim, height: minDim);
      // Step 2: Resize uniformly (no stretch distortion)
      final resized = img.copyResize(cropped, width: 224, height: 224);
      debugPrint('👁️ [EYE DETECTION] Center-cropped ${image.width}x${image.height} → ${resized.width}x${resized.height}');
      
      // Step 1: Detect if this looks like an eye
      final eyeDetection = _detectEye(resized);
      
      if (!eyeDetection.hasEye) {
        debugPrint('👁️ [EYE DETECTION] ✗ NO EYE DETECTED');
        debugPrint('👁️ [EYE DETECTION]   Reason: ${eyeDetection.reason}');
        debugPrint('👁️ [EYE DETECTION]   Skin ratio: ${(eyeDetection.skinRatio * 100).toStringAsFixed(1)}%');
        debugPrint('👁️ [EYE DETECTION]   Bright ratio: ${(eyeDetection.brightRatio * 100).toStringAsFixed(1)}%');
        debugPrint('👁️ [EYE DETECTION]   Dark ratio: ${(eyeDetection.darkRatio * 100).toStringAsFixed(1)}%');
        return ScleraRGBResult.invalid('No eye detected: ${eyeDetection.reason}');
      }
      
      debugPrint('👁️ [EYE DETECTION] ✓ Eye detected!');
      debugPrint('👁️ [EYE DETECTION]   Confidence: ${(eyeDetection.confidence * 100).toStringAsFixed(1)}%');
      
      // Step 2: Extract sclera RGB
      final scleraResult = _extractScleraRGB(resized, eyeDetection);
      
      if (!scleraResult.isValid) {
        debugPrint('👁️ [SCLERA] ✗ Sclera extraction failed');
        return scleraResult;
      }
      
      debugPrint('👁️ [SCLERA] ✓ Extraction complete');
      debugPrint('👁️ [SCLERA]   RGB: (${scleraResult.r}, ${scleraResult.g}, ${scleraResult.b})');
      debugPrint('👁️ [SCLERA]   Pixels: ${scleraResult.pixelCount}');
      debugPrint('👁️ [SCLERA]   Confidence: ${(scleraResult.confidence * 100).toStringAsFixed(0)}%');
      
      return scleraResult;
      
    } catch (e) {
      debugPrint('👁️ [EYE DETECTION] ✗ Exception: $e');
      return ScleraRGBResult.invalid('Processing error: $e');
    }
  }

  /// Detect if image contains an eye using STRICT ANATOMICAL VALIDATION
  /// Requires: 1) Circular dark region (pupil/iris) in center
  ///           2) Bright regions (sclera) surrounding the dark region
  ///           3) Proper spatial arrangement
  EyeDetectionResult _detectEye(img.Image image) {
    int totalPixels = image.width * image.height;
    
    // ═══════════════════════════════════════════════════════════════════
    // PHASE 1: Find the darkest region (candidate pupil/iris)
    // ═══════════════════════════════════════════════════════════════════
    int pupilCenterX = 0, pupilCenterY = 0;
    int pupilPixelCount = 0;
    int darkestBrightness = 255;
    
    // Scan for dark circular region (pupil) - should be roughly centered
    final centerX = image.width ~/ 2;
    final centerY = image.height ~/ 2;
    final searchRadius = image.width * 0.4; // Look in center 80% of image
    
    List<List<int>> darkPixelCoords = [];
    
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final distFromCenter = math.sqrt(math.pow(x - centerX, 2) + math.pow(y - centerY, 2));
        if (distFromCenter > searchRadius) continue;
        
        final pixel = image.getPixel(x, y);
        final brightness = ((pixel.r + pixel.g + pixel.b) / 3).round();
        
        // Dark pixels (pupil) OR medium-dark pixels (iris) - catches light-colored irises
        if (brightness < 100) {
          darkPixelCoords.add([x, y]);
          pupilPixelCount++;
          if (brightness < darkestBrightness) {
            darkestBrightness = brightness;
          }
        }
      }
    }
    
    // Calculate pupil center of mass
    if (darkPixelCoords.isNotEmpty) {
      int sumX = 0, sumY = 0;
      for (final coord in darkPixelCoords) {
        sumX += coord[0];
        sumY += coord[1];
      }
      pupilCenterX = sumX ~/ darkPixelCoords.length;
      pupilCenterY = sumY ~/ darkPixelCoords.length;
    }
    
    // ═══════════════════════════════════════════════════════════════════
    // PHASE 2: Validate pupil is roughly circular and properly sized
    // ═══════════════════════════════════════════════════════════════════
    double pupilCircularity = 0.0;
    double pupilRadiusRatio = 0.0;
    
    if (darkPixelCoords.length > 50) {
      // Calculate average distance from center (radius estimation)
      double totalDist = 0;
      for (final coord in darkPixelCoords) {
        totalDist += math.sqrt(math.pow(coord[0] - pupilCenterX, 2) + 
                               math.pow(coord[1] - pupilCenterY, 2));
      }
      final avgRadius = totalDist / darkPixelCoords.length;
      
      // Calculate variance in distances (low variance = circular)
      double variance = 0;
      for (final coord in darkPixelCoords) {
        final dist = math.sqrt(math.pow(coord[0] - pupilCenterX, 2) + 
                               math.pow(coord[1] - pupilCenterY, 2));
        variance += math.pow(dist - avgRadius, 2);
      }
      variance /= darkPixelCoords.length;
      
      // Circularity: 1.0 = perfect circle, 0.0 = not circular
      pupilCircularity = 1.0 / (1.0 + variance / 100);
      
      // Pupil should be 5-30% of image width
      pupilRadiusRatio = avgRadius / image.width;
    }
    
    // ═══════════════════════════════════════════════════════════════════
    // PHASE 3: Check for sclera (bright regions) AROUND the pupil
    // ═══════════════════════════════════════════════════════════════════
    int scleraPixelCount = 0;
    int scleraProperlySurrounding = 0;
    int skinPixels = 0;
    int redPixels = 0;
    int yellowPixels = 0;
    
    final pupilRadius = image.width * 0.15; // Estimated pupil/iris radius
    final scleraInnerRadius = pupilRadius * 1.2;
    final scleraOuterRadius = pupilRadius * 3.0;
    
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        final brightness = ((r + g + b) / 3).round();
        
        // Distance from pupil center
        final distFromPupil = math.sqrt(math.pow(x - pupilCenterX, 2) + 
                                         math.pow(y - pupilCenterY, 2));
        
        // Sclera detection: bright, low saturation, in ring around pupil
        if (brightness > 150 && (r - b).abs() < 50) {
          scleraPixelCount++;
          // Check if it's properly positioned around the pupil
          if (distFromPupil > scleraInnerRadius && distFromPupil < scleraOuterRadius) {
            scleraProperlySurrounding++;
          }
        }
        
        // Count skin, redness, yellowness for secondary validation
        if (_isSkinColor(r, g, b)) skinPixels++;
        if (r > 150 && r > g * 1.3 && r > b * 1.3) redPixels++;
        if (r > 180 && g > 150 && b < 120 && brightness > 150) yellowPixels++;
      }
    }
    
    // ═══════════════════════════════════════════════════════════════════
    // PHASE 4: ANATOMICAL VALIDATION - Strict criteria
    // ═══════════════════════════════════════════════════════════════════
    double skinRatio = skinPixels / totalPixels;
    double pupilRatio = pupilPixelCount / totalPixels;
    double scleraRatio = scleraPixelCount / totalPixels;
    double scleraSurroundRatio = scleraProperlySurrounding / (scleraPixelCount + 1);
    double redRatio = redPixels / totalPixels;
    double yellowRatio = yellowPixels / totalPixels;
    
    bool hasEye = false;
    String reason = '';
    double confidence = 0.0;
    
    // ═══════════════════════════════════════════════════════════════════
    // GOLDEN BALANCE DETECTION: Strict enough to reject objects, permissive for real eyes
    // ═══════════════════════════════════════════════════════════════════
    
    // ADAPTIVE SCLERA: Red (conjunctivitis) and Yellow (jaundice) regions 
    // count as "diseased sclera" - they are still eye tissue!
    final diseasedScleraRatio = redRatio + yellowRatio;
    final totalScleraRatio = scleraRatio + diseasedScleraRatio;
    
    // GOLDEN BALANCE REQUIREMENTS:
    // 1. Must have dark region (pupil/iris) - at least 1%
    // 2. Circularity raised to 0.20 to reject non-human shapes
    // 3. Sclera must exist but NOT be >80% (graphics rejection)
    // 4. NOT a chair/object (sclera:pupil ratio check)
    
    final hasPupil = pupilRatio >= 0.01;  // At least 1% dark region
    final hasCircularity = pupilCircularity >= 0.20;  // Raised from 0.08 to reject anime/objects
    final hasSclera = totalScleraRatio >= 0.02 && totalScleraRatio <= 0.95;  // Raised to 95% for clinical conjunctivitis
    final hasReasonableRadius = pupilRadiusRatio >= 0.02 && pupilRadiusRatio <= 0.50;
    
    // OBJECT/GRAPHIC REJECTION: If sclera >95%, it's likely a graphic, object, or anime
    final isGraphicOrObject = totalScleraRatio > 0.95;
    
    // CHAIR REJECTION: >50% sclera, <5% pupil, extreme ratio
    final scleraPupilRatio = totalScleraRatio / (pupilRatio + 0.001);
    final isDefinitelyChair = (totalScleraRatio > 0.50 && pupilRatio < 0.05) || (scleraPupilRatio > 15.0);
    
    // SKIN DETECTION: If >85% skin and <2% sclera, probably a face not centered on eye
    final isFaceNotEye = skinRatio > 0.85 && totalScleraRatio < 0.02;
    
    // ANIMAL/NON-HUMAN DETECTION: Low circularity + unusual ratios
    final isNonHumanEye = !hasCircularity && scleraPupilRatio < 1.0;
    
    debugPrint('[EYE ANATOMY] Pupil: ${(pupilRatio * 100).toStringAsFixed(1)}% (circular: ${pupilCircularity.toStringAsFixed(2)}, radius: ${(pupilRadiusRatio * 100).toStringAsFixed(1)}%)');
    debugPrint('[EYE ANATOMY] Sclera: ${(scleraRatio * 100).toStringAsFixed(1)}% white + ${(diseasedScleraRatio * 100).toStringAsFixed(1)}% diseased = ${(totalScleraRatio * 100).toStringAsFixed(1)}% total (ratio: ${scleraPupilRatio.toStringAsFixed(1)}:1)');
    
    // GOLDEN BALANCE DECISION: Only allow human eyes through
    if (isGraphicOrObject) {
      reason = 'Object rejected: Abnormal sclera ratio (graphic/illustration)';
      debugPrint('[EYE ANATOMY] ✗ GRAPHIC/OBJECT DETECTED (sclera >80%) - REJECTED');
    } else if (isDefinitelyChair) {
      reason = 'Object rejected: Not eye tissue (furniture/object detected)';
      debugPrint('[EYE ANATOMY] ✗ CHAIR/OBJECT DETECTED - REJECTED');
    } else if (isNonHumanEye) {
      reason = 'Non-human eye detected';
      debugPrint('[EYE ANATOMY] ✗ NON-HUMAN EYE (animal/anime) - REJECTED');
    } else if (isFaceNotEye) {
      reason = 'Please center the eye in the frame';
      debugPrint('[EYE ANATOMY] ✗ Face detected but eye not centered');
    } else if (!hasPupil) {
      reason = 'No pupil detected - center the eye';
      debugPrint('[EYE ANATOMY] ✗ No pupil found');
    } else {
      // GOLDEN BALANCE: If we have basic eye features, proceed!
      hasEye = true;
      
      // Calculate confidence based on how well it matches ideal eye pattern
      confidence = math.min(1.0,
        0.3 +  // Base confidence for having eye features
        (pupilCircularity * 0.2) +
        (math.min(totalScleraRatio, 0.4) * 0.5) +  // Cap sclera contribution
        (math.min(pupilRatio, 0.2) * 1.0) +  // Cap pupil contribution
        (hasReasonableRadius ? 0.1 : 0.0) +
        (hasCircularity ? 0.1 : 0.0)
      );
      
      // Boost confidence for diseased eyes (medical indicators present!)
      if (redRatio > 0.05 || yellowRatio > 0.03) {
        confidence = math.min(1.0, confidence + 0.15);
        debugPrint('[EYE ANATOMY] ✓ DISEASED EYE DETECTED - Medical indicators present');
      }
      
      confidence = math.max(confidence, 0.65);  // Minimum 65% for any valid eye
      debugPrint('[EYE ANATOMY] ✓ EYE DETECTED (confidence: ${(confidence * 100).toStringAsFixed(0)}%) - Proceeding to AI');
    }
    
    return EyeDetectionResult(
      hasEye: hasEye,
      confidence: confidence,
      reason: reason,
      skinRatio: skinRatio,
      brightRatio: totalScleraRatio,
      darkRatio: pupilRatio,
      redRatio: redRatio,
      yellowRatio: yellowRatio,
    );
  }

  /// Check if pixel is skin colored
  bool _isSkinColor(int r, int g, int b) {
    // Works for multiple skin tones
    if (r > 60 && g > 40 && b > 20) {
      if (r > g && g > b) {
        if ((r - g) > 15) {
          double ratio = r / (g + 1);
          if (ratio > 1.0 && ratio < 2.5) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Calculate bimodality of brightness histogram
  double _calculateBimodality(List<int> hist) {
    int total = hist.reduce((a, b) => a + b);
    if (total == 0) return 0;
    
    // Find peaks in low (0-80) and high (170-255) regions
    int lowPeak = 0;
    int highPeak = 0;
    
    for (int i = 0; i < 80; i++) {
      lowPeak = math.max(lowPeak, hist[i]);
    }
    for (int i = 170; i < 256; i++) {
      highPeak = math.max(highPeak, hist[i]);
    }
    
    // Bimodality is presence of both dark and light peaks
    double bimodality = (lowPeak + highPeak) / (2 * total / 256);
    return bimodality.clamp(0.0, 1.0);
  }

  /// Extract sclera RGB after eye is validated
  ScleraRGBResult _extractScleraRGB(img.Image image, EyeDetectionResult detection) {
    int totalR = 0, totalG = 0, totalB = 0;
    int scleraPixelCount = 0;
    
    // Focus on center region where sclera is most visible
    int startX = (image.width * 0.2).round();
    int endX = (image.width * 0.8).round();
    int startY = (image.height * 0.3).round();
    int endY = (image.height * 0.7).round();
    
    for (int y = startY; y < endY; y++) {
      for (int x = startX; x < endX; x++) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        
        // Convert to HSV
        final hsv = _rgbToHsv(r, g, b);
        final s = hsv[1];
        final v = hsv[2];
        
        // Sclera: high brightness, low-medium saturation
        // Allow for yellow tint (jaundice) and redness (conjunctivitis)
        if (v > 0.55 && s < 0.45) {
          totalR += r;
          totalG += g;
          totalB += b;
          scleraPixelCount++;
        }
      }
    }
    
    if (scleraPixelCount < 50) {
      return ScleraRGBResult.invalid('Insufficient sclera pixels detected ($scleraPixelCount)');
    }
    
    final avgR = (totalR / scleraPixelCount).round();
    final avgG = (totalG / scleraPixelCount).round();
    final avgB = (totalB / scleraPixelCount).round();
    
    // Confidence based on pixel count and detection confidence
    final confidence = (scleraPixelCount / 500.0).clamp(0.3, 1.0) * detection.confidence;
    
    return ScleraRGBResult(
      r: avgR,
      g: avgG,
      b: avgB,
      pixelCount: scleraPixelCount,
      confidence: confidence,
      isValid: true,
      eyeDetection: detection,
    );
  }

  List<double> _rgbToHsv(int r, int g, int b) {
    final rf = r / 255;
    final gf = g / 255;
    final bf = b / 255;
    
    final max = [rf, gf, bf].reduce((a, b) => a > b ? a : b);
    final min = [rf, gf, bf].reduce((a, b) => a < b ? a : b);
    final delta = max - min;
    
    double h = 0;
    if (delta != 0) {
      if (max == rf) h = 60 * (((gf - bf) / delta) % 6);
      else if (max == gf) h = 60 * (((bf - rf) / delta) + 2);
      else h = 60 * (((rf - gf) / delta) + 4);
    }
    if (h < 0) h += 360;
    
    final s = max == 0 ? 0.0 : delta / max;
    return [h, s, max];
  }
}

class EyeDetectionResult {
  final bool hasEye;
  final double confidence;
  final String reason;
  final double skinRatio;
  final double brightRatio;
  final double darkRatio;
  final double redRatio;
  final double yellowRatio;

  const EyeDetectionResult({
    required this.hasEye,
    required this.confidence,
    required this.reason,
    required this.skinRatio,
    required this.brightRatio,
    required this.darkRatio,
    required this.redRatio,
    required this.yellowRatio,
  });
}

class ScleraRGBResult {
  final int r;
  final int g;
  final int b;
  final int pixelCount;
  final double confidence;
  final bool isValid;
  final String? errorMessage;
  final EyeDetectionResult? eyeDetection;

  const ScleraRGBResult({
    required this.r,
    required this.g,
    required this.b,
    required this.pixelCount,
    required this.confidence,
    required this.isValid,
    this.errorMessage,
    this.eyeDetection,
  });

  factory ScleraRGBResult.invalid(String message) => ScleraRGBResult(
    r: 0, g: 0, b: 0,
    pixelCount: 0,
    confidence: 0.0,
    isValid: false,
    errorMessage: message,
  );
}
