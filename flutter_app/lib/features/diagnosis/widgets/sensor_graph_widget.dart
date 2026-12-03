import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/services/esp32_sensor_service.dart';

/// PPG Waveform Widget - Desktop-style oscilloscope display
/// Uses CustomPainter for smooth real-time rendering
class SensorGraphWidget extends StatefulWidget {
  final ESP32SensorService sensorService;
  
  const SensorGraphWidget({super.key, required this.sensorService});

  @override
  State<SensorGraphWidget> createState() => _SensorGraphWidgetState();
}

class _SensorGraphWidgetState extends State<SensorGraphWidget> {
  List<double> _ppgData = [];
  StreamSubscription? _ppgSubscription;
  int _quality = 0;

  @override
  void initState() {
    super.initState();
    
    // Listen to PPG stream from sensor service
    _ppgSubscription = widget.sensorService.ppgStream.listen((data) {
      if (!mounted) return;
      setState(() {
        _ppgData = data;
        _quality = widget.sensorService.quality;
      });
    });
    
    // Also listen to sensor data for quality updates
    widget.sensorService.sensorDataStream.listen((data) {
      if (!mounted) return;
      setState(() {
        _quality = data.quality;
      });
    });
  }

  @override
  void dispose() {
    _ppgSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLive = _quality > 0 && _ppgData.isNotEmpty;
    
    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLive ? const Color(0xFF39D353) : Colors.grey.shade800,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  Icons.show_chart,
                  color: isLive ? const Color(0xFF39D353) : Colors.grey,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  'PPG WAVEFORM',
                  style: TextStyle(
                    color: isLive ? const Color(0xFF39D353) : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                    letterSpacing: 1,
                  ),
                ),
                const Spacer(),
                if (isLive)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF39D353).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'LIVE',
                      style: TextStyle(
                        color: Color(0xFF39D353),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Waveform Canvas
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: isLive
                  ? CustomPaint(
                      size: Size.infinite,
                      painter: PPGWaveformPainter(
                        data: _ppgData,
                        color: const Color(0xFF39D353),
                      ),
                    )
                  : Center(
                      child: Text(
                        widget.sensorService.isConnected
                            ? 'ضع إصبعك على الحساس...'
                            : 'اتصل بالحساس لعرض الموجة',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter for PPG waveform visualization (copied from desktop)
class PPGWaveformPainter extends CustomPainter {
  final List<double> data;
  final Color color;

  PPGWaveformPainter({required this.data, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    // Draw grid
    final gridPaint = Paint()
      ..color = Colors.grey.withOpacity(0.1)
      ..strokeWidth = 0.5;

    for (int i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Auto-scale logic: find min/max to fill the height
    double min = double.infinity;
    double max = double.negativeInfinity;
    
    for (var val in data) {
      if (val < min) min = val;
      if (val > max) max = val;
    }
    
    // Avoid division by zero if flat line
    if (max == min) {
      max = min + 1.0; 
    }
    
    final range = max - min;
    // Add 10% padding on top and bottom
    final padding = size.height * 0.1;
    final usableHeight = size.height - (padding * 2);

    // Draw waveform
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final glowPaint = Paint()
      ..color = color.withOpacity(0.3)
      ..strokeWidth = 6.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    final path = Path();
    final step = size.width / (data.length - 1);

    for (int i = 0; i < data.length; i++) {
      final x = i * step;
      
      // Normalize value to 0..1 then scale to usable height
      final normalized = (data[i] - min) / range;
      // Invert Y because canvas 0 is top
      final y = size.height - (padding + normalized * usableHeight);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    // Draw glow effect
    canvas.drawPath(path, glowPaint);
    // Draw main line
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(PPGWaveformPainter oldDelegate) {
    return oldDelegate.data != data;
  }
}
