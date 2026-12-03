  import 'dart:async';
import 'dart:typed_data';
import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../core/services/pytorch_inference_service.dart';
import '../../../core/services/sclera_extraction_service.dart';
import '../../../core/services/sensor_status_service.dart';
import '../../../core/services/esp32_sensor_service.dart';
import '../../../core/services/yolo_eye_gatekeeper_service.dart';
import '../../../core/services/inference_service.dart' as base_inference;
import '../../../core/engines/temporal_health_analyzer.dart';
import '../../../core/utils/medical_logger.dart';
import '../../../data/explanations/medical_explanations.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CONSTANTS
// ═══════════════════════════════════════════════════════════════════════════

const double CONFIDENCE_THRESHOLD = 0.85; // 85% minimum confidence (OOD-tested)
const double MIN_LUX_THRESHOLD = 200.0;   // Minimum acceptable lighting
const double MAX_LUX_THRESHOLD = 800.0;   // Maximum acceptable lighting

// ═══════════════════════════════════════════════════════════════════════════
// EVENTS
// ═══════════════════════════════════════════════════════════════════════════

abstract class DiagnosisEvent extends Equatable {
  const DiagnosisEvent();
  @override
  List<Object?> get props => [];
}

class InitializeDiagnosis extends DiagnosisEvent {}
class CaptureImage extends DiagnosisEvent {
  final Uint8List imageBytes;
  final int width;
  final int height;
  final double? lightingLux;
  const CaptureImage({required this.imageBytes, this.width = 224, this.height = 224, this.lightingLux});
  @override
  List<Object?> get props => [imageBytes, width, height, lightingLux];
}
class ToggleLanguage extends DiagnosisEvent {}
class ToggleHeatmap extends DiagnosisEvent {}
class ResetDiagnosis extends DiagnosisEvent {}

// ═══════════════════════════════════════════════════════════════════════════
// STATES
// ═══════════════════════════════════════════════════════════════════════════

abstract class DiagnosisState extends Equatable {
  const DiagnosisState();
  @override
  List<Object?> get props => [];
}

class DiagnosisInitial extends DiagnosisState {}

class DiagnosisReady extends DiagnosisState {
  final bool modelLoaded;
  final bool sensorsReady;
  final String message;
  const DiagnosisReady({this.modelLoaded = false, this.sensorsReady = false, this.message = ''});
  @override
  List<Object?> get props => [modelLoaded, sensorsReady, message];
}

class Processing extends DiagnosisState {
  final String stage;
  const Processing(this.stage);
  @override
  List<Object?> get props => [stage];
}

class WaitingForData extends DiagnosisState {
  final String message;
  final String? suggestion;
  const WaitingForData({required this.message, this.suggestion});
  @override
  List<Object?> get props => [message, suggestion];
}

class DiagnosisInconclusive extends DiagnosisState {
  final double confidence;
  final String suggestedPrediction;
  final List<double> probabilities;
  final List<String> reasons;
  
  const DiagnosisInconclusive({
    required this.confidence,
    required this.suggestedPrediction,
    required this.probabilities,
    required this.reasons,
  });
  @override
  List<Object?> get props => [confidence, suggestedPrediction, probabilities, reasons];
}

class DiagnosisComplete extends DiagnosisState {
  final DiagnosisResult result;
  final ExplanationResult explanation;
  final SafetyResult safety;
  final bool isArabic;
  final bool showHeatmap;
  final bool isPreliminary;
  final List<double> sensorVector;
  final List<ConflictWarning> conflicts;

  const DiagnosisComplete({
    required this.result,
    required this.explanation,
    required this.safety,
    this.isArabic = false,
    this.showHeatmap = false,
    this.isPreliminary = false,
    required this.sensorVector,
    this.conflicts = const [],
  });

  DiagnosisComplete copyWith({bool? isArabic, bool? showHeatmap, ExplanationResult? explanation}) {
    return DiagnosisComplete(
      result: result,
      explanation: explanation ?? this.explanation,
      safety: safety,
      isArabic: isArabic ?? this.isArabic,
      showHeatmap: showHeatmap ?? this.showHeatmap,
      isPreliminary: isPreliminary,
      sensorVector: sensorVector,
      conflicts: conflicts,
    );
  }

  @override
  List<Object?> get props => [result, explanation, safety, isArabic, showHeatmap, isPreliminary, sensorVector, conflicts];
}

class DiagnosisError extends DiagnosisState {
  final String message;
  const DiagnosisError(this.message);
  @override
  List<Object?> get props => [message];
}

// ═══════════════════════════════════════════════════════════════════════════
// DATA CLASSES
// ═══════════════════════════════════════════════════════════════════════════

