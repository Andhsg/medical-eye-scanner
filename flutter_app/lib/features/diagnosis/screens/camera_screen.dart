import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:camera/camera.dart';

import '../../../shared/theme/app_theme.dart';
import '../bloc/diagnosis_bloc.dart';
import '../../../core/utils/medical_logger.dart';
import 'clinical_report_screen.dart';

/// High-Performance Medical Camera Screen
/// - 60 FPS UI with isolate-based processing
/// - Auto-capture after 2s alignment
/// - Clean non-overlapping layout
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription>? _cameras;
  int _cameraIndex = 0;
  
  bool _initialized = false;
  bool _capturing = false;
  bool _disposed = false;
  
  // Alignment tracking
  double _brightness = 0.5;
  double _alignScore = 0.0;
  bool _aligned = false;
  int _alignedFrames = 0;
  static const int _autoCaptureTrigger = 40; // ~2 seconds at 20fps analysis
  
  // Frame skip for performance
  int _frameCount = 0;
  static const int _skipFrames = 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_controller == null || _disposed) return;
    if (state == AppLifecycleState.inactive) _cleanup();
    else if (state == AppLifecycleState.resumed) _initCamera();
  }

  Future<void> _initCamera() async {
    if (_disposed) return;
    
    try {
      _cameras = await availableCameras();
      if (_cameras == null || _cameras!.isEmpty) return;

      _cameraIndex = _cameras!.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      if (_cameraIndex < 0) _cameraIndex = 0;

      await _setupCamera(_cameras![_cameraIndex]);
    } catch (e) {
      debugPrint('Camera init error');
    }
  }

  Future<void> _setupCamera(CameraDescription camera) async {
    if (_disposed) return;
    await _cleanup();
    
    _controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    try {
      await _controller!.initialize();
      if (!mounted || _disposed) return;
      
      setState(() => _initialized = true);
      
      await Future.delayed(const Duration(milliseconds: 200));
      if (mounted && !_disposed && _controller!.value.isInitialized) {
        _controller!.startImageStream(_onFrame);
      }
    } catch (e) {
      debugPrint('Camera setup error');
    }
  }

  /// Lightweight frame analysis - only brightness check
  void _onFrame(CameraImage image) {
    if (!mounted || _disposed || _capturing) return;
    
    _frameCount++;
    if (_frameCount % _skipFrames != 0) return;
    
    if (image.planes.isEmpty) return;
    final bytes = image.planes[0].bytes;
    
    // Quick center brightness check
    final w = image.width;
    final h = image.height;
    int sum = 0;
    int count = 0;
    
    final cx = w ~/ 2;
    final cy = h ~/ 2;
    final r = w ~/ 4;
    
    for (int dy = -r; dy < r; dy += 8) {
      for (int dx = -r; dx < r; dx += 8) {
        final idx = (cy + dy) * w + (cx + dx);
        if (idx >= 0 && idx < bytes.length) {
          sum += bytes[idx];
          count++;
        }
      }
    }
    
    if (count == 0) return;
    
    final brightness = sum / count / 255;
    final goodLight = brightness > 0.25 && brightness < 0.85;
    final hasContrast = (brightness - 0.5).abs() > 0.1;
    
    final score = goodLight ? (hasContrast ? 1.0 : 0.7) : 0.3;
    final aligned = score > 0.8;
    
    // Track alignment duration for auto-capture
    if (aligned) {
      _alignedFrames++;
    } else {
      _alignedFrames = 0;
    }
    
    if (!mounted) return;
    
    setState(() {
      _brightness = brightness;
      _alignScore = score;
      _aligned = aligned;
    });
    
    // Auto-capture after 2 seconds of good alignment
    if (_alignedFrames >= _autoCaptureTrigger && !_capturing) {
      _alignedFrames = 0;
      MedicalLogger.info('AUTO-CAPTURE triggered after 2s alignment');
      _capture(context);
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras == null || _cameras!.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras!.length;
    await _setupCamera(_cameras![_cameraIndex]);
  }

  Future<void> _cleanup() async {
    if (_controller == null) return;
    try {
      if (_controller!.value.isStreamingImages) await _controller!.stopImageStream();
      await _controller!.dispose();
    } catch (_) {}
    _controller = null;
    _initialized = false;
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    
    return BlocConsumer<DiagnosisBloc, DiagnosisState>(
      listener: (context, state) {
        if (state is DiagnosisComplete || state is DiagnosisInconclusive) {
          Navigator.pushReplacement(context, MaterialPageRoute(
            builder: (_) => BlocProvider.value(
              value: context.read<DiagnosisBloc>(),
              child: const ClinicalReportScreen(),
            ),
          ));
        } else if (state is DiagnosisError || state is WaitingForData) {
          _onError(state);
        }
      },
      builder: (context, state) {
        return Scaffold(
          backgroundColor: Colors.black,
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(
              children: [
                // Layer 1: Camera Preview
                Positioned.fill(child: _camera()),
                
                // Layer 2: Eye Guide Overlay
                Positioned.fill(child: _eyeGuide()),
                
                // Layer 3: Top Bar
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 100,
                  child: _topBar(),
                ),
                
                // Layer 4: Status Panel
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 160,
                  child: _statusPanel(),
                ),
                
                // Layer 5: Capture Button
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 150,
                  child: _captureArea(context, state),
                ),
                
                // Layer 6: Processing Overlay
                if (state is Processing) Positioned.fill(child: _processing(state.stage)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _onError(DiagnosisState state) {
    setState(() => _capturing = false);
    if (mounted && !_disposed && _controller != null && _controller!.value.isInitialized) {
      try { _controller!.startImageStream(_onFrame); } catch (_) {}
    }
    final msg = state is DiagnosisError ? state.message 
        : '${(state as WaitingForData).message}\n${state.suggestion ?? ""}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppTheme.error, duration: const Duration(seconds: 3)),
    );
  }

  Widget _camera() {
    if (!_initialized || _controller == null) {
      return Container(
        color: const Color(0xFF0A0A12),
        child: const Center(child: CircularProgressIndicator(color: AppTheme.primaryTeal, strokeWidth: 2)),
      );
    }
    return CameraPreview(_controller!);
  }

  Widget _eyeGuide() {
    final color = _aligned ? AppTheme.success : (_brightness > 0.25 ? AppTheme.primaryTeal : AppTheme.error);
    
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 200,
          height: 280,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: color, width: _aligned ? 4 : 2),
            boxShadow: _aligned ? [
              BoxShadow(color: color.withOpacity(0.3), blurRadius: 20, spreadRadius: 5),
            ] : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.visibility, color: color.withOpacity(0.5), size: 40),
              const SizedBox(height: 8),
              Text(
                _aligned ? 'HOLD STEADY' : 'ALIGN EYE',
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1),
              ),
              if (_alignedFrames > 10)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SizedBox(
                    width: 100,
                    child: LinearProgressIndicator(
                      value: _alignedFrames / _autoCaptureTrigger,
                      backgroundColor: Colors.white24,
                      color: AppTheme.success,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _iconBtn(Icons.arrow_back, () => Navigator.pop(context)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.primaryTeal.withOpacity(0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.visibility, color: AppTheme.primaryTeal, size: 14),
                  const SizedBox(width: 6),
                  const Text('SCAN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)),
                ],
              ),
            ),
            if (_cameras != null && _cameras!.length > 1)
              _iconBtn(Icons.flip_camera_ios, _switchCamera)
            else const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }

  Widget _statusPanel() {
    final lightOk = _brightness > 0.25 && _brightness < 0.85;
    
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _aligned ? AppTheme.success.withOpacity(0.5) : Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _statusIcon('Light', '${(_brightness * 100).toInt()}%', lightOk, Icons.wb_sunny_outlined),
              _statusIcon('Align', '${(_alignScore * 100).toInt()}%', _aligned, Icons.center_focus_strong),
              _statusIcon('ESP32', 'N/C', false, Icons.bluetooth_disabled),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.warning.withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text('PRELIMINARY • Camera Only', 
              style: TextStyle(color: AppTheme.warning, fontSize: 9, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  Widget _statusIcon(String label, String value, bool ok, IconData icon) {
    final color = ok ? AppTheme.success : Colors.white54;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
        Text(label, style: TextStyle(color: Colors.white38, fontSize: 9)),
      ],
    );
  }

  Widget _captureArea(BuildContext context, DiagnosisState state) {
    final canCapture = _initialized && !_capturing && _aligned;
    
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black, Colors.transparent],
        ),
      ),
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _aligned ? 'Auto-capture in ${((_autoCaptureTrigger - _alignedFrames) / 20).toStringAsFixed(1)}s...' : 'Position eye in guide',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: canCapture ? () => _capture(context) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: canCapture ? AppTheme.success : Colors.grey, width: 3),
                  boxShadow: canCapture ? [BoxShadow(color: AppTheme.success.withOpacity(0.4), blurRadius: 15)] : null,
                ),
                child: Container(
                  margin: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: canCapture ? AppTheme.success : Colors.grey.withOpacity(0.3),
                  ),
                  child: _capturing 
                    ? const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : Icon(Icons.camera_alt, color: canCapture ? Colors.white : Colors.grey, size: 24),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _processing(String stage) {
    return Container(
      color: Colors.black.withOpacity(0.9),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 50, height: 50,
              child: CircularProgressIndicator(color: AppTheme.primaryTeal, strokeWidth: 3),
            ),
            const SizedBox(height: 20),
            Text(stage, style: const TextStyle(color: Colors.white, fontSize: 14)),
            const SizedBox(height: 6),
            const Text('Processing in background...', style: TextStyle(color: Colors.white54, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Future<void> _capture(BuildContext context) async {
    if (!_initialized || _capturing || _disposed) return;

    setState(() {
      _capturing = true;
      _alignedFrames = 0;
    });

    try {
      if (_controller!.value.isStreamingImages) await _controller!.stopImageStream();
      
      MedicalLogger.info('CAPTURE - Score: ${(_alignScore * 100).toInt()}%');
      
      final image = await _controller!.takePicture();
      final bytes = await image.readAsBytes();
      
      MedicalLogger.info('Image: ${bytes.length} bytes');

      if (mounted && !_disposed) {
        context.read<DiagnosisBloc>().add(CaptureImage(imageBytes: bytes, width: 224, height: 224));
      }
    } catch (e) {
      MedicalLogger.error('Capture failed');
      setState(() => _capturing = false);
      if (_controller != null && _controller!.value.isInitialized) {
        try { _controller!.startImageStream(_onFrame); } catch (_) {}
      }
    }
  }
}
