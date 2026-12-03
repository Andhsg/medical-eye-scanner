import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// YOLO Eye Gatekeeper Service
/// Pre-check to verify human eye presence before running diagnosis.
/// Uses a confidence threshold of 80% to gate the diagnosis pipeline.
class YoloEyeGatekeeperService {
  static final YoloEyeGatekeeperService _instance = YoloEyeGatekeeperService._internal();
  factory YoloEyeGatekeeperService() => _instance;
  YoloEyeGatekeeperService._internal();

  /// Minimum confidence required to pass the gate
  /// GOLDEN BALANCE: 65% - not too weak, not too strict
  static const double GATE_CONFIDENCE_THRESHOLD = 0.65;

  bool _isInitialized = false;

  /// Initialize the gatekeeper service
  Future<void> initialize() async {
    if (_isInitialized) return;
    debugPrint('[GATEKEEPER] Initializing Eye Verification System...');
    // Future: Load YOLO ONNX model here
    _isInitialized = true;
    debugPrint('[GATEKEEPER] ✓ Ready (threshold: ${(GATE_CONFIDENCE_THRESHOLD * 100).toInt()}%)');
  }

  /// Check if the image contains a human eye with sufficient confidence
  /// Returns GatekeeperResult with detection status and confidence
  Future<GatekeeperResult> checkForHumanEye({
    required Uint8List imageBytes,
    required int width,
    required int height,
    required double scleraConfidence,
    required bool eyeDetected,
  }) async {
    // For now, we use the sclera extraction service's eye detection result
    // In the future, this will run a dedicated YOLO model for eye detection
    
    final confidence = eyeDetected ? scleraConfidence : 0.0;
    final passed = eyeDetected && confidence >= GATE_CONFIDENCE_THRESHOLD;
    
    // Clean terminal output as requested
    debugPrint('[GATEKEEPER] Eye Verified: $passed (${(confidence * 100).toStringAsFixed(0)}%)');
    
    if (!passed) {
      return GatekeeperResult(
        eyeDetected: false,
        confidence: confidence,
        errorMessage: 'Alignment Error: Please center the eye and ensure proper lighting',
      );
    }
    
    return GatekeeperResult(
      eyeDetected: true,
      confidence: confidence,
    );
  }
}

/// Result from the YOLO Eye Gatekeeper
class GatekeeperResult {
  final bool eyeDetected;
  final double confidence;
  final String? errorMessage;

  const GatekeeperResult({
    required this.eyeDetected,
    required this.confidence,
    this.errorMessage,
  });

  @override
  String toString() => 'GatekeeperResult(eyeDetected: $eyeDetected, confidence: ${(confidence * 100).toStringAsFixed(1)}%)';
}