class DiagnosisResult {
  final String prediction;
  final double confidence;
  final List<double> probabilities;
  final int inferenceTimeMs;
  final bool isRealInference;
  final bool passedConfidenceThreshold;

  const DiagnosisResult({
    required this.prediction,
    required this.confidence,
    required this.probabilities,
    required this.inferenceTimeMs,
    required this.isRealInference,
    required this.passedConfidenceThreshold,
  });
}

class SafetyResult {
  final bool hasWarnings;
  final List<String> warnings;
  final bool requiresRepeat;

  const SafetyResult({this.hasWarnings = false, this.warnings = const [], this.requiresRepeat = false});
}

class ConflictWarning {
  final String type;
  final String message;
  final String resolution;

  const ConflictWarning({required this.type, required this.message, required this.resolution});
}

// ═══════════════════════════════════════════════════════════════════════════
// BLOC - MEDICAL GRADE
// ═══════════════════════════════════════════════════════════════════════════

class DiagnosisBloc extends Bloc<DiagnosisEvent, DiagnosisState> {
  final PytorchInferenceService _inferenceService = PytorchInferenceService();
  final ScleraExtractionService _scleraService = ScleraExtractionService();
  final SensorStatusService _sensorService = SensorStatusService();
  final ESP32SensorService _esp32Service = ESP32SensorService();
  final YoloEyeGatekeeperService _eyeGatekeeper = YoloEyeGatekeeperService();
  final TemporalHealthAnalyzer _healthAnalyzer = TemporalHealthAnalyzer();

  DiagnosisBloc() : super(DiagnosisInitial()) {
    on<InitializeDiagnosis>(_onInitialize);
    on<CaptureImage>(_onCaptureImage);
    on<ToggleLanguage>(_onToggleLanguage);
    on<ToggleHeatmap>(_onToggleHeatmap);
    on<ResetDiagnosis>(_onReset);
  }

  Future<void> _onInitialize(InitializeDiagnosis event, Emitter<DiagnosisState> emit) async {
    MedicalLogger.info('Initializing Medical Eye Scanner...');
    MedicalLogger.info('Confidence Threshold: ${(CONFIDENCE_THRESHOLD * 100).toInt()}%');
    
    await _eyeGatekeeper.initialize();
    final modelLoaded = await _inferenceService.loadModel();
    await _esp32Service.initialize();
    
    emit(DiagnosisReady(
      modelLoaded: modelLoaded,
      sensorsReady: _esp32Service.currentStatus.isConnected,
      message: 'Ready',
    ));
  }

