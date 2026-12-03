import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:typed_data';

/// ImageCaptureCard - بطاقة التقاط الصور بتصميم طبي فاخر
/// تدعم التبديل بين الكاميرات واختيار من المعرض مع واجهة عربية
class ImageCaptureCard extends StatefulWidget {
  final Function(Uint8List imageBytes, String source)? onImageCaptured;
  final bool enabled;
  
  const ImageCaptureCard({
    super.key,
    this.onImageCaptured,
    this.enabled = true,
  });

  @override
  State<ImageCaptureCard> createState() => _ImageCaptureCardState();
}

class _ImageCaptureCardState extends State<ImageCaptureCard> {
  CameraController? _cameraController;
  List<CameraDescription>? _cameras;
  int _currentCameraIndex = 0;
  bool _isInitializing = true;
  bool _isCaptureReady = false;
  bool _isCapturing = false;
  String? _errorMessage;
  Uint8List? _capturedImage;
  String? _imageSource;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras!.isEmpty) {
        if (mounted) {
          setState(() {
            _errorMessage = 'لا توجد كاميرا متاحة';
            _isInitializing = false;
          });
        }
        return;
      }
      
      // تفضيل الكاميرا الأمامية لفحص العين
      _currentCameraIndex = _cameras!.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front
      );
      if (_currentCameraIndex < 0) _currentCameraIndex = 0;
      
      await _setupCamera(_cameras![_currentCameraIndex]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'خطأ في الكاميرا: $e';
          _isInitializing = false;
        });
      }
    }
  }

  Future<void> _setupCamera(CameraDescription camera) async {
    if (!mounted) return;
    setState(() => _isInitializing = true);
    
    await _cameraController?.dispose();
    
    _cameraController = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    
    try {
      await _cameraController!.initialize();
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isCaptureReady = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'فشل تهيئة الكاميرا: $e';
          _isInitializing = false;
        });
      }
    }
  }

  void _switchCamera() async {
    if (_cameras == null || _cameras!.length < 2) return;
    
    _currentCameraIndex = (_currentCameraIndex + 1) % _cameras!.length;
    await _setupCamera(_cameras![_currentCameraIndex]);
  }

  Future<void> _captureImage() async {
    if (!_isCaptureReady || _isCapturing || _cameraController == null) return;
    
    setState(() => _isCapturing = true);
    
    try {
      final XFile file = await _cameraController!.takePicture();
      final bytes = await file.readAsBytes();
      
      if (mounted) {
        setState(() {
          _capturedImage = bytes;
          _imageSource = _cameras![_currentCameraIndex].lensDirection == 
              CameraLensDirection.front ? 'الكاميرا الأمامية' : 'الكاميرا الخلفية';
          _isCapturing = false;
        });
        
        widget.onImageCaptured?.call(bytes, _imageSource!);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'فشل الالتقاط: $e';
          _isCapturing = false;
        });
      }
    }
  }

  Future<void> _pickFromGallery() async {
    final ImagePicker picker = ImagePicker();
    final XFile? file = await picker.pickImage(source: ImageSource.gallery);
    
    if (file != null) {
      final bytes = await file.readAsBytes();
      
      if (mounted) {
        setState(() {
          _capturedImage = bytes;
          _imageSource = 'المعرض';
        });
        
        widget.onImageCaptured?.call(bytes, 'المعرض');
      }
    }
  }

  void _clearImage() {
    setState(() {
      _capturedImage = null;
      _imageSource = null;
    });
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00B4D8).withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.camera_alt, color: Color(0xFF00B4D8), size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'التقاط صورة للعين',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (_capturedImage != null)
                  TextButton.icon(
                    onPressed: _clearImage,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('إعادة'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.orange,
                    ),
                  ),
              ],
            ),
            
            const SizedBox(height: 20),
            
            // Camera preview area
            AspectRatio(
              aspectRatio: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _capturedImage != null 
                        ? const Color(0xFF00E676) 
                        : const Color(0xFF00B4D8).withOpacity(0.3),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.5),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. The Content (Camera or Image)
                      if (_capturedImage != null)
                        Image.memory(_capturedImage!, fit: BoxFit.cover)
                      else if (_isInitializing)
                        const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(color: Color(0xFF00B4D8)),
                              SizedBox(height: 16),
                              Text('جاري تشغيل الكاميرا...', 
                                  style: TextStyle(color: Colors.white54)),
                            ],
                          ),
                        )
                      else if (_errorMessage != null)
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline, color: Colors.red, size: 48),
                              const SizedBox(height: 16),
                              Text(_errorMessage!, 
                                  style: const TextStyle(color: Colors.red),
                                  textAlign: TextAlign.center),
                            ],
                          ),
                        )
                      else if (_cameraController != null && _cameraController!.value.isInitialized)
                        CameraPreview(_cameraController!),
                      
                      // 2. Medical Guide Overlay (Face/Eye Guide)
                      if (_capturedImage == null && _isCaptureReady)
                        IgnorePointer(
                          child: Stack(
                            children: [
                              // Darken outer area for focus
                              ColorFiltered(
                                colorFilter: ColorFilter.mode(
                                  Colors.black.withOpacity(0.5),
                                  BlendMode.srcOut,
                                ),
                                child: Stack(
                                  children: [
                                    Container(
                                      decoration: const BoxDecoration(
                                        color: Colors.black,
                                        backgroundBlendMode: BlendMode.dstOut,
                                      ),
                                    ),
                                    Center(
                                      child: Container(
                                        width: 200,
                                        height: 200,
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Glowing guide ring
                              Center(
                                child: Container(
                                  width: 200,
                                  height: 200,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFF00B4D8).withOpacity(0.5),
                                      width: 2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF00B4D8).withOpacity(0.2),
                                        blurRadius: 15,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                  child: const Center(
                                    child: Icon(Icons.remove_red_eye, 
                                      size: 40, 
                                      color: Colors.white24
                                    ),
                                  ),
                                ),
                              ),
                              // Instruction Text
                              const Positioned(
                                bottom: 20,
                                left: 0,
                                right: 0,
                                child: Text(
                                  'ضع العين داخل الدائرة',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      
                      // 3. Captured Indicator
                      if (_capturedImage != null)
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E676),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check, color: Colors.white, size: 14),
                                const SizedBox(width: 4),
                                Text(_imageSource ?? 'تم الالتقاط', 
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Controls
            if (_capturedImage == null)
              Row(
                children: [
                  // Switch Camera
                  _buildGlassIconButton(
                    icon: Icons.flip_camera_ios,
                    onPressed: (_cameras?.length ?? 0) > 1 ? _switchCamera : null,
                    tooltip: 'تبديل الكاميرا',
                  ),
                  
                  const SizedBox(width: 16),
                  
                  // Capture Button (Central)
                  Expanded(
                    child: _buildCaptureButton(),
                  ),
                  
                  const SizedBox(width: 16),
                  
                  // Gallery
                  _buildGlassIconButton(
                    icon: Icons.photo_library,
                    onPressed: widget.enabled ? _pickFromGallery : null,
                    tooltip: 'المعرض',
                    isAccent: true,
                  ),
                ],
              )
            else
              // Success Message
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF00E676).withOpacity(0.2),
                      const Color(0xFF00E676).withOpacity(0.05),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF00E676).withOpacity(0.3)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle, color: Color(0xFF00E676)),
                    SizedBox(width: 12),
                    Text(
                      'تم حفظ الصورة بنجاح',
                      style: TextStyle(
                        color: Color(0xFF00E676),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCaptureButton() {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: _isCaptureReady && !_isCapturing
            ? const LinearGradient(colors: [Color(0xFF00B4D8), Color(0xFF0077B6)])
            : LinearGradient(colors: [Colors.white.withOpacity(0.1), Colors.white.withOpacity(0.05)]),
        boxShadow: _isCaptureReady && !_isCapturing
            ? [BoxShadow(color: const Color(0xFF00B4D8).withOpacity(0.4), blurRadius: 10, offset: const Offset(0, 4))]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.enabled && _isCaptureReady && !_isCapturing ? _captureImage : null,
          borderRadius: BorderRadius.circular(16),
          child: Center(
            child: _isCapturing 
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.camera, color: Colors.white),
                      SizedBox(width: 8),
                      Text(
                        'التقاط',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildGlassIconButton({
    required IconData icon,
    required VoidCallback? onPressed,
    required String tooltip,
    bool isAccent = false,
  }) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Icon(
            icon,
            color: onPressed != null 
                ? (isAccent ? Colors.orange : Colors.white) 
                : Colors.white24,
          ),
        ),
      ),
    );
  }
}
