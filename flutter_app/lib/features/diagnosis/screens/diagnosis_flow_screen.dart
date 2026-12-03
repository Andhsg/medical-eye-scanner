import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/services/esp32_sensor_service.dart';
import '../../../core/services/pytorch_inference_service.dart';
import '../../../core/services/sclera_extraction_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/models/patient.dart';
import '../../../core/models/diagnosis.dart' as db;
import '../../../core/repositories/diagnosis_repository.dart';
import '../widgets/sensor_connection_card.dart';
import '../widgets/image_capture_card.dart';
import '../widgets/analysis_card.dart';
import '../widgets/results_card.dart';
import '../../patients/screens/patient_list_screen.dart';
import '../../patients/screens/patient_form_screen.dart';
import '../../../core/services/app_config_service.dart'; // Added for AppMode

/// DiagnosisFlowScreen - Premium Medical Eye Scanner
/// Modern glassmorphism design with 4-step stepper
class DiagnosisFlowScreen extends StatefulWidget {
  /// Optional patient - if provided, diagnosis will be saved to database
  final Patient? patient;
  
  /// Skip sensor step (for Personal Mode)
  /// تخطي مرحلة المستشعرات (للوضع الشخصي)
  final bool skipSensorStep;
  
  const DiagnosisFlowScreen({
    super.key, 
    this.patient,
    this.skipSensorStep = false,
  });

  @override
  State<DiagnosisFlowScreen> createState() => _DiagnosisFlowScreenState();
}

class _DiagnosisFlowScreenState extends State<DiagnosisFlowScreen> {
  // Services
  final ESP32SensorService _sensorService = ESP32SensorService();
  final PytorchInferenceService _inferenceService = PytorchInferenceService();
  final DiagnosisRepository _diagnosisRepository = DiagnosisRepository();
  final AuthService _authService = AuthService();
  
  // Stream subscription - MUST be cancelled on dispose
  StreamSubscription<ESP32Status>? _statusSubscription;
  
  // Flow state
  int _currentStep = 0;
  bool _isModelLoaded = false;
  bool _sensorConnected = false;
  
  // Image state
  Uint8List? _capturedImage;
  
  // Analysis state
  bool _isAnalyzing = false;
  double _analyzeProgress = 0.0;
  String _analyzeStep = '';
  bool? _gatekeeperPassed;
  double? _gatekeeperConfidence;
  String? _analysisError;
  
  // User input state (initialized from patient if available)
  late int _userAge;
  late int _userSkinTone;
  
  // Personal Mode user info
  String _personalName = '';
  String _personalGender = 'male';
  
  // Doctor Mode selected patient (separate from widget.patient)
  Patient? _selectedPatient;
  
  // Results state
  String? _prediction;
  double _confidence = 0.0;
  List<double>? _probabilities;
  bool _wasOverridden = false;
  String? _overrideReason;
  List<double>? _usedSensorVector; // 7-element vector used for diagnosis
  Uint8List? _gradcamImage; // Placeholder GradCAM overlay

  /// Get patient for report generation - uses widget.patient, _selectedPatient, or creates default
  Patient _getEffectivePatient() {
    // Priority: widget.patient > _selectedPatient > default personal
    if (widget.patient != null) {
      return widget.patient!;
    }
    if (_selectedPatient != null) {
      return _selectedPatient!;
    }
    
    // For Personal Mode, use the current User ID as the Patient ID
    // This allows linking "Personal" diagnoses to a single persistent "profile"
    final currentUserId = AuthService().currentUserId;
    final isPersonal = AppConfigService.instance.isPersonalMode;
    
    return Patient(
      id: isPersonal ? currentUserId : null, // USE USER ID AS PATIENT ID IN PERSONAL MODE
      userId: currentUserId ?? 'personal_user',
      name: _personalName.isEmpty ? 'الملف الشخصي' : _personalName,
      age: _userAge,
      gender: _personalGender,
      skinTone: _userSkinTone,
    );
  }

