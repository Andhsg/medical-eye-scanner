import 'package:flutter/foundation.dart';

/// Medical System Logger
/// Centralized logging for the entire diagnostic pipeline
/// Enables 'Chain of Evidence' tracing for production validation
class MedicalLogger {
  static const String _tag = '🏥 MEDICAL';
  static bool verbose = true;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Core Pipeline Stages
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void pipelineStart() {
    if (!verbose) return;
    _printDivider();
    debugPrint('$_tag ══════════════════════════════════════════════');
    debugPrint('$_tag ║  DIAGNOSIS PIPELINE STARTED                  ║');
    debugPrint('$_tag ══════════════════════════════════════════════');
    debugPrint('$_tag Timestamp: ${DateTime.now().toIso8601String()}');
  }
  
  static void pipelineComplete(int totalMs) {
    if (!verbose) return;
    debugPrint('$_tag ──────────────────────────────────────────────');
    debugPrint('$_tag ✓ PIPELINE COMPLETE - Total: ${totalMs}ms');
    debugPrint('$_tag ══════════════════════════════════════════════\n');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Camera & Vision Pipeline
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void cameraInit(int durationMs) {
    if (!verbose) return;
    debugPrint('$_tag [CAMERA] Initialized in ${durationMs}ms');
  }
  
  static void cameraCapture(int width, int height) {
    if (!verbose) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    debugPrint('$_tag [CAMERA] Frame captured: ${width}x$height @ $ts');
  }
  
  static void yoloDetection(bool found, int durationMs, {String? region}) {
    if (!verbose) return;
    if (found) {
      debugPrint('$_tag [YOLO] ✓ Eye detected in ${durationMs}ms - Region: $region');
    } else {
      debugPrint('$_tag [YOLO] ✗ No eye detected (${durationMs}ms)');
    }
  }
  
  static void scleraExtraction(int r, int g, int b, int pixelCount, double confidence, int durationMs) {
    if (!verbose) return;
    debugPrint('$_tag [SCLERA] Extraction complete (${durationMs}ms)');
    debugPrint('$_tag [SCLERA] RGB: ($r, $g, $b) | Pixels: $pixelCount | Confidence: ${(confidence * 100).toStringAsFixed(1)}%');
  }
  
  static void svdCorrection(List<double> factors, int durationMs) {
    if (!verbose) return;
    debugPrint('$_tag [SVD] Spectral correction applied (${durationMs}ms)');
    debugPrint('$_tag [SVD] Correction factors: R=${factors[0].toStringAsFixed(3)}, G=${factors[1].toStringAsFixed(3)}, B=${factors[2].toStringAsFixed(3)}');
  }
  
  static void lightingCheck(double lux, bool acceptable) {
    if (!verbose) return;
    final status = acceptable ? '✓ OK' : '⚠ WARNING';
    debugPrint('$_tag [LIGHT] Lux estimate: ${lux.toStringAsFixed(0)} - $status');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Sensor Integration
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void sensorConnection(String type, bool connected) {
    if (!verbose) return;
    final status = connected ? '✓ Connected' : '✗ Disconnected';
    debugPrint('$_tag [SENSOR] $type: $status');
  }
  
  static void sensorReading(String type, double value, String unit) {
    if (!verbose) return;
    debugPrint('$_tag [SENSOR] $type: ${value.toStringAsFixed(1)} $unit');
  }
  
  static void fallbackWarning(String field, double defaultValue) {
    debugPrint('');
    debugPrint('$_tag ⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠');
    debugPrint('$_tag [WARNING] Using Default $field: $defaultValue');
    debugPrint('$_tag ⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠⚠');
    debugPrint('');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Multimodal Vector Trace
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void multimodalVector(List<double> vector, {
    bool hbFromSensor = false,
    bool rgbFromCamera = false,
    bool spo2FromSensor = false,
  }) {
    if (!verbose) return;
    debugPrint('$_tag ──────────────────────────────────────────────');
    debugPrint('$_tag │  7-INPUT MULTIMODAL VECTOR                   │');
    debugPrint('$_tag ──────────────────────────────────────────────');
    debugPrint('$_tag │ [0] Hemoglobin:  ${vector[0].toStringAsFixed(2)} g/dL  ${hbFromSensor ? "(SENSOR)" : "(DEFAULT)"}');
    debugPrint('$_tag │ [1] R:           ${vector[1].toStringAsFixed(0)}       ${rgbFromCamera ? "(CAMERA)" : "(DEFAULT)"}');
    debugPrint('$_tag │ [2] G:           ${vector[2].toStringAsFixed(0)}       ${rgbFromCamera ? "(CAMERA)" : "(DEFAULT)"}');
    debugPrint('$_tag │ [3] B:           ${vector[3].toStringAsFixed(0)}       ${rgbFromCamera ? "(CAMERA)" : "(DEFAULT)"}');
    debugPrint('$_tag │ [4] SpO2:        ${vector[4].toStringAsFixed(1)} %     ${spo2FromSensor ? "(SENSOR)" : "(DEFAULT)"}');
    debugPrint('$_tag │ [5] Skin Tone:   ${vector[5].toStringAsFixed(0)}       (USER)');
    debugPrint('$_tag │ [6] Age:         ${vector[6].toStringAsFixed(0)}       (USER)');
    debugPrint('$_tag ──────────────────────────────────────────────');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Inference
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void inferenceStart() {
    if (!verbose) return;
    debugPrint('$_tag [INFERENCE] Starting model prediction...');
  }
  
  static void inferenceResult(String prediction, double confidence, List<double> probs, int durationMs) {
    if (!verbose) return;
    debugPrint('$_tag [INFERENCE] Complete in ${durationMs}ms');
    debugPrint('$_tag [INFERENCE] Prediction: $prediction');
    debugPrint('$_tag [INFERENCE] Confidence: ${(confidence * 100).toStringAsFixed(1)}%');
    debugPrint('$_tag [INFERENCE] Probabilities:');
    debugPrint('$_tag [INFERENCE]   Anemia:        ${(probs[0] * 100).toStringAsFixed(1)}%');
    debugPrint('$_tag [INFERENCE]   Jaundice:      ${(probs[1] * 100).toStringAsFixed(1)}%');
    debugPrint('$_tag [INFERENCE]   Conjunctivitis:${(probs[2] * 100).toStringAsFixed(1)}%');
    debugPrint('$_tag [INFERENCE]   Normal:        ${(probs[3] * 100).toStringAsFixed(1)}%');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Conflict Resolution Engine
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void conflictCheck(String check, bool passed, {String? detail}) {
    if (!verbose) return;
    final status = passed ? '✓' : '✗';
    debugPrint('$_tag [CONFLICT] $status $check${detail != null ? " - $detail" : ""}');
  }
  
  static void conflictDetected(String reason) {
    debugPrint('');
    debugPrint('$_tag ╔══════════════════════════════════════════════╗');
    debugPrint('$_tag ║  ⚠ CONFLICT DETECTED                         ║');
    debugPrint('$_tag ╠══════════════════════════════════════════════╣');
    debugPrint('$_tag ║ $reason');
    debugPrint('$_tag ╚══════════════════════════════════════════════╝');
    debugPrint('');
  }
  
  static void conflictResolution(List<String> warnings) {
    if (!verbose) return;
    debugPrint('$_tag [CONFLICT] Resolution complete');
    if (warnings.isEmpty) {
      debugPrint('$_tag [CONFLICT] ✓ No conflicts detected - Data consistent');
    } else {
      debugPrint('$_tag [CONFLICT] ⚠ ${warnings.length} warning(s):');
      for (var w in warnings) {
        debugPrint('$_tag [CONFLICT]   → $w');
      }
    }
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // BLoC State Transitions
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void blocEvent(String bloc, String event) {
    if (!verbose) return;
    debugPrint('$_tag [BLOC] $bloc ← $event');
  }
  
  static void blocTransition(String bloc, String from, String to) {
    if (!verbose) return;
    debugPrint('$_tag [BLOC] $bloc: $from → $to');
  }
  
  static void blocError(String bloc, String error) {
    debugPrint('$_tag [BLOC] ✗ $bloc Error: $error');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Isolate Logs
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void isolateStart(String name) {
    if (!verbose) return;
    debugPrint('$_tag [ISOLATE] Starting: $name');
  }
  
  static void isolateComplete(String name, int durationMs) {
    if (!verbose) return;
    debugPrint('$_tag [ISOLATE] Complete: $name (${durationMs}ms)');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Helpers
  // ═══════════════════════════════════════════════════════════════════════════
  
  static void _printDivider() {
    debugPrint('');
  }
  
  static void info(String message) {
    if (!verbose) return;
    debugPrint('$_tag [INFO] $message');
  }
  
  static void error(String message) {
    debugPrint('$_tag [ERROR] ✗ $message');
  }
  
  static void debug(String message) {
    if (!verbose) return;
    debugPrint('$_tag [DEBUG] $message');
  }
}
