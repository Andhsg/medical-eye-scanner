import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../../../core/services/pytorch_inference_service.dart';
import '../../../core/services/sclera_extraction_service.dart';
import '../../../core/services/yolo_eye_gatekeeper_service.dart';
import '../../../core/services/esp32_sensor_service.dart';
import '../widgets/forensic_gallery_widget.dart';
import 'sensor_monitor_screen.dart';

/// Desktop Diagnostic Lab Interface
/// A testing tool for validating the Vision-First model and security gatekeepers.
/// NOT the final mobile UI - this is for developer/researcher validation.
class DiagnosticLabScreen extends StatefulWidget {
  const DiagnosticLabScreen({super.key});

  @override
  State<DiagnosticLabScreen> createState() => _DiagnosticLabScreenState();
}

class _DiagnosticLabScreenState extends State<DiagnosticLabScreen> {
  // Services
  final PytorchInferenceService _inferenceService = PytorchInferenceService();
  final ScleraExtractionService _scleraService = ScleraExtractionService();
  final YoloEyeGatekeeperService _eyeGatekeeper = YoloEyeGatekeeperService();
  final ESP32SensorService _esp32Service = ESP32SensorService();

  // State
  Uint8List? _selectedImageBytes;
  String? _selectedImagePath;
  bool _isProcessing = false;
  bool _isInitialized = false;

  // Results
  String _status = 'Ready - Select an image to begin';
  String? _gatekeeperResult;
  String? _diagnosisResult;
  double? _confidence;
  List<double>? _probabilities;
  bool? _passedGate;
  bool? _passedThreshold;

  // GradCAM or rejection mask
  Uint8List? _gradcamOverlay;
  String? _rejectionReason;

  // Explainability from Python backend (4-quadrant grid)
  Uint8List? _attentionHeatmap;
  Uint8List? _saliencyMap;
  double? _visionContribution;
  double? _sensorContribution;
  double? _synergyEffect;
  String? _mostImportantFeature;
  String? _explanationText;
  bool _gradcamServerAvailable = false;

  // ═══════════════════════════════════════════════════════════════════════════
  // STRESS TEST MODE - For testing extreme sensor values
  // ═══════════════════════════════════════════════════════════════════════════
  bool _stressTestMode = false;
  double _simulatedHb = 14.0;  // Range: 5-20 (severe anemia = 7)
  double _simulatedSpO2 = 98.0; // Range: 50-100

  // GradCAM Server URL (Remote FastAPI Server)
  static const String _gradcamServerUrl = PytorchInferenceService.defaultServerUrl;

  @override
  void initState() {
    super.initState();
    _initializeServices();
  }

  Future<void> _initializeServices() async {
    debugPrint('═══════════════════════════════════════════════');
    debugPrint('   DIAGNOSTIC LAB - INITIALIZING');
    debugPrint('═══════════════════════════════════════════════');

    await _eyeGatekeeper.initialize();
    final modelLoaded = await _inferenceService.loadModel();

    setState(() {
      _isInitialized = true;
      _status = modelLoaded
          ? '✓ Model loaded (${_inferenceService.isRealModel ? "ONNX" : "Heuristic"}) - Select image'
          : '⚠ Model fallback mode - Select image';
    });

    debugPrint('[LAB] Initialization complete');
  }

  Future<void> _pickImage() async {
    // Use ForensicGallery for proper thumbnails instead of native file picker
    final path = await ForensicGalleryWidget.show(context);

    if (path != null) {
      final bytes = await File(path).readAsBytes();

      setState(() {
        _selectedImagePath = path;
        _selectedImageBytes = bytes;
        _status = 'Image loaded: ${path.split('/').last}';
        _gatekeeperResult = null;
        _diagnosisResult = null;
        _confidence = null;
        _probabilities = null;
        _passedGate = null;
        _passedThreshold = null;
        _gradcamOverlay = null;
        _rejectionReason = null;
      });

      debugPrint('[LAB] Image loaded: $path (${bytes.length} bytes)');
    }
  }