  @override
  void initState() {
    super.initState();
    // Initialize from patient if available, otherwise use defaults
    _userAge = widget.patient?.age ?? 30;
    _userSkinTone = widget.patient?.skinTone ?? 3;
    
    // Skip sensor step in Personal Mode
    if (widget.skipSensorStep) {
      _currentStep = 1; // Start at image capture
    }
    
    // Keep screen on to prevent disconnection during diagnosis
    WakelockPlus.enable();
    _initializeServices();
  }

  @override
  void dispose() {
    // allow screen to turn off when leaving diagnosis
    WakelockPlus.disable();
    _statusSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initializeServices() async {
    await _sensorService.initialize();
    final modelLoaded = await _inferenceService.loadModel();
    
    if (mounted) {
      setState(() {
        _isModelLoaded = modelLoaded;
        _sensorConnected = _sensorService.isConnected;
      });
    }
    
    // Listen for sensor connection changes - SAVE subscription for disposal
    _statusSubscription = _sensorService.statusStream.listen((status) {
      if (mounted) {
        setState(() => _sensorConnected = status.isConnected);
      }
    });
    
    // AUTO-CONNECT: Trigger scan immediately for better UX
    print('🔄 [AUTO-CONNECT] Starting automatic sensor scan...');
    _sensorService.scanAndConnect();
    
    // PERIODIC HEARTBEAT: Print status every 2 seconds for debugging
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return false;
      
      print('💓 [HEARTBEAT] Connected=${_sensorService.isConnected} | '
            'Scanning=${_sensorService.isScanning} | '
            'Hb=${_sensorService.hemoglobin.toStringAsFixed(1)} | '
            'SpO2=${_sensorService.spo2.toStringAsFixed(0)}%');
      return true; // Continue loop
    });
  }

  void _onSensorConnect() async {
    _sensorService.resetReconnectState();
    await _sensorService.scanAndConnect();
  }

  void _onSensorDisconnect() async {
    await _sensorService.disconnect();
  }

  void _onImageCaptured(Uint8List bytes, String source) {
    setState(() {
      _capturedImage = bytes;
      // Reset all analysis state for new image
      _isAnalyzing = false;
      _analyzeProgress = 0.0;
      _analyzeStep = '';
      _gatekeeperPassed = null;
      _gatekeeperConfidence = null;
      _analysisError = null;
      _prediction = null;
      _probabilities = null;
      _wasOverridden = false;
      _overrideReason = null;
      _usedSensorVector = null;
      _gradcamImage = null;
    });
  }

  Future<void> _runAnalysis() async {
    if (_capturedImage == null) return;
    
    setState(() {
      _isAnalyzing = true;
      _analyzeProgress = 0.0;
      _analyzeStep = 'جاري التهيئة...';
      _gatekeeperPassed = null;
      _gatekeeperConfidence = null;
      _analysisError = null;
      _prediction = null;
      _currentStep = 2;
    });
    
    try {
      // Step 1: Eye Detection
      setState(() {
        _analyzeStep = 'جاري التحقق من العين...';
        _analyzeProgress = 0.2;
      });
      
      final scleraService = ScleraExtractionService();
      final scleraResult = await scleraService.extractFromImage(
        imageBytes: _capturedImage!,
        width: 224,
        height: 224,
      );
      
      if (!mounted) return;
      
      setState(() {
        _gatekeeperPassed = scleraResult.isValid;
        _gatekeeperConfidence = scleraResult.confidence;
        _analyzeProgress = 0.4;
      });
      
      if (!scleraResult.isValid) {
        setState(() {
          _isAnalyzing = false;
          _analysisError = scleraResult.errorMessage ?? 'لم يتم اكتشاف العين. يرجى التقاط صورة واضحة للعين.';
        });
        return;
      }
      
      // Step 2: Build sensor vector
      setState(() {
        _analyzeStep = 'جاري قراءة بيانات المستشعر...';
        _analyzeProgress = 0.5;
      });
      
      final sensorVector = _sensorService.getSensorVector(
        skinTone: _userSkinTone,
        age: _userAge,
      );
      
      // Step 3: Model inference
      setState(() {
        _analyzeStep = 'جاري تحليل الذكاء الاصطناعي...';
        _analyzeProgress = 0.7;
      });
      
      final result = await _inferenceService.predict(
        imageBytes: _capturedImage!,
        sensorData: sensorVector,
        imageWidth: 224,
        imageHeight: 224,
      );
      
      if (!mounted) return;
      
      if (!result.isSuccess) {
        setState(() {
          _isAnalyzing = false;
          _analysisError = result.errorMessage ?? 'فشل التحليل';
        });
        return;
      }
      
      setState(() {
        _analyzeProgress = 1.0;
        _analyzeStep = 'اكتمل!';
        _prediction = result.prediction;
        _confidence = result.confidence;
        _probabilities = result.probabilities;
        _wasOverridden = result.wasOverridden;
        _overrideReason = result.overrideReason;
        _usedSensorVector = sensorVector; // Store sensor vector for display
        _isAnalyzing = false;
        _currentStep = 3;
      });
      
      // Fetch real GradCAM overlay from server (or fallback to placeholder)
      await _fetchServerGradCAM(sensorVector);
      
    } catch (e) {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _analysisError = 'خطأ: $e';
        });
      }
    }
  }

  /// Fetch real GradCAM from remote AI server, fallback to local placeholder
  Future<void> _fetchServerGradCAM(List<double> sensorVector) async {
    if (_capturedImage == null) return;
    try {
      final response = await http
          .post(
            Uri.parse('${_inferenceService.serverUrl}/explain'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'image_base64': base64Encode(_capturedImage!),
              'sensor_data': sensorVector,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['success'] == true && data['gradcam_overlay_base64'] != null) {
          final overlayBytes = base64Decode(data['gradcam_overlay_base64'] as String);
          if (mounted) {
            setState(() {
              _gradcamImage = overlayBytes;
            });
          }
          debugPrint('[GRADCAM] ✓ Loaded real GradCAM overlay from AI server');
          return;
        }
      }
    } catch (e) {
      debugPrint('[GRADCAM] Server GradCAM fallback: $e');
    }
    _generatePlaceholderGradCAM();
  }

  /// Generate a placeholder GradCAM overlay with red center highlight
  void _generatePlaceholderGradCAM() {
    if (_capturedImage == null) return;
    
    try {
      final original = img.decodeImage(_capturedImage!);
      if (original == null) return;

      final resized = img.copyResize(original, width: 224, height: 224);

      // Create a red-tinted overlay in the center (simulating attention)
      for (int y = 50; y < 174; y++) {
        for (int x = 50; x < 174; x++) {
          final pixel = resized.getPixel(x, y);
          final distance = ((x - 112) * (x - 112) + (y - 112) * (y - 112)).toDouble();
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
        _gradcamImage = Uint8List.fromList(encoded);
      });
      debugPrint('[GRADCAM] Generated placeholder attention overlay');
    } catch (e) {
      debugPrint('[GRADCAM] Error generating placeholder: $e');
      setState(() {
        _gradcamImage = _capturedImage; // Fallback to original
      });
    }
  }

  /// Save diagnosis to database (only if patient is linked)
  /// In Personal Mode, shows export/share options instead
  Future<void> _saveDiagnosis() async {
    // Check for prediction
    if (_prediction == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('❌ لا يمكن الحفظ: لم تتم عملية التشخيص'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }
    
    // Use _getEffectivePatient() for BOTH modes
    // In Personal Mode: creates a personal profile patient
    // In Doctor Mode: uses widget.patient or _selectedPatient
    final effectivePatient = _getEffectivePatient();
    
    debugPrint('🔍 [SAVE] effectivePatient: ${effectivePatient.name} (id: ${effectivePatient.id})');
    debugPrint('🔍 [SAVE] isPersonalMode: ${AppConfigService.instance.isPersonalMode}');
    debugPrint('🔍 [SAVE] skipSensorStep: ${widget.skipSensorStep}');

    final isPersonal = AppConfigService.instance.isPersonalMode;
    // In Doctor Mode, require a logged-in user; in Personal Mode, fallback to 'personal_user'
    final userId = _authService.currentUserId ?? (isPersonal ? 'personal_user' : null);
    if (userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('❌ يجب تسجيل الدخول لحفظ التشخيص'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }

    try {
      final appMode = isPersonal ? 'personal' : 'doctor';
      
      // DEBUG: Log mode detection
      debugPrint('🔍 [SAVE DEBUG] ========================');
      debugPrint('🔍 [SAVE DEBUG] isPersonal: $isPersonal');
      debugPrint('🔍 [SAVE DEBUG] appMode: $appMode');
      debugPrint('🔍 [SAVE DEBUG] currentMode: ${AppConfigService.instance.currentMode}');
      debugPrint('🔍 [SAVE DEBUG] userId: $userId');
      
      // If personal mode, force patientID to be userId
      final effectiveId = isPersonal ? userId : effectivePatient.id;
      debugPrint('🔍 [SAVE DEBUG] effectivePatientId: $effectiveId');

      final diagnosis = db.Diagnosis(
        patientId: effectiveId,
        userId: userId,
        prediction: _prediction!,
        confidence: _confidence,
        probabilities: _probabilities,
        hemoglobin: _sensorService.hemoglobin,
        spo2: _sensorService.spo2,
        heartRate: _sensorService.heartRate,
        sensorVector: _usedSensorVector,
        wasOverridden: _wasOverridden,
        overrideReason: _overrideReason,
        appMode: appMode,
      );
      
      debugPrint('🔍 [SAVE DEBUG] diagnosis.appMode: ${diagnosis.appMode}');

      await _diagnosisRepository.createDiagnosis(
        diagnosis,
        imageData: _capturedImage,
        gradcamData: _gradcamImage,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 8),
                Text('✓ تم حفظ التشخيص لـ ${effectivePatient.name}'),
              ],
            ),
            backgroundColor: const Color(0xFF00E676),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ خطأ في الحفظ: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }

  void _startNewScan() {
    setState(() {
      _currentStep = 0;
      _capturedImage = null;
      // Reset analysis state
      _isAnalyzing = false;
      _analyzeProgress = 0.0;
      _analyzeStep = '';
      _gatekeeperPassed = null;
      _gatekeeperConfidence = null;
      _analysisError = null;
      // Reset results state
      _prediction = null;
      _confidence = 0.0;
      _probabilities = null;
      _wasOverridden = false;
      _overrideReason = null;
      _usedSensorVector = null;
      _gradcamImage = null;
    });
  }

  /// Export diagnosis as PDF (preview/print)
  Future<void> _exportPdf() async {
    if (_prediction == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('❌ لا توجد نتيجة لتصديرها'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }

    try {
      final patient = _getEffectivePatient();
      final diagnosis = db.Diagnosis(
        patientId: patient.id,
        userId: _authService.currentUserId ?? 'personal_user',
        prediction: _prediction!,
        confidence: _confidence,
        probabilities: _probabilities,
        hemoglobin: _sensorService.hemoglobin,
        spo2: _sensorService.spo2,
        heartRate: _sensorService.heartRate,
        sensorVector: _usedSensorVector,
        wasOverridden: _wasOverridden,
        overrideReason: _overrideReason,
      );

      await PdfService().previewReport(
        diagnosis: diagnosis,
        patient: patient,
        doctorName: widget.skipSensorStep ? null : _authService.currentUser?.name,
        eyeImage: _capturedImage,
        gradcamImage: _gradcamImage,
        isPersonalMode: widget.skipSensorStep,  // Hide sensors in Personal Mode
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ خطأ في تصدير PDF: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }

  /// Share PDF report via system share
  Future<void> _shareReport() async {
    if (_prediction == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('❌ لا توجد نتيجة لمشاركتها'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }

    try {
      final patient = _getEffectivePatient();
      final diagnosis = db.Diagnosis(
        patientId: patient.id,
        userId: _authService.currentUserId ?? 'personal_user',
        prediction: _prediction!,
        confidence: _confidence,
        probabilities: _probabilities,
        hemoglobin: _sensorService.hemoglobin,
        spo2: _sensorService.spo2,
        heartRate: _sensorService.heartRate,
        sensorVector: _usedSensorVector,
        wasOverridden: _wasOverridden,
        overrideReason: _overrideReason,
      );

      await PdfService().shareReport(
        diagnosis: diagnosis,
        patient: patient,
        doctorName: widget.skipSensorStep ? null : _authService.currentUser?.name,
        eyeImage: _capturedImage,
        gradcamImage: _gradcamImage,
        isPersonalMode: widget.skipSensorStep,  // Hide sensors in Personal Mode
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ خطأ في المشاركة: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }
  void _goToStep(int step) {
    if (step <= _currentStep) {
      setState(() => _currentStep = step);
    }
  }
  
  /// Show patient list for Doctor Mode selection
  void _showPatientListDialog() async {
    final result = await Navigator.of(context).push<Patient>(
      MaterialPageRoute(
        builder: (_) => const PatientListScreen(selectionMode: true),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _selectedPatient = result;
        _userAge = result.age;
        _userSkinTone = result.skinTone;
      });
    }
  }
  
  /// Show add patient dialog for Doctor Mode
  void _showAddPatientDialog() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const PatientFormScreen(),
      ),
    );
    // PatientFormScreen returns true on success, then user can select the new patient
    if (result == true && mounted) {
      // Show patient list to select the newly added patient
      _showPatientListDialog();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117), // Force dark background for scan screen
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D1117),
        elevation: 0,
        toolbarHeight: 70,
        leading: IconButton(
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withOpacity(0.2)),
            ),
            child: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 18),
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'فحص العين الطبي',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Colors.white,
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _isModelLoaded ? const Color(0xFF39D353) : Colors.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _isModelLoaded ? 'AI جاهز' : 'جاري التحميل...',
                      style: TextStyle(
                        fontSize: 11,
                        color: _isModelLoaded ? const Color(0xFF39D353) : Colors.orange,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        centerTitle: false,
        actions: [
          // Sensor connection indicator
          if (_sensorConnected)
            Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF39D353).withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF39D353).withOpacity(0.3)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sensors, color: Color(0xFF39D353), size: 14),
                  SizedBox(width: 4),
                  Text(
                    'متصل',
                    style: TextStyle(
                      color: Color(0xFF39D353),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0A0E21),
              Color(0xFF1A1F36),
              Color(0xFF0D1B2A),
            ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
            child: Column(
              children: [
                // Premium Step Indicator
                _buildPremiumStepper(),
                
                const SizedBox(height: 16),
                
                // Main Content Card with glassmorphism
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.05, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: _buildCurrentStepContent(),
                ),
                
                const SizedBox(height: 24),
                
                // Navigation buttons
                if (_currentStep < 3) _buildNavigationButtons(),
              ],
            ),
          ),
        ),
      ),
    );
  }



  Widget _buildPremiumStepper() {
    // In Personal Mode, skip sensor step (show only 3 steps)
    final steps = widget.skipSensorStep 
        ? ['الالتقاط', 'التحليل', 'النتائج']
        : ['المستشعر', 'الالتقاط', 'التحليل', 'النتائج'];
    
    // Adjust current step index for display in Personal Mode
    final displayStep = widget.skipSensorStep ? _currentStep - 1 : _currentStep;
    
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30363D)),
      ),
      child: Row(
        children: List.generate(steps.length * 2 - 1, (i) {
          // Odd indices are connectors
          if (i.isOdd) {
            final stepIndex = i ~/ 2;
            final isCompleted = stepIndex < _currentStep;
            return Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: isCompleted ? const Color(0xFF39D353) : const Color(0xFF30363D),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            );
          }
          
          // Even indices are step circles
          final stepIndex = i ~/ 2;
          final isActive = stepIndex == displayStep;
          final isCompleted = stepIndex < displayStep;
          
          // Map display step back to actual step for navigation
          final actualStep = widget.skipSensorStep ? stepIndex + 1 : stepIndex;
          
          return GestureDetector(
            onTap: () => _goToStep(actualStep),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: isActive ? 36 : 30,
                  height: isActive ? 36 : 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isCompleted 
                        ? const Color(0xFF39D353)
                        : isActive 
                            ? const Color(0xFF58A6FF)
                            : const Color(0xFF21262D),
                    border: Border.all(
                      color: isActive 
                          ? const Color(0xFF58A6FF)
                          : isCompleted 
                              ? const Color(0xFF39D353)
                              : const Color(0xFF30363D),
                      width: 2,
                    ),
                    boxShadow: isActive ? [
                      BoxShadow(
                        color: const Color(0xFF58A6FF).withOpacity(0.4),
                        blurRadius: 8,
                      ),
                    ] : null,
                  ),
                  child: Center(
                    child: isCompleted
                        ? const Icon(Icons.check, color: Colors.white, size: 16)
                        : Text(
                            '${stepIndex + 1}',
                            style: TextStyle(
                              color: isActive ? Colors.white : Colors.grey,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  steps[stepIndex],
                  style: TextStyle(
                    color: isActive 
                        ? const Color(0xFF58A6FF) 
                        : isCompleted 
                            ? const Color(0xFF39D353)
                            : Colors.grey,
                    fontSize: 10,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCurrentStepContent() {
    switch (_currentStep) {
      case 0:
        return SensorConnectionCard(
          key: const ValueKey('sensor'),
          onConnectPressed: _onSensorConnect,
          onDisconnectPressed: _onSensorDisconnect,
          initialAge: _userAge,
          initialSkinTone: _userSkinTone,
          onAgeChanged: (age) => setState(() => _userAge = age),
          onSkinToneChanged: (tone) => setState(() => _userSkinTone = tone),
          // Doctor Mode patient selection (show selector when NOT personal mode)
          showPatientSelector: !widget.skipSensorStep,
          selectedPatient: _selectedPatient,
          onSelectPatient: _showPatientListDialog,
          onAddPatient: _showAddPatientDialog,
        );
      case 1:
        return ImageCaptureCard(
          key: const ValueKey('capture'),
          enabled: _isModelLoaded,
          onImageCaptured: _onImageCaptured,
        );
      case 2:
        return AnalysisCard(
          key: const ValueKey('analysis'),
          isProcessing: _isAnalyzing,
          currentStep: _analyzeStep,
          progress: _analyzeProgress,
          gatekeeperPassed: _gatekeeperPassed,
          gatekeeperConfidence: _gatekeeperConfidence,
          errorMessage: _analysisError,
          capturedImage: _capturedImage, // Show the captured image
          onRetry: () {
            // Go back to capture step for new image
            setState(() {
              _currentStep = 1;
              _capturedImage = null;
              _isAnalyzing = false;
              _analyzeProgress = 0.0;
              _analyzeStep = '';
              _gatekeeperPassed = null;
              _gatekeeperConfidence = null;
              _analysisError = null;
            });
          },
        );
      case 3:
        return ResultsCard(
          key: const ValueKey('results'),
          prediction: _prediction ?? 'غير معروف',
          confidence: _confidence,
          probabilities: _probabilities,
          wasOverridden: _wasOverridden,
          overrideReason: _overrideReason,
          originalImage: _capturedImage,
          gradcamImage: _gradcamImage,
          sensorVector: _usedSensorVector,
          onNewScan: _startNewScan,
          onSaveReport: _saveDiagnosis,
          onPdfExport: _exportPdf,
          onShare: _shareReport,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildNavigationButtons() {
    return Row(
      children: [
        if (_currentStep > 0)
          Expanded(
            child: _buildGlassButton(
              onPressed: () => setState(() => _currentStep--),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.arrow_back_ios, size: 16),
                  SizedBox(width: 8),
                  Text('رجوع'),
                ],
              ),
              isPrimary: false,
            ),
          ),
        
        if (_currentStep > 0) const SizedBox(width: 16),
        
        Expanded(
          flex: 2,
          child: _buildGlassButton(
            onPressed: _getNextButtonAction(),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(_getNextButtonLabel()),
                const SizedBox(width: 8),
                Icon(_getNextButtonIcon(), size: 18),
              ],
            ),
            isPrimary: true,
          ),
        ),
      ],
    );
  }

  Widget _buildGlassButton({
    required VoidCallback? onPressed,
    required Widget child,
    required bool isPrimary,
  }) {
    final isEnabled = onPressed != null;
    
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: isPrimary && isEnabled
            ? const LinearGradient(
                colors: [Color(0xFF00B4D8), Color(0xFF0077B6)],
              )
            : null,
        color: isPrimary ? null : Colors.white.withOpacity(0.05),
        border: Border.all(
          color: isPrimary 
              ? Colors.transparent 
              : Colors.white.withOpacity(0.1),
        ),
        boxShadow: isPrimary && isEnabled
            ? [
                BoxShadow(
                  color: const Color(0xFF00B4D8).withOpacity(0.3),
                  blurRadius: 15,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: DefaultTextStyle(
              style: TextStyle(
                color: isEnabled ? Colors.white : Colors.white38,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
              child: IconTheme(
                data: IconThemeData(
                  color: isEnabled ? Colors.white : Colors.white38,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  VoidCallback? _getNextButtonAction() {
    switch (_currentStep) {
      case 0:
        return () => setState(() => _currentStep = 1);
      case 1:
        return _capturedImage != null && _isModelLoaded 
            ? () => setState(() => _currentStep = 2)
            : null;
      case 2:
        // If there's an error, go back to capture step
        if (_analysisError != null || _gatekeeperPassed == false) {
          return () {
            setState(() {
              _currentStep = 1;
              _capturedImage = null;
              _isAnalyzing = false;
              _analyzeProgress = 0.0;
              _analyzeStep = '';
              _gatekeeperPassed = null;
              _gatekeeperConfidence = null;
              _analysisError = null;
            });
          };
        }
        return !_isAnalyzing && _capturedImage != null 
            ? _runAnalysis 
            : null;
      default:
        return null;
    }
  }

  IconData _getNextButtonIcon() {
    switch (_currentStep) {
      case 0: return Icons.arrow_forward_ios;
      case 1: return Icons.arrow_forward_ios;
      case 2: 
        // Show camera icon if error, otherwise play icon
        if (_analysisError != null || _gatekeeperPassed == false) {
          return Icons.camera_alt;
        }
        return Icons.play_arrow;
      default: return Icons.arrow_forward_ios;
    }
  }

  String _getNextButtonLabel() {
    switch (_currentStep) {
      case 0: 
        return _sensorConnected ? 'التالي: الالتقاط' : 'تخطي إلى الالتقاط';
      case 1: 
        return _capturedImage != null ? 'التالي: التحليل' : 'التقط صورة أولاً';
      case 2: 
        // Show retake option if error
        if (_analysisError != null || _gatekeeperPassed == false) {
          return 'إعادة التقاط صورة';
        }
        return _isAnalyzing ? 'جاري التحليل...' : 'بدء التحليل';
      default: 
        return 'التالي';
    }
  }
}