  Future<void> _onCaptureImage(CaptureImage event, Emitter<DiagnosisState> emit) async {
    final pipelineStart = DateTime.now();
    MedicalLogger.pipelineStart();
    
    try {
      // ═══════════════════════════════════════════════════════════════════
      // GATE 1: Validate Image Data
      // ═══════════════════════════════════════════════════════════════════
      if (event.imageBytes.isEmpty) {
        emit(const WaitingForData(message: 'No image captured', suggestion: 'Try again'));
        return;
      }
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 2: Eye Detection & Sclera Extraction
      // ═══════════════════════════════════════════════════════════════════
      emit(const Processing('Detecting eye...'));
      
      final scleraResult = await _scleraService.extractFromImage(
        imageBytes: event.imageBytes,
        width: event.width,
        height: event.height,
      );
      
      if (!scleraResult.isValid) {
        MedicalLogger.error('EYE DETECTION FAILED: ${scleraResult.errorMessage}');
        emit(WaitingForData(
          message: '❌ Real Eye Not Detected',
          suggestion: scleraResult.errorMessage ?? 'Position eye in frame',
        ));
        return;
      }
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 2.5: YOLO Eye Gatekeeper (80% threshold)
      // ═══════════════════════════════════════════════════════════════════
      final gateResult = await _eyeGatekeeper.checkForHumanEye(
        imageBytes: event.imageBytes,
        width: event.width,
        height: event.height,
        scleraConfidence: scleraResult.confidence,
        eyeDetected: scleraResult.isValid,
      );
      
      if (!gateResult.eyeDetected) {
        MedicalLogger.error(gateResult.errorMessage ?? 'Error: No human eye detected');
        emit(DiagnosisError(gateResult.errorMessage ?? 'Error: No human eye detected'));
        return;
      }
      
      MedicalLogger.info('');
      MedicalLogger.info('╔══════════════════════════════════════════╗');
      MedicalLogger.info('║  EYE VERIFIED - SCLERA RGB EXTRACTED     ║');
      MedicalLogger.info('╠══════════════════════════════════════════╣');
      MedicalLogger.info('║  R: ${scleraResult.r.toString().padLeft(3)}                                ║');
      MedicalLogger.info('║  G: ${scleraResult.g.toString().padLeft(3)}                                ║');
      MedicalLogger.info('║  B: ${scleraResult.b.toString().padLeft(3)}                                ║');
      MedicalLogger.info('║  Pixels: ${scleraResult.pixelCount.toString().padLeft(5)}                          ║');
      MedicalLogger.info('║  Gate: ${(gateResult.confidence * 100).toStringAsFixed(0)}%                              ║');
      MedicalLogger.info('╚══════════════════════════════════════════╝');
      MedicalLogger.info('');
      // Production Verification Log
      debugPrint('[GATEKEEPER] Eye Verified: True');
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 3: Build Sensor Vector with Conflict Detection
      // ═══════════════════════════════════════════════════════════════════
      emit(const Processing('Building sensor vector...'));
      
      final esp32Status = _esp32Service.currentStatus;
      final hasSensors = esp32Status.isConnected && esp32Status.hasMAXData;
      
      double hemoglobin = 14.0;
      double spo2 = 98.0;
      final conflicts = <ConflictWarning>[];
      
      if (hasSensors) {
        final esp32Data = _esp32Service.getSensorVector(
          skinTone: _sensorService.currentData.skinTone,
          age: _sensorService.currentData.age,
        );
        hemoglobin = esp32Data[0];
        spo2 = esp32Data[4];
        MedicalLogger.info('ESP32 DATA: Hb=$hemoglobin, SpO2=$spo2');
      } else {
        MedicalLogger.fallbackWarning('Hb (no sensor)', hemoglobin);
      }
      
      final sensorVector = <double>[
        hemoglobin,
        scleraResult.r.toDouble(),
        scleraResult.g.toDouble(),
        scleraResult.b.toDouble(),
        spo2,
        _sensorService.currentData.skinTone.toDouble(),
        _sensorService.currentData.age.toDouble(),
      ];
      
      MedicalLogger.multimodalVector(sensorVector,
        hbFromSensor: hasSensors,
        rgbFromCamera: true,
        spo2FromSensor: hasSensors,
      );
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 4: Run AI Inference
      // ═══════════════════════════════════════════════════════════════════
      emit(const Processing('Running AI inference...'));
      
      final inferenceStart = DateTime.now();
      final result = await _inferenceService.predict(
        imageBytes: event.imageBytes,
        sensorData: sensorVector,
        imageWidth: event.width,
        imageHeight: event.height,
      );
      final inferenceTime = DateTime.now().difference(inferenceStart).inMilliseconds;
      
      if (!result.isSuccess) {
        emit(DiagnosisError('AI inference failed: ${result.errorMessage}'));
        return;
      }
      
      MedicalLogger.info('');
      MedicalLogger.info('╔══════════════════════════════════════════╗');
      MedicalLogger.info('║  ANALYSIS RESULT                         ║');
      MedicalLogger.info('╠══════════════════════════════════════════╣');
      MedicalLogger.info('║  Prediction: ${result.prediction.padRight(25)}║');
      MedicalLogger.info('║  Confidence: ${(result.confidence * 100).toStringAsFixed(1)}%                        ║');
      MedicalLogger.info('║  Time: ${inferenceTime}ms                            ║');
      MedicalLogger.info('║  Mode: ${result.isRealModel ? "AI Model" : "Heuristic"}                       ║');
      MedicalLogger.info('╚══════════════════════════════════════════╝');
      
      // Clean terminal output as requested
      debugPrint('[AI] Confidence: ${(result.confidence * 100).toStringAsFixed(0)}%');
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 5: Confidence Threshold Check
      // ═══════════════════════════════════════════════════════════════════
      final passedThreshold = result.confidence >= CONFIDENCE_THRESHOLD;
      
      if (!passedThreshold) {
        MedicalLogger.info('');
        MedicalLogger.error('⚠️ CONFIDENCE BELOW THRESHOLD (${(result.confidence * 100).toStringAsFixed(1)}% < ${(CONFIDENCE_THRESHOLD * 100).toInt()}%)');
        MedicalLogger.error('⚠️ RESULT: INCONCLUSIVE - RETEST REQUIRED');
        MedicalLogger.info('');
        
        final reasons = <String>[
          'Confidence ${(result.confidence * 100).toStringAsFixed(1)}% is below ${(CONFIDENCE_THRESHOLD * 100).toInt()}% threshold',
        ];
        
        if (!hasSensors) reasons.add('No physiological sensor data available');
        if (scleraResult.pixelCount < 3000) reasons.add('Limited sclera region detected');
        
        emit(DiagnosisInconclusive(
          confidence: result.confidence,
          suggestedPrediction: result.prediction,
          probabilities: result.probabilities,
          reasons: reasons,
        ));
        
        final totalTime = DateTime.now().difference(pipelineStart).inMilliseconds;
        MedicalLogger.pipelineComplete(totalTime);
        return;
      }
      
      // ═══════════════════════════════════════════════════════════════════
      // GATE 6: Conflict Resolution
      // ═══════════════════════════════════════════════════════════════════
      emit(const Processing('Checking conflicts...'));
      
      // Conflict: Default Hb + Anemia prediction
      if (!hasSensors && result.prediction == 'anemia') {
        MedicalLogger.info('');
        MedicalLogger.error('🔴 CONFLICT DETECTED: Default Hb (14.0) vs Anemia prediction');
        MedicalLogger.error('🔴 Resolution: High uncertainty without real Hb measurement');
        MedicalLogger.info('');
        
        conflicts.add(ConflictWarning(
          type: 'sensor_image_mismatch',
          message: 'Anemia detected from image but Hb is default (14.0 g/dL)',
          resolution: 'Connect ESP32 sensor for accurate Hb measurement',
        ));
      }
      
      // Conflict: Low RGB brightness + Normal prediction
      final avgBrightness = (scleraResult.r + scleraResult.g + scleraResult.b) / 3;
      if (avgBrightness < 150 && result.prediction == 'normal') {
        MedicalLogger.error('🔴 CONFLICT: Low sclera brightness (${avgBrightness.toStringAsFixed(0)}) vs Normal prediction');
        conflicts.add(ConflictWarning(
          type: 'brightness_conflict',
          message: 'Low sclera brightness detected but classified as Normal',
          resolution: 'Improve lighting conditions and retest',
        ));
      }
      
      // Conflict: Yellow RGB + Non-jaundice prediction
      final yellowness = (scleraResult.r + scleraResult.g) / 2 - scleraResult.b;
      if (yellowness > 40 && result.prediction != 'jaundice') {
        MedicalLogger.error('🔴 CONFLICT: Yellow sclera tint detected but not classified as Jaundice');
        conflicts.add(ConflictWarning(
          type: 'color_conflict',
          message: 'Yellow coloration detected but classified as ${result.prediction}',
          resolution: 'Consider liver function test',
        ));
      }
      
      // ═══════════════════════════════════════════════════════════════════
      // SUCCESS: Build Final Result
      // ═══════════════════════════════════════════════════════════════════
      final warnings = <String>[];
      if (!hasSensors) warnings.add('No ESP32 sensor - using default Hb/SpO2');
      for (final conflict in conflicts) {
        warnings.add('⚠️ ${conflict.message}');
      }
      
      final diagnosisResult = DiagnosisResult(
        prediction: result.prediction,
        confidence: result.confidence,
        probabilities: result.probabilities,
        inferenceTimeMs: inferenceTime,
        isRealInference: result.isRealModel,
        passedConfidenceThreshold: passedThreshold,
      );
      
      final explanation = MedicalExplanations.getExplanation(
        result.prediction,
        result.confidence,
        false,
      );
      
      final totalTime = DateTime.now().difference(pipelineStart).inMilliseconds;
      MedicalLogger.pipelineComplete(totalTime);
      
      emit(DiagnosisComplete(
        result: diagnosisResult,
        explanation: explanation,
        safety: SafetyResult(hasWarnings: warnings.isNotEmpty, warnings: warnings),
        isPreliminary: !hasSensors,
        sensorVector: sensorVector,
        conflicts: conflicts,
      ));
      
    } catch (e) {
      MedicalLogger.error('Pipeline error: $e');
      emit(DiagnosisError('Analysis failed: $e'));
    }
  }

  void _onToggleLanguage(ToggleLanguage event, Emitter<DiagnosisState> emit) {
    if (state is DiagnosisComplete) {
      final current = state as DiagnosisComplete;
      final newArabic = !current.isArabic;
      final newExplanation = MedicalExplanations.getExplanation(
        current.result.prediction, current.result.confidence, newArabic);
      emit(current.copyWith(isArabic: newArabic, explanation: newExplanation));
    }
  }

  void _onToggleHeatmap(ToggleHeatmap event, Emitter<DiagnosisState> emit) {
    if (state is DiagnosisComplete) {
      final current = state as DiagnosisComplete;
      emit(current.copyWith(showHeatmap: !current.showHeatmap));
    }
  }

  void _onReset(ResetDiagnosis event, Emitter<DiagnosisState> emit) {
    MedicalLogger.info('Diagnosis reset');
    emit(DiagnosisReady(
      modelLoaded: _inferenceService.isLoaded,
      sensorsReady: _esp32Service.currentStatus.isConnected,
      message: 'Ready for next scan',
    ));
  }
}
