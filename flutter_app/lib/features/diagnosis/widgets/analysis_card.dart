import 'dart:typed_data';
import 'package:flutter/material.dart';

/// AnalysisCard - Desktop-style processing display with detailed rejection feedback
/// Shows why analysis failed or what went wrong with clear explanations
class AnalysisCard extends StatefulWidget {
  final bool isProcessing;
  final String currentStep;
  final double progress; // 0.0 to 1.0
  final bool? gatekeeperPassed;
  final double? gatekeeperConfidence;
  final String? errorMessage;
  final String? rejectionReason; // Detailed reason for rejection
  final Uint8List? capturedImage; // Image being analyzed
  final VoidCallback? onRetry; // Callback when retry button is pressed
  
  const AnalysisCard({
    super.key,
    this.isProcessing = false,
    this.currentStep = 'في الانتظار...',
    this.progress = 0.0,
    this.gatekeeperPassed,
    this.gatekeeperConfidence,
    this.errorMessage,
    this.rejectionReason,
    this.capturedImage,
    this.onRetry,
  });

  @override
  State<AnalysisCard> createState() => _AnalysisCardState();
}

class _AnalysisCardState extends State<AnalysisCard> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasError = widget.errorMessage != null || widget.gatekeeperPassed == false;
    
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasError 
              ? Colors.red.withOpacity(0.5)
              : widget.isProcessing 
                  ? const Color(0xFF58A6FF).withOpacity(0.5)
                  : Colors.grey.shade800,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          _buildHeader(hasError),
          
          const Divider(color: Color(0xFF21262D), height: 1),
          
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                // Show captured image preview if available
                if (widget.capturedImage != null)
                  _buildImagePreview(),
                
                if (widget.capturedImage != null)
                  const SizedBox(height: 16),
                
                // Main content
                if (hasError) 
                  _buildErrorDetail()
                else if (widget.isProcessing || widget.progress > 0) 
                  _buildProcessingSteps()
                else if (widget.capturedImage == null)
                  _buildWaitingState()
                else
                  _buildReadyToAnalyze(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePreview() {
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF58A6FF).withOpacity(0.3)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(
              widget.capturedImage!,
              fit: BoxFit.cover,
            ),
            // Processing overlay
            if (widget.isProcessing)
              Container(
                color: Colors.black.withOpacity(0.5),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 40,
                        height: 40,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Color(0xFF58A6FF),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.currentStep,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadyToAnalyze() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF238636).withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF238636).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Color(0xFF39D353), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'الصورة جاهزة للتحليل',
                  style: TextStyle(
                    color: Color(0xFF39D353),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                Text(
                  'اضغط "تحليل" للبدء',
                  style: TextStyle(
                    color: Colors.grey.shade400,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(bool hasError) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: hasError 
                      ? Colors.red.withOpacity(0.2)
                      : widget.isProcessing 
                          ? Color.lerp(
                              const Color(0xFF58A6FF).withOpacity(0.2),
                              const Color(0xFF58A6FF).withOpacity(0.4),
                              _pulseController.value,
                            )
                          : Colors.grey.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  hasError ? Icons.error_outline 
                      : widget.isProcessing ? Icons.psychology 
                      : Icons.analytics_outlined,
                  color: hasError ? Colors.red 
                      : widget.isProcessing ? const Color(0xFF58A6FF) 
                      : Colors.grey,
                  size: 22,
                ),
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasError ? 'ANALYSIS FAILED' 
                      : widget.isProcessing ? 'PROCESSING...' 
                      : 'AI ANALYSIS',
                  style: TextStyle(
                    color: hasError ? Colors.red : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    fontFamily: 'monospace',
                    letterSpacing: 1,
                  ),
                ),
                if (widget.isProcessing)
                  Row(
                    children: [
                      SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            const Color(0xFF58A6FF).withOpacity(0.7),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Neural engine active',
                        style: TextStyle(
                          color: const Color(0xFF58A6FF).withOpacity(0.7),
                          fontSize: 10,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (widget.isProcessing)
            Text(
              '${(widget.progress * 100).toInt()}%',
              style: const TextStyle(
                color: Color(0xFF58A6FF),
                fontWeight: FontWeight.bold,
                fontSize: 18,
                fontFamily: 'monospace',
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorDetail() {
    // Determine specific error type and suggestions
    final errorType = _getErrorType();
    final suggestions = _getSuggestions(errorType);
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Error type card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.red.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.withOpacity(0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(_getErrorIcon(errorType), color: Colors.red, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getErrorTitle(errorType),
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.errorMessage ?? widget.rejectionReason ?? 'فشل التحليل',
                      style: TextStyle(
                        color: Colors.red.shade200,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        
        const SizedBox(height: 16),
        
        // Suggestions section
        Text(
          'اقتراحات للإصلاح:',
          style: TextStyle(
            color: Colors.grey.shade400,
            fontSize: 12,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(height: 8),
        
        ...suggestions.map((suggestion) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lightbulb_outline, color: Colors.orange.shade400, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  suggestion,
                  style: TextStyle(
                    color: Colors.grey.shade300,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        )),
      ],
    );
  }

  String _getErrorType() {
    final msg = (widget.errorMessage ?? widget.rejectionReason ?? '').toLowerCase();
    
    if (msg.contains('eye') || msg.contains('عين') || msg.contains('detection')) {
      return 'no_eye';
    }
    if (msg.contains('blur') || msg.contains('ضبابي') || msg.contains('unclear') || msg.contains('واضح')) {
      return 'blurry';
    }
    if (msg.contains('light') || msg.contains('إضاءة') || msg.contains('dark') || msg.contains('مظلم')) {
      return 'lighting';
    }
    if (msg.contains('align') || msg.contains('محاذاة') || msg.contains('center') || msg.contains('توسيط')) {
      return 'alignment';
    }
    return 'unknown';
  }

  IconData _getErrorIcon(String type) {
    switch (type) {
      case 'no_eye': return Icons.visibility_off;
      case 'blurry': return Icons.blur_on;
      case 'lighting': return Icons.wb_sunny;
      case 'alignment': return Icons.center_focus_strong;
      default: return Icons.error_outline;
    }
  }

  String _getErrorTitle(String type) {
    switch (type) {
      case 'no_eye': return 'لم يتم اكتشاف عين';
      case 'blurry': return 'الصورة غير واضحة';
      case 'lighting': return 'إضاءة غير مناسبة';
      case 'alignment': return 'العين غير متمركزة';
      default: return 'فشل التحليل';
    }
  }

  List<String> _getSuggestions(String type) {
    switch (type) {
      case 'no_eye':
        return [
          'تأكد من أن الكاميرا موجهة نحو عين بشرية',
          'لا تصور أشياء أخرى أو حيوانات أو صور',
          'اجعل العين تملأ معظم إطار الصورة',
          'تأكد من فتح العين بالكامل',
        ];
      case 'blurry':
        return [
          'ثبت يدك أو استخدم حامل الهاتف',
          'تأكد من نظافة عدسة الكاميرا',
          'انتظر حتى يتم ضبط التركيز البؤري',
          'تجنب الحركة أثناء الالتقاط',
        ];
      case 'lighting':
        return [
          'انتقل إلى مكان بإضاءة طبيعية',
          'تجنب الظلال على العين',
          'لا توجه ضوءاً ساطعاً مباشرة للعين',
          'الإضاءة المتساوية أفضل',
        ];
      case 'alignment':
        return [
          'ضع العين في منتصف الإطار',
          'اجعل العين تشغل 60-80% من الصورة',
          'تجنب اللقطات الجانبية',
          'انظر مباشرة للكاميرا',
        ];
      default:
        return [
          'حاول التقاط صورة جديدة',
          'تأكد من الإضاءة الجيدة',
          'تأكد من أن العين واضحة ومتمركزة',
        ];
    }
  }

  Widget _buildProcessingSteps() {
    return Column(
      children: [
        // Step 1: Eye Detection
        _buildStepRow(
          step: 1,
          label: 'Eye Detection (YOLO)',
          status: widget.gatekeeperPassed == null 
              ? (widget.isProcessing && widget.progress < 0.4 ? StepStatus.running : StepStatus.pending)
              : (widget.gatekeeperPassed! ? StepStatus.passed : StepStatus.failed),
          confidence: widget.gatekeeperConfidence,
        ),
        
        _buildConnector(widget.gatekeeperPassed == true),
        
        // Step 2: Model Inference
        _buildStepRow(
          step: 2,
          label: 'Model Inference (ONNX)',
          status: widget.gatekeeperPassed == true 
              ? (widget.progress >= 0.9 ? StepStatus.passed : StepStatus.running)
              : StepStatus.pending,
        ),
        
        const SizedBox(height: 24),
        
        // Progress Bar
        _buildProgressBar(),
        
        const SizedBox(height: 12),
        
        // Current Step Label
        Center(
          child: Text(
            widget.currentStep,
            style: TextStyle(
              color: Colors.grey.shade400,
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStepRow({
    required int step,
    required String label,
    required StepStatus status,
    double? confidence,
  }) {
    Color color;
    IconData icon;
    bool isActive = false;
    
    switch (status) {
      case StepStatus.pending:
        color = Colors.grey.shade600;
        icon = Icons.radio_button_unchecked;
        break;
      case StepStatus.running:
        color = const Color(0xFF58A6FF);
        icon = Icons.adjust;
        isActive = true;
        break;
      case StepStatus.passed:
        color = const Color(0xFF39D353);
        icon = Icons.check_circle;
        break;
      case StepStatus.failed:
        color = Colors.red;
        icon = Icons.cancel;
        break;
    }
    
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: isActive ? BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withOpacity(0.4), blurRadius: 10)],
          ) : null,
          child: isActive 
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(color),
                      ),
                    ),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                )
              : Icon(icon, color: color, size: 26),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: status == StepStatus.pending ? Colors.grey.shade500 : Colors.white,
              fontSize: 13,
              fontWeight: status == StepStatus.running ? FontWeight.bold : FontWeight.normal,
              fontFamily: 'monospace',
            ),
          ),
        ),
        if (confidence != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withOpacity(0.3)),
            ),
            child: Text(
              '${(confidence * 100).toStringAsFixed(0)}%',
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildConnector(bool isActive) {
    return Container(
      margin: const EdgeInsets.only(left: 15),
      height: 20,
      width: 2,
      color: isActive 
          ? const Color(0xFF39D353).withOpacity(0.5) 
          : Colors.grey.shade800,
    );
  }

  Widget _buildProgressBar() {
    return Stack(
      children: [
        Container(
          height: 8,
          decoration: BoxDecoration(
            color: Colors.grey.shade800,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 300),
          widthFactor: widget.progress,
          child: Container(
            height: 8,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF58A6FF), Color(0xFF39D353)],
              ),
              borderRadius: BorderRadius.circular(4),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF58A6FF).withOpacity(0.5),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWaitingState() {
    return Center(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.grey.shade900,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.add_a_photo_outlined, 
              size: 48, 
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'التقط صورة لبدء التحليل',
            style: TextStyle(
              color: Colors.grey.shade400,
              fontSize: 14,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'تأكد من وضوح العين وإضاءة جيدة',
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 11,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}

enum StepStatus { pending, running, passed, failed }
