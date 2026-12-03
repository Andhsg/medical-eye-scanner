import 'dart:typed_data';
import 'package:flutter/material.dart';

/// ResultsCard - Desktop-style diagnosis results with full medical data
/// Shows: prediction, confidence, GradCAM, sensor vector, probability distribution
class ResultsCard extends StatelessWidget {
  final String prediction;
  final double confidence;
  final List<double>? probabilities;
  final bool wasOverridden;
  final String? overrideReason;
  final VoidCallback? onNewScan;
  final VoidCallback? onSaveReport;
  final VoidCallback? onPdfExport;
  final VoidCallback? onShare;
  
  // Image data
  final Uint8List? originalImage;
  final Uint8List? gradcamImage;
  
  // 7-element sensor vector [Hb, R, G, B, SpO2, SkinTone, Age]
  final List<double>? sensorVector;
  
  const ResultsCard({
    super.key,
    required this.prediction,
    required this.confidence,
    this.probabilities,
    this.wasOverridden = false,
    this.overrideReason,
    this.onNewScan,
    this.onSaveReport,
    this.onPdfExport,
    this.onShare,
    this.originalImage,
    this.gradcamImage,
    this.sensorVector,
  });

  @override
  Widget build(BuildContext context) {
    // Model outputs: anemia, jaundice, conjunctivitis, normal
    final isHealthy = prediction.toLowerCase().contains('healthy') || 
                      prediction.toLowerCase().contains('normal') ||
                      prediction.toLowerCase().contains('سليم');
    
    return SingleChildScrollView(
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0D1117),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: wasOverridden 
                ? Colors.orange.withOpacity(0.5)
                : isHealthy 
                    ? const Color(0xFF39D353).withOpacity(0.5)
                    : Colors.red.withOpacity(0.5),
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            _buildHeader(isHealthy),
            
            const Divider(color: Color(0xFF21262D), height: 1),
            
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Images: Original + GradCAM side by side
                  if (originalImage != null || gradcamImage != null)
                    _buildImageSection(),
                  
                  const SizedBox(height: 20),
                  
                  // Main Result Card
                  _buildMainResult(isHealthy),
                  
                  const SizedBox(height: 20),
                  
                  // Override warning
                  if (wasOverridden)
                    _buildOverrideWarning(),
                  
                  if (wasOverridden)
                    const SizedBox(height: 16),
                  
                  // Sensor Vector (7 inputs to model)
                  if (sensorVector != null && sensorVector!.isNotEmpty)
                    _buildSensorVectorSection(),
                  
                  const SizedBox(height: 20),
                  
                  // Probability Distribution
                  if (probabilities != null && probabilities!.isNotEmpty)
                    _buildProbabilityBars(),
                  
                  const SizedBox(height: 24),
                  
                  // Action Buttons
                  _buildActionButtons(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isHealthy) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: (wasOverridden 
                  ? Colors.orange
                  : isHealthy 
                      ? const Color(0xFF39D353)
                      : Colors.red).withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(
              wasOverridden 
                  ? Icons.warning_amber_rounded
                  : isHealthy 
                      ? Icons.check_circle_outline 
                      : Icons.error_outline,
              color: wasOverridden 
                  ? Colors.orange
                  : isHealthy 
                      ? const Color(0xFF39D353) 
                      : Colors.red,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DIAGNOSIS RESULT',
                  style: TextStyle(
                    color: wasOverridden ? Colors.orange : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    fontFamily: 'monospace',
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  wasOverridden ? 'تم التجاوز بناءً على بيانات الحساس' : 'اكتمل تحليل الذكاء الاصطناعي',
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 10,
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

  Widget _buildImageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('IMAGE ANALYSIS', const Color(0xFF58A6FF)),
        const SizedBox(height: 12),
        Row(
          children: [
            // Original Image
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: const Color(0xFF161B22),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade800),
                    ),
                    child: originalImage != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: Image.memory(
                              originalImage!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                          )
                        : Center(
                            child: Icon(Icons.image, color: Colors.grey.shade600, size: 32),
                          ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الصورة الأصلية',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // GradCAM Overlay
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: const Color(0xFF161B22),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.orange.shade800),
                    ),
                    child: gradcamImage != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: Image.memory(
                              gradcamImage!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.visibility, color: Colors.orange.shade600, size: 24),
                                const SizedBox(height: 4),
                                Text(
                                  'منطقة التركيز',
                                  style: TextStyle(
                                    color: Colors.orange.shade400,
                                    fontSize: 9,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'GradCAM',
                    style: TextStyle(
                      color: Colors.orange.shade400,
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMainResult(bool isHealthy) {
    final color = wasOverridden 
        ? Colors.orange
        : isHealthy 
            ? const Color(0xFF39D353) 
            : Colors.red;
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(color: color.withOpacity(0.1), blurRadius: 20),
        ],
      ),
      child: Row(
        children: [
          // Confidence Circle
          SizedBox(
            width: 80,
            height: 80,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 80,
                  height: 80,
                  child: CircularProgressIndicator(
                    value: confidence,
                    strokeWidth: 6,
                    backgroundColor: Colors.grey.shade800,
                    color: color,
                  ),
                ),
                Text(
                  '${(confidence * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          // Prediction text
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'التشخيص',
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  prediction,
                  style: TextStyle(
                    color: color,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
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

  Widget _buildSensorVectorSection() {
    final labels = ['Hb', 'R', 'G', 'B', 'SpO₂', 'Skin', 'Age'];
    final units = ['g/dL', '', '', '', '%', '', 'yr'];
    final colors = [
      const Color(0xFFFF7B72),  // Hb - red
      Colors.red,              // R
      Colors.green,            // G
      Colors.blue,             // B
      const Color(0xFF58A6FF), // SpO2 - blue
      const Color(0xFFD2A679), // Skin tone
      Colors.purple,           // Age
    ];
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('SENSOR VECTOR (7)', const Color(0xFF39D353)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF39D353).withOpacity(0.3)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(
              sensorVector!.length.clamp(0, 7),
              (i) => _buildSensorChip(
                labels[i],
                sensorVector![i].toStringAsFixed(i == 0 || i == 4 ? 1 : 0),
                units[i],
                colors[i],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSensorChip(String label, String value, String unit, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade400,
              fontSize: 10,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$value$unit',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }

  Widget _buildOverrideWarning() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orange.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning, color: Colors.orange, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'تحذير: تم تجاوز نتيجة الذكاء الاصطناعي',
                  style: TextStyle(
                    color: Colors.orange,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                if (overrideReason != null)
                  Text(
                    overrideReason!,
                    style: TextStyle(
                      color: Colors.orange.shade200,
                      fontSize: 10,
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

  Widget _buildProbabilityBars() {
    // Labels must match model output: ['anemia', 'jaundice', 'conjunctivitis', 'normal']
    final labels = ['فقر الدم (Anemia)', 'اليرقان (Jaundice)', 'التهاب الملتحمة (Conjunctivitis)', 'سليم (Normal)'];
    final colors = [
      const Color(0xFFF85149),  // Anemia - red
      const Color(0xFFD29922),  // Jaundice - yellow
      const Color(0xFFDA7429),  // Conjunctivitis - orange
      const Color(0xFF39D353),  // Normal - green
    ];
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('PROBABILITY DISTRIBUTION', Colors.purple),
        const SizedBox(height: 12),
        ...List.generate(
          probabilities!.length.clamp(0, 4),
          (i) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      labels[i],
                      style: TextStyle(
                        color: Colors.grey.shade400,
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                    ),
                    Text(
                      '${(probabilities![i] * 100).toStringAsFixed(1)}%',
                      style: TextStyle(
                        color: colors[i],
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Stack(
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: probabilities![i],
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
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        // Primary actions row
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onNewScan,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF238636),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.camera_alt, size: 18),
                label: const Text(
                  'فحص جديد',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onSaveReport,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF58A6FF),
                  side: const BorderSide(color: Color(0xFF58A6FF)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.save_alt, size: 18),
                label: const Text(
                  'حفظ',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Secondary actions (PDF & Share)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onPdfExport,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade400,
                  side: BorderSide(color: Colors.red.shade400),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.picture_as_pdf, size: 16),
                label: const Text(
                  'PDF',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onShare,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.green.shade400,
                  side: BorderSide(color: Colors.green.shade400),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.share, size: 16),
                label: const Text(
                  'مشاركة',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
