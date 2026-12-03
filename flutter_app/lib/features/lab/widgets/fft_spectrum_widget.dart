import 'package:flutter/material.dart';
import 'dart:async';
import '../../../core/services/esp32_sensor_service.dart';

/// FFT Spectrum Visualization Widget
/// Displays live FFT spectrum with peak detection and quality metrics
class FFTSpectrumWidget extends StatefulWidget {
  final ESP32SensorService sensorService;
  
  const FFTSpectrumWidget({super.key, required this.sensorService});
  
  @override
  State<FFTSpectrumWidget> createState() => _FFTSpectrumWidgetState();
}

class _FFTSpectrumWidgetState extends State<FFTSpectrumWidget> {
  Timer? _updateTimer;
  List<double> _fftData = [];
  
  @override
  void initState() {
    super.initState();
    _updateTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) {
        setState(() {
          _fftData = widget.sensorService.fftMagnitudes;
        });
      }
    });
  }
  
  @override
  void dispose() {
    _updateTimer?.cancel();
    super.dispose();
  }
  
  @override
  Widget build(BuildContext context) {
    final service = widget.sensorService;
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.cyan.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '📊 FFT SPECTRUM',
                style: TextStyle(
                  color: Colors.cyan,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _getConfidenceColor(service.confidenceScore).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: _getConfidenceColor(service.confidenceScore)),
                ),
                child: Text(
                  '${service.confidenceScore.toStringAsFixed(0)}% CONFIDENCE',
                  style: TextStyle(
                    color: _getConfidenceColor(service.confidenceScore),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          // FFT Spectrum Graph
          Container(
            height: 150,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey[800]!),
            ),
            child: _fftData.isEmpty
                ? const Center(
                    child: Text(
                      'Waiting for data...',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : CustomPaint(
                    size: const Size(double.infinity, 150),
                    painter: FFTBarPainter(
                      data: _fftData,
                      peakBin: service.peakBin,
                      minBin: 14,  // 40 BPM
                      maxBin: 41,  // 120 BPM
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          
          // Quality Metrics Grid
          Row(
            children: [
              _buildMetricCard(
                'SNR',
                '${service.snr.toStringAsFixed(1)} dB',
                service.snr >= 5 ? Colors.green : Colors.red,
                Icons.signal_cellular_alt,
              ),
              const SizedBox(width: 8),
              _buildMetricCard(
                'SQI',
                '${(service.sqi * 100).toStringAsFixed(0)}%',
                service.sqi >= 0.6 ? Colors.green : Colors.orange,
                Icons.favorite,
              ),
              const SizedBox(width: 8),
              _buildMetricCard(
                'Peak',
                '${service.peakFrequency.toStringAsFixed(2)} Hz',
                Colors.cyan,
                Icons.show_chart,
              ),
              const SizedBox(width: 8),
              _buildMetricCard(
                'Stable',
                service.isStable ? 'YES' : 'NO',
                service.isStable ? Colors.green : Colors.red,
                Icons.timeline,
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          // Quality Message
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _getConfidenceColor(service.confidenceScore).withOpacity(0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              service.qualityMessage,
              style: TextStyle(
                color: _getConfidenceColor(service.confidenceScore),
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
  
  Widget _buildMetricCard(String label, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                color: Colors.grey[500],
                fontSize: 9,
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Color _getConfidenceColor(double confidence) {
    if (confidence >= 80) return Colors.green;
    if (confidence >= 60) return Colors.lightGreen;
    if (confidence >= 40) return Colors.orange;
    return Colors.red;
  }
}

/// Custom painter for FFT bar chart
class FFTBarPainter extends CustomPainter {
  final List<double> data;
  final int peakBin;
  final int minBin;
  final int maxBin;
  
  FFTBarPainter({
    required this.data,
    required this.peakBin,
    required this.minBin,
    required this.maxBin,
  });
  
  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty || maxBin >= data.length) return;
    
    final displayRange = maxBin - minBin;
    final barWidth = size.width / displayRange;
    
    // Draw background grid
    final gridPaint = Paint()
      ..color = Colors.grey[800]!
      ..strokeWidth = 0.5;
    
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    
    // Draw frequency labels at bottom
    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );
    
    // Draw bars for the heart rate frequency range
    for (int i = minBin; i < maxBin && i < data.length; i++) {
      final barIndex = i - minBin;
      final barHeight = data[i] * size.height * 0.9;
      final x = barIndex * barWidth;
      
      // Determine bar color
      Color barColor;
      if (i == peakBin) {
        barColor = Colors.cyan;  // Peak frequency
      } else if ((i - peakBin).abs() <= 1) {
        barColor = Colors.cyan.withOpacity(0.6);  // Adjacent to peak
      } else {
        barColor = Colors.grey[600]!;  // Normal
      }
      
      final barPaint = Paint()
        ..color = barColor
        ..style = PaintingStyle.fill;
      
      canvas.drawRect(
        Rect.fromLTWH(x + 1, size.height - barHeight, barWidth - 2, barHeight),
        barPaint,
      );
    }
    
    // Draw peak indicator
    if (peakBin >= minBin && peakBin < maxBin) {
      final peakX = (peakBin - minBin) * barWidth + barWidth / 2;
      
      // Peak line
      final peakLinePaint = Paint()
        ..color = Colors.cyan
        ..strokeWidth = 2;
      canvas.drawLine(
        Offset(peakX, 0),
        Offset(peakX, 15),
        peakLinePaint,
      );
      
      // Peak label
      final hrBpm = (peakBin * 50 / 1024 * 60).toStringAsFixed(0);
      textPainter.text = TextSpan(
        text: '$hrBpm BPM',
        style: const TextStyle(
          color: Colors.cyan,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(peakX - textPainter.width / 2, 2));
    }
    
    // Draw frequency axis labels
    _drawAxisLabel(canvas, size, textPainter, '40', 0);
    _drawAxisLabel(canvas, size, textPainter, '60', 0.25);
    _drawAxisLabel(canvas, size, textPainter, '80', 0.5);
    _drawAxisLabel(canvas, size, textPainter, '100', 0.75);
    _drawAxisLabel(canvas, size, textPainter, '120', 1.0);
  }
  
  void _drawAxisLabel(Canvas canvas, Size size, TextPainter painter, String label, double position) {
    painter.text = TextSpan(
      text: label,
      style: TextStyle(
        color: Colors.grey[600],
        fontSize: 8,
      ),
    );
    painter.layout();
    painter.paint(canvas, Offset(size.width * position - painter.width / 2, size.height - 10));
  }
  
  @override
  bool shouldRepaint(covariant FFTBarPainter oldDelegate) {
    return oldDelegate.data != data || oldDelegate.peakBin != peakBin;
  }
}
