import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Remote FastAPI Inference Service - Uses server-hosted HybridMedicalTransformer (ONNX)
/// Server endpoints are injected at build time (never hard-coded):
///   flutter run --dart-define=AI_SERVER_URL=https://your-server/eye-api \
///               --dart-define=AI_SERVER_FALLBACK_URL=http://your-backup/eye-api
/// The URL can also be changed at runtime from the app settings.
class PytorchInferenceService {
  static final PytorchInferenceService _instance = PytorchInferenceService._internal();
  factory PytorchInferenceService() => _instance;
  PytorchInferenceService._internal();

  bool _isLoaded = false;
  bool _isRealModel = false;

  static const String defaultServerUrl = String.fromEnvironment(
    'AI_SERVER_URL',
    defaultValue: 'http://localhost:8000/eye-api',
  );
  static const String fallbackServerUrl = String.fromEnvironment(
    'AI_SERVER_FALLBACK_URL',
    defaultValue: '',
  );
  static const String _prefKeyServerUrl = 'ai_server_url';
  static const List<String> classNames = ['anemia', 'jaundice', 'conjunctivitis', 'normal'];

  String _activeServerUrl = defaultServerUrl;

  bool get isLoaded => _isLoaded;
  bool get isRealModel => _isRealModel;
  String get serverUrl => _activeServerUrl;

  Future<void> setServerUrl(String url) async {
    final cleaned = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return;
    _activeServerUrl = cleaned;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKeyServerUrl, cleaned);
  }

  Future<bool> loadModel() async {
    debugPrint('🧠 [AI] Connecting to Remote AI Server...');

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_prefKeyServerUrl);
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _activeServerUrl = savedUrl.trim();
      }
    } catch (_) {}

    final urlsToTry = <String>{
      _activeServerUrl,
      defaultServerUrl,
      fallbackServerUrl,
    }.where((u) => u.isNotEmpty).toList();

    for (final baseUrl in urlsToTry) {
      try {
        final response = await http
            .get(Uri.parse('$baseUrl/health'))
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final loaded = data['model_loaded'] == true;
          if (loaded) {
            _activeServerUrl = baseUrl;
            _isLoaded = true;
            _isRealModel = true;
            debugPrint('🧠 [AI] ✓ Connected to AI Server: $_activeServerUrl');
            return true;
          }
        }
      } catch (e) {
        debugPrint('🧠 [AI] Server check failed for $baseUrl: $e');
      }
    }

    // Even if initial health check times out (e.g. temporary offline), keep service ready to attempt prediction
    _isLoaded = true;
    _isRealModel = true;
    debugPrint('🧠 [AI] ⚠ Health check unreachable now; will retry on prediction via $_activeServerUrl');
    return true;
  }

  Future<InferenceResult> predict({
    required Uint8List imageBytes,
    required List<double> sensorData,
    required int imageWidth,
    required int imageHeight,
  }) async {
    final startTime = DateTime.now();
    return await _runRemoteInference(imageBytes, sensorData, startTime);
  }

  Future<InferenceResult> _runRemoteInference(
    Uint8List imageBytes,
    List<double> sensorData,
    DateTime startTime,
  ) async {
    final payload = jsonEncode({
      'image_base64': base64Encode(imageBytes),
      'sensor_data': sensorData,
    });

    final urlsToTry = <String>{
      _activeServerUrl,
      defaultServerUrl,
      fallbackServerUrl,
    }.where((u) => u.isNotEmpty).toList();

    String? lastError;

    for (final baseUrl in urlsToTry) {
      try {
        debugPrint('🧠 [AI] Sending inference request to $baseUrl/predict ...');
        final response = await http
            .post(
              Uri.parse('$baseUrl/predict'),
              headers: {'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          if (data['isSuccess'] == true) {
            _activeServerUrl = baseUrl;
            _isLoaded = true;
            _isRealModel = true;

            final probsRaw = (data['probabilities'] as List<dynamic>? ?? []);
            final probs = probsRaw.map((e) => (e as num).toDouble()).toList();
            final totalTime = DateTime.now().difference(startTime).inMilliseconds;

            return InferenceResult(
              isSuccess: true,
              prediction: (data['prediction'] as String?) ?? 'normal',
              predictionIndex: (data['predictionIndex'] as num?)?.toInt() ?? 3,
              confidence: (data['confidence'] as num?)?.toDouble() ?? 0.0,
              probabilities: probs,
              inferenceTimeMs: (data['inferenceTimeMs'] as num?)?.toInt() ?? totalTime,
              isRealModel: (data['isRealModel'] as bool?) ?? true,
              wasOverridden: (data['wasOverridden'] as bool?) ?? false,
              overrideReason: data['overrideReason'] as String?,
            );
          } else {
            lastError = (data['errorMessage'] as String?) ?? 'Server returned failure';
          }
        } else {
          lastError = 'HTTP ${response.statusCode}';
        }
      } catch (e) {
        lastError = e.toString();
        debugPrint('🧠 [AI] ✗ Error calling $baseUrl/predict: $e');
      }
    }

    return InferenceResult.error('فشل الاتصال بسيرفر الذكاء الاصطناعي: ${lastError ?? "Unknown error"}');
  }

  void dispose() {}
}

class InferenceResult {
  final bool isSuccess;
  final String? errorMessage;
  final String prediction;
  final int predictionIndex;
  final double confidence;
  final List<double> probabilities;
  final int inferenceTimeMs;
  final bool isRealModel;

  // Sensor override fields
  final bool wasOverridden;
  final String? overrideReason;

  const InferenceResult({
    required this.isSuccess,
    this.errorMessage,
    required this.prediction,
    required this.predictionIndex,
    required this.confidence,
    required this.probabilities,
    required this.inferenceTimeMs,
    required this.isRealModel,
    this.wasOverridden = false,
    this.overrideReason,
  });

  factory InferenceResult.error(String msg) => InferenceResult(
    isSuccess: false,
    errorMessage: msg,
    prediction: '',
    predictionIndex: -1,
    confidence: 0,
    probabilities: [],
    inferenceTimeMs: 0,
    isRealModel: false,
    wasOverridden: false,
  );
}