  Future<void> _runDiagnosis() async {
    if (_selectedImageBytes == null) return;

    setState(() {
      _isProcessing = true;
      _status = 'Processing...';
    });

    debugPrint('');
    debugPrint(
        '╔══════════════════════════════════════════════════════════════╗');
    debugPrint(
        '║              DIAGNOSTIC LAB - PIPELINE START                 ║');
    debugPrint(
        '╚══════════════════════════════════════════════════════════════╝');

    try {
      // ═══════════════════════════════════════════════════════════════════
      // STEP 1: YOLO GATEKEEPER (Eye Detection)
      // ═══════════════════════════════════════════════════════════════════
      setState(() => _status = 'Step 1/3: Eye Detection (YOLO Gatekeeper)...');

      // First run sclera extraction to get eye detection
      final scleraResult = await _scleraService.extractFromImage(
        imageBytes: _selectedImageBytes!,
        width: 224,
        height: 224,
      );

      // Then run gatekeeper check
      final gateResult = await _eyeGatekeeper.checkForHumanEye(
        imageBytes: _selectedImageBytes!,
        width: 224,
        height: 224,
        scleraConfidence: scleraResult.confidence,
        eyeDetected: scleraResult.isValid,
      );

      setState(() {
        _passedGate = gateResult.eyeDetected;
        _gatekeeperResult = gateResult.eyeDetected
            ? '✓ Eye Verified (${(gateResult.confidence * 100).toStringAsFixed(0)}%)'
            : '✗ ${gateResult.errorMessage ?? "No human eye detected"}';
      });

      if (!gateResult.eyeDetected) {
        setState(() {
          _status = 'ABORTED: Alignment Error';
          _diagnosisResult = 'Alignment Error: Please center eye';
          _rejectionReason = scleraResult.errorMessage ??
              'Please center the eye and ensure proper lighting';
          _isProcessing = false;
        });
        // Generate rejection mask to show "No Features Found"
        _generateRejectionMask();
        debugPrint('[LAB] Pipeline ABORTED at Gatekeeper');
        return;
      }

      // ═══════════════════════════════════════════════════════════════════════
      // STEP 2: ONNX INFERENCE (1.7MB Vision-First Model)
      // ═══════════════════════════════════════════════════════════════════════
      setState(() => _status = 'Step 2/3: Running ONNX Inference...');

      // Build sensor vector - use simulated values if stress test mode is enabled
      List<double> sensorVector;
      if (_stressTestMode) {
        // STRESS TEST: Use manually set values for testing extreme cases
        sensorVector = [
          _simulatedHb,          // Simulated Hb (e.g., 7.0 for severe anemia)
          _esp32Service.manualR,
          _esp32Service.manualG,
          _esp32Service.manualB,
          _simulatedSpO2,        // Simulated SpO2
          _esp32Service.manualSkinTone.toDouble(),
          _esp32Service.manualAge.toDouble(),
        ];
        debugPrint('[LAB] 🧪 STRESS TEST MODE ACTIVE:');
        debugPrint('  Simulated Hb=${_simulatedHb.toStringAsFixed(1)} g/dL');
        debugPrint('  Simulated SpO2=${_simulatedSpO2.toStringAsFixed(0)}%');
      } else {
        // Normal mode: use ESP32 service (live/cached/manual)
        sensorVector = _esp32Service.getSensorVector();
      }
      
      // Log the vector being used
      debugPrint('[LAB] Using ESP32 Sensor Vector:');
      debugPrint('  Hb=${sensorVector[0]}, R=${sensorVector[1]}, G=${sensorVector[2]}, B=${sensorVector[3]}');
      debugPrint('  SpO2=${sensorVector[4]} (${_stressTestMode ? "SIMULATED" : (_esp32Service.hasData ? "LIVE" : "default")})');
      debugPrint('  SkinTone=${sensorVector[5]}, Age=${sensorVector[6]}');

      final inferenceResult = await _inferenceService.predict(
        imageBytes: _selectedImageBytes!,
        sensorData: sensorVector,
        imageWidth: 224,
        imageHeight: 224,
      );

      if (!inferenceResult.isSuccess) {
        setState(() {
          _status = 'ERROR: Inference failed';
          _diagnosisResult = 'Inference Error: ${inferenceResult.errorMessage}';
          _isProcessing = false;
        });
        return;
      }

      // ═══════════════════════════════════════════════════════════════════
      // STEP 3: CONFIDENCE THRESHOLD CHECK (0.85)
      // ═══════════════════════════════════════════════════════════════════
      setState(() => _status = 'Step 3/3: Checking Confidence Threshold...');

      const threshold = 0.85;
      final passedThreshold = inferenceResult.confidence >= threshold;

      setState(() {
        _confidence = inferenceResult.confidence;
        _probabilities = inferenceResult.probabilities;
        _passedThreshold = passedThreshold;

        if (passedThreshold) {
          // Check if result was sensor-overridden
          final overridePrefix = inferenceResult.wasOverridden ? '⚠️ SENSOR OVERRIDE: ' : '';
          _diagnosisResult =
              '$overridePrefix${_capitalize(inferenceResult.prediction)}: ${(inferenceResult.confidence * 100).toStringAsFixed(1)}%';
          _status = inferenceResult.wasOverridden 
              ? 'COMPLETE: Sensor override applied'
              : 'COMPLETE: Diagnosis successful';
        } else {
          _diagnosisResult =
              'INCONCLUSIVE (${(inferenceResult.confidence * 100).toStringAsFixed(1)}% < 85%)';
          _status = 'COMPLETE: Below confidence threshold';
        }

        _isProcessing = false;
      });

      // Fetch real GradCAM from Python backend (falls back to placeholder if server unavailable)
      await _fetchRealGradCAM(sensorVector);

      debugPrint('');
      debugPrint(
          '╔══════════════════════════════════════════════════════════════╗');
      debugPrint(
          '║              DIAGNOSTIC LAB - PIPELINE COMPLETE              ║');
      debugPrint(
          '╠══════════════════════════════════════════════════════════════╣');
      debugPrint('║  Gatekeeper: ${_passedGate! ? "PASSED" : "FAILED"}');
      debugPrint('║  Prediction: ${inferenceResult.prediction}');
      debugPrint(
          '║  Confidence: ${(inferenceResult.confidence * 100).toStringAsFixed(1)}%');
      debugPrint(
          '║  Threshold:  ${passedThreshold ? "PASSED" : "FAILED"} (≥85%)');
      debugPrint(
          '║  Mode:       ${inferenceResult.isRealModel ? "AI Model" : "Heuristic"}');
      if (inferenceResult.wasOverridden) {
        debugPrint('║  ⚠️ SENSOR OVERRIDE: ${inferenceResult.overrideReason}');
      }
      debugPrint(
          '╚══════════════════════════════════════════════════════════════╝');
      debugPrint('');
    } catch (e) {
      setState(() {
        _status = 'ERROR: $e';
        _isProcessing = false;
      });
      debugPrint('[LAB] Exception: $e');
    }
  }

  /// Fetch real GradCAM from Python backend server
  Future<void> _fetchRealGradCAM(List<double> sensorData) async {
    if (_selectedImageBytes == null) return;

    try {
      debugPrint('[LAB] Calling GradCAM server at $_gradcamServerUrl/explain');

      // Encode image as base64
      final imageBase64 = base64Encode(_selectedImageBytes!);

      // Build request body
      final requestBody = jsonEncode({
        'image_base64': imageBase64,
        'sensor_data': sensorData,
      });

      // Call Python GradCAM server
      final response = await http
          .post(
            Uri.parse('$_gradcamServerUrl/explain'),
            headers: {'Content-Type': 'application/json'},
            body: requestBody,
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['success'] == true) {
          setState(() {
            _gradcamServerAvailable = true;
            _gradcamOverlay = base64Decode(data['gradcam_overlay_base64']);
            _attentionHeatmap = base64Decode(data['attention_heatmap_base64']);
            _saliencyMap = base64Decode(data['saliency_map_base64']);
            _visionContribution =
                (data['vision_contribution'] as num).toDouble();
            _sensorContribution =
                (data['sensor_contribution'] as num).toDouble();
            _synergyEffect = (data['synergy_effect'] as num).toDouble();
            _mostImportantFeature = data['most_important_feature'];
            _explanationText = data['explanation_text'];
          });

          debugPrint('[LAB] ✓ Real GradCAM received from Python backend');
          debugPrint(
              '[LAB]   Vision: ${(_visionContribution! * 100).toStringAsFixed(1)}%');
          debugPrint(
              '[LAB]   Sensor: ${(_sensorContribution! * 100).toStringAsFixed(1)}%');
          debugPrint('[LAB]   Key feature: $_mostImportantFeature');
        } else {
          debugPrint('[LAB] ✗ GradCAM server error: ${data['error']}');
          _generatePlaceholderGradCAM();
        }
      } else {
        debugPrint('[LAB] ✗ GradCAM server returned ${response.statusCode}');
        _generatePlaceholderGradCAM();
      }
    } catch (e) {
      debugPrint('[LAB] ✗ GradCAM server unreachable: $e');
      debugPrint(
          '[LAB] Using placeholder visualization (start gradcam_server.py)');
      _generatePlaceholderGradCAM();
    }
  }

  /// Fallback placeholder GradCAM when server unavailable
  void _generatePlaceholderGradCAM() {
    if (_selectedImageBytes == null) return;

    try {
      final original = img.decodeImage(_selectedImageBytes!);
      if (original == null) return;

      final resized = img.copyResize(original, width: 224, height: 224);

      // Create a simple red-tinted overlay as placeholder
      for (int y = 50; y < 174; y++) {
        for (int x = 50; x < 174; x++) {
          final pixel = resized.getPixel(x, y);
          final distance =
              ((x - 112) * (x - 112) + (y - 112) * (y - 112)).toDouble();
          final intensity = (1.0 - (distance / 5000)).clamp(0.0, 0.7);

          resized.setPixelRgba(
            x,
            y,
            (pixel.r + (255 - pixel.r) * intensity).round().clamp(0, 255),
            (pixel.g * (1 - intensity * 0.5)).round().clamp(0, 255),
            (pixel.b * (1 - intensity * 0.5)).round().clamp(0, 255),
            255,
          );
        }
      }

      final encoded = img.encodeJpg(resized);
      setState(() {
        _gradcamOverlay = Uint8List.fromList(encoded);
        _gradcamServerAvailable = false;
      });
    } catch (e) {
      debugPrint('[LAB] Placeholder GradCAM error: $e');
    }
  }

  /// Generate a "No Features Found" rejection mask when eye detection fails
  void _generateRejectionMask() {
    if (_selectedImageBytes == null) return;

    try {
      final original = img.decodeImage(_selectedImageBytes!);
      if (original == null) return;

      final resized = img.copyResize(original, width: 224, height: 224);

      // Darken the entire image and add red tint to show rejection
      for (int y = 0; y < resized.height; y++) {
        for (int x = 0; x < resized.width; x++) {
          final pixel = resized.getPixel(x, y);
          // Darken and add slight red tint
          resized.setPixelRgba(
            x,
            y,
            ((pixel.r.toInt() * 0.4) + 40).round().clamp(0, 255),
            (pixel.g.toInt() * 0.3).round().clamp(0, 255),
            (pixel.b.toInt() * 0.3).round().clamp(0, 255),
            255,
          );
        }
      }

      // Draw a large X across the image
      for (int i = 20; i < 204; i++) {
        // Main diagonal
        final y1 = i;
        final x1 = i;
        if (x1 < 224 && y1 < 224) {
          for (int t = -2; t <= 2; t++) {
            if (x1 + t >= 0 && x1 + t < 224) {
              resized.setPixelRgba(x1 + t, y1, 200, 50, 50, 255);
            }
          }
        }
        // Anti-diagonal
        final y2 = i;
        final x2 = 223 - i;
        if (x2 >= 0 && x2 < 224 && y2 < 224) {
          for (int t = -2; t <= 2; t++) {
            if (x2 + t >= 0 && x2 + t < 224) {
              resized.setPixelRgba(x2 + t, y2, 200, 50, 50, 255);
            }
          }
        }
      }

      final encoded = img.encodeJpg(resized);
      setState(() {
        _gradcamOverlay = Uint8List.fromList(encoded);
      });

      debugPrint('[LAB] Generated rejection mask: NO FEATURES FOUND');
    } catch (e) {
      debugPrint('[LAB] Rejection mask error: $e');
    }
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161B22),
        title: const Row(
          children: [
            Icon(Icons.science, color: Colors.cyan),
            SizedBox(width: 12),
            Text('Diagnostic Lab',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _isInitialized
                  ? Colors.green.withOpacity(0.2)
                  : Colors.orange.withOpacity(0.2),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  _isInitialized ? Icons.check_circle : Icons.hourglass_empty,
                  size: 14,
                  color: _isInitialized ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 6),
                Text(
                  _isInitialized ? 'Model Ready' : 'Loading...',
                  style: TextStyle(
                    color: _isInitialized ? Colors.green : Colors.orange,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left Panel: Image Selection & Preview
            Expanded(
              flex: 1,
              child: _buildImagePanel(),
            ),
            const SizedBox(width: 24),
            // Right Panel: Results & GradCAM
            Expanded(
              flex: 1,
              child: _buildResultsPanel(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePanel() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.image, color: Colors.cyan, size: 20),
              const SizedBox(width: 8),
              const Text('Input Image',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
              const Spacer(),
              if (_selectedImagePath != null)
                Text(
                  _selectedImagePath!.split('/').last,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
            ],
          ),
          const Divider(color: Colors.white10, height: 24),

          // Image Preview
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white10),
              ),
              child: _selectedImageBytes != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _selectedImageBytes!,
                        fit: BoxFit.contain,
                      ),
                    )
                  : const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate,
                              size: 48, color: Colors.white24),
                          SizedBox(height: 12),
                          Text('No image selected',
                              style: TextStyle(color: Colors.white38)),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),

          // Action Buttons - Compact Row
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.folder_open, size: 16),
                  label: const Text('Select', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyan.withOpacity(0.2),
                    foregroundColor: Colors.cyan,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _selectedImageBytes != null &&
                          !_isProcessing &&
                          _isInitialized
                      ? _runDiagnosis
                      : null,
                  icon: _isProcessing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.play_arrow, size: 16),
                  label: Text(_isProcessing ? 'Wait...' : 'Diagnose', style: const TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.withOpacity(0.2),
                    foregroundColor: Colors.green,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const SensorMonitorScreen(),
                      ),
                    );
                  },
                  icon: Icon(
                    _esp32Service.isConnected ? Icons.sensors : Icons.sensors_off,
                    size: 16,
                  ),
                  label: Text(
                    _esp32Service.isConnected ? 'Live' : 'Sensors',
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _esp32Service.isConnected 
                        ? Colors.green.withOpacity(0.2)
                        : Colors.orange.withOpacity(0.2),
                    foregroundColor: _esp32Service.isConnected 
                        ? Colors.green 
                        : Colors.orange,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // ═══════════════════════════════════════════════════════════════════
          // STRESS TEST PANEL - For testing extreme sensor values
          // ═══════════════════════════════════════════════════════════════════
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _stressTestMode 
                  ? Colors.red.withOpacity(0.1) 
                  : Colors.black26,
              borderRadius: BorderRadius.circular(8),
              border: _stressTestMode 
                  ? Border.all(color: Colors.red.withOpacity(0.5), width: 1)
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.science,
                      size: 16,
                      color: _stressTestMode ? Colors.red : Colors.white54,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '🧪 STRESS TEST MODE',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Switch(
                      value: _stressTestMode,
                      activeColor: Colors.red,
                      onChanged: (value) {
                        setState(() => _stressTestMode = value);
                      },
                    ),
                  ],
                ),
                if (_stressTestMode) ...[
                  const SizedBox(height: 12),
                  // Hemoglobin Slider
                  Row(
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(
                          'Hb: ${_simulatedHb.toStringAsFixed(1)} g/dL',
                          style: TextStyle(
                            color: _simulatedHb < 10 ? Colors.red : Colors.white70,
                            fontSize: 11,
                            fontWeight: _simulatedHb < 10 ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                          ),
                          child: Slider(
                            value: _simulatedHb,
                            min: 5.0,
                            max: 20.0,
                            divisions: 30,
                            activeColor: _simulatedHb < 10 ? Colors.red : Colors.cyan,
                            inactiveColor: Colors.white24,
                            onChanged: (value) {
                              setState(() => _simulatedHb = value);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Quick presets
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildPresetButton('Severe\nAnemia', 7.0, Colors.red),
                      _buildPresetButton('Mild\nAnemia', 10.5, Colors.orange),
                      _buildPresetButton('Normal', 14.0, Colors.green),
                      _buildPresetButton('High', 18.0, Colors.blue),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // SpO2 Slider
                  Row(
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(
                          'SpO2: ${_simulatedSpO2.toStringAsFixed(0)}%',
                          style: TextStyle(
                            color: _simulatedSpO2 < 90 ? Colors.red : Colors.white70,
                            fontSize: 11,
                            fontWeight: _simulatedSpO2 < 90 ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                          ),
                          child: Slider(
                            value: _simulatedSpO2,
                            min: 50.0,
                            max: 100.0,
                            divisions: 50,
                            activeColor: _simulatedSpO2 < 90 ? Colors.red : Colors.cyan,
                            inactiveColor: Colors.white24,
                            onChanged: (value) {
                              setState(() => _simulatedSpO2 = value);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Status Bar
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  _isProcessing
                      ? Icons.hourglass_top
                      : _diagnosisResult != null && _passedThreshold == true
                          ? Icons.check_circle
                          : _diagnosisResult != null
                              ? Icons.warning
                              : Icons.info_outline,
                  size: 16,
                  color: _isProcessing
                      ? Colors.cyan
                      : _diagnosisResult != null && _passedThreshold == true
                          ? Colors.green
                          : _diagnosisResult != null
                              ? Colors.orange
                              : Colors.white54,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _status,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsPanel() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          const Row(
            children: [
              Icon(Icons.analytics, color: Colors.cyan, size: 20),
              SizedBox(width: 8),
              Text('Pipeline Results',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
            ],
          ),
          const Divider(color: Colors.white10, height: 24),

          // Gatekeeper Result
          _buildResultCard(
            title: 'Step 1: YOLO Gatekeeper',
            subtitle: 'Eye detection (80% threshold)',
            result: _gatekeeperResult ?? 'Waiting...',
            passed: _passedGate,
            icon: Icons.visibility,
          ),
          const SizedBox(height: 12),

          // Diagnosis Result
          _buildResultCard(
            title: 'Step 2: ONNX Inference',
            subtitle: 'Vision-First Model (80MB)',
            result: _diagnosisResult ?? 'Waiting...',
            passed: _passedThreshold,
            icon: Icons.psychology,
          ),
          const SizedBox(height: 12),

          // Confidence Meter
          if (_confidence != null) ...[
            _buildConfidenceBar(),
            const SizedBox(height: 12),
          ],

          // Probability Distribution
          if (_probabilities != null) ...[
            _buildProbabilityBars(),
            const SizedBox(height: 12),
          ],

          // 4-Quadrant Explainability Grid (Real GradCAM from Python)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header with server status indicator
                Row(
                  children: [
                    const Icon(Icons.insights, color: Colors.orange, size: 16),
                    const SizedBox(width: 6),
                    const Text('AI Explainability',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _gradcamServerAvailable
                            ? Colors.green.withOpacity(0.2)
                            : Colors.orange.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _gradcamServerAvailable
                            ? 'Real GradCAM'
                            : 'Placeholder',
                        style: TextStyle(
                          color: _gradcamServerAvailable
                              ? Colors.green
                              : Colors.orange,
                          fontSize: 9,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_mostImportantFeature != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.cyan.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('Key: $_mostImportantFeature',
                            style: const TextStyle(
                                color: Colors.cyan, fontSize: 9)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // 4-Quadrant Grid (Large GradCAM + 3 smaller panels)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // LEFT: Large GradCAM (60%)
                      Expanded(
                        flex: 3,
                        child:
                            _buildImageCard('GradCAM Overlay', _gradcamOverlay),
                      ),
                      const SizedBox(width: 8),
                      // RIGHT: 3 smaller panels stacked (40%)
                      Expanded(
                        flex: 2,
                        child: Column(
                          children: [
                            // Attention Heatmap
                            Expanded(
                              child: _buildImageCard(
                                  'Attention', _attentionHeatmap),
                            ),
                            const SizedBox(height: 6),
                            // Saliency Map
                            Expanded(
                              child: _buildImageCard('Saliency', _saliencyMap),
                            ),
                            const SizedBox(height: 6),
                            // Modality Contributions
                            Expanded(
                              child: _buildModalityChart(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard({
    required String title,
    required String subtitle,
    required String result,
    bool? passed,
    required IconData icon,
  }) {
    final color = passed == null
        ? Colors.white38
        : passed
            ? Colors.green
            : Colors.red;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                Text(subtitle,
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 10)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              result,
              style: TextStyle(
                  color: color, fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfidenceBar() {
    final color = _passedThreshold == true ? Colors.green : Colors.orange;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Confidence',
                  style: TextStyle(color: Colors.white70, fontSize: 11)),
              Text(
                '${(_confidence! * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                    color: color, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Stack(
            children: [
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              FractionallySizedBox(
                widthFactor: _confidence!.clamp(0, 1),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              // Threshold marker at 85%
              Positioned(
                left: MediaQuery.of(context).size.width * 0.85 * 0.2,
                child: Container(
                  width: 2,
                  height: 8,
                  color: Colors.white54,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _passedThreshold == true
                ? '✓ Above 85% threshold'
                : '✗ Below 85% threshold',
            style: TextStyle(color: color, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildProbabilityBars() {
    final classes = ['Anemia', 'Jaundice', 'Conjunctivitis', 'Normal'];
    final colors = [Colors.red, Colors.amber, Colors.purple, Colors.green];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Probability Distribution',
              style: TextStyle(color: Colors.white70, fontSize: 11)),
          const SizedBox(height: 8),
          ...List.generate(
              4,
              (i) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 80,
                          child: Text(classes[i],
                              style: TextStyle(color: colors[i], fontSize: 10)),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              Container(
                                height: 6,
                                decoration: BoxDecoration(
                                  color: Colors.white10,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              FractionallySizedBox(
                                widthFactor: _probabilities![i].clamp(0, 1),
                                child: Container(
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: colors[i],
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '${(_probabilities![i] * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 10),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  )),
        ],
      ),
    );
  }

  Widget _buildImageCard(String label, Uint8List? imageBytes) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(6),
            child: Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ),
          Expanded(
            child: imageBytes != null
                ? ClipRRect(
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(8),
                      bottomRight: Radius.circular(8),
                    ),
                    child: Image.memory(imageBytes, fit: BoxFit.cover),
                  )
                : const Center(
                    child: Icon(Icons.image_not_supported,
                        color: Colors.white24, size: 32),
                  ),
          ),
        ],
      ),
    );
  }

  /// Build modality contribution chart (Vision/Sensor/Synergy)
  Widget _buildModalityChart() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.green.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.green.withOpacity(0.1),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: const Row(
              children: [
                Icon(Icons.bar_chart, color: Colors.green, size: 10),
                SizedBox(width: 4),
                Text('Modality',
                    style: TextStyle(color: Colors.green, fontSize: 9)),
              ],
            ),
          ),
          Expanded(
            child: _visionContribution != null
                ? Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildBarRow(
                            'Vision', _visionContribution!, Colors.blue),
                        _buildBarRow(
                            'Sensor', _sensorContribution ?? 0, Colors.orange),
                        _buildBarRow(
                            'Synergy', _synergyEffect ?? 0, Colors.green),
                      ],
                    ),
                  )
                : const Center(
                    child: Text('No data',
                        style: TextStyle(color: Colors.white24, fontSize: 8)),
                  ),
          ),
        ],
      ),
    );
  }

  /// Single bar row for modality chart
  Widget _buildBarRow(String label, double value, Color color) {
    return Row(
      children: [
        SizedBox(
          width: 38,
          child: Text(label, style: TextStyle(color: color, fontSize: 7)),
        ),
        Expanded(
          child: Stack(
            children: [
              Container(
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              FractionallySizedBox(
                widthFactor: value.clamp(0, 1),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 24,
          child: Text(
            '${(value * 100).toStringAsFixed(0)}%',
            style: const TextStyle(color: Colors.white54, fontSize: 7),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  /// Build preset button for stress test mode
  Widget _buildPresetButton(String label, double hbValue, Color color) {
    final isSelected = (_simulatedHb - hbValue).abs() < 0.1;
    return GestureDetector(
      onTap: () {
        setState(() => _simulatedHb = hbValue);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.3) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isSelected ? color : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: isSelected ? color : Colors.white54,
            fontSize: 9,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
