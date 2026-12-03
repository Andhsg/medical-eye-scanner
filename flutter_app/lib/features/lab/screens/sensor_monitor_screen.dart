import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/esp32_sensor_service.dart';
import '../widgets/fft_spectrum_widget.dart';

/// ICU-Style Bio-Dashboard Sensor Monitor
/// Displays 7 data grids: 3 live (Hb, SpO2, BPM) + 4 manual (R, G, B, SkinTone, Age)
/// Includes live PPG waveform oscilloscope
/// 
/// SENSORS:
/// ✅ MAX30102 - LIVE: Hb, SpO2, HR, PPG
/// ⏳ AS7341 - لم يصل بعد! (Spectral 10-channel sensor)
///    TODO: عند وصوله:
///    - إضافة قسم SPECTRAL DATA
///    - تحويل القيم اليدوية R/G/B إلى قراءات حقيقية
///    - إضافة طيف ألوان مرئي (380nm-780nm)
class SensorMonitorScreen extends StatefulWidget {
  const SensorMonitorScreen({super.key});

  @override
  State<SensorMonitorScreen> createState() => _SensorMonitorScreenState();
}

class _SensorMonitorScreenState extends State<SensorMonitorScreen> {
  final ESP32SensorService _sensorService = ESP32SensorService();
  
  // Manual input controllers (R, G, B, SkinTone, Age only - Hb is now LIVE)
  final _rController = TextEditingController(text: '200');
  final _gController = TextEditingController(text: '180');
  final _bController = TextEditingController(text: '175');
  final _skinToneController = TextEditingController(text: '3');
  final _ageController = TextEditingController(text: '30');
  
  // Live sensor values (Hb, SpO2, HR)
  double _hemoglobin = 0.0;
  double _spo2 = 0.0;
  double _heartRate = 0.0;
  int _quality = 0;
  List<double> _ppgData = [];
  bool _isConnected = false;
  bool _isScanning = false;
  bool _isDisplayReady = false; // New: only show values when locked
  
  StreamSubscription<ESP32SensorData>? _dataSubscription;
  StreamSubscription<ESP32Status>? _statusSubscription;
  StreamSubscription<List<double>>? _ppgSubscription;

  @override
  void initState() {
    super.initState();
    _initializeSensor();
    _loadManualValues();
  }
  
  // AS7341 Spectral data
  bool _hasSpectralData = false;
  double _spectralR = 0.0;
  double _spectralG = 0.0;
  double _spectralB = 0.0;

  void _loadManualValues() {
    _rController.text = _sensorService.manualR.toString();
    _gController.text = _sensorService.manualG.toString();
    _bController.text = _sensorService.manualB.toString();
    _skinToneController.text = _sensorService.manualSkinTone.toString();
    _ageController.text = _sensorService.manualAge.toString();
  }

  void _saveManualValues() {
    _sensorService.manualR = double.tryParse(_rController.text) ?? 200.0;
    _sensorService.manualG = double.tryParse(_gController.text) ?? 180.0;
    _sensorService.manualB = double.tryParse(_bController.text) ?? 175.0;
    _sensorService.manualSkinTone = int.tryParse(_skinToneController.text) ?? 3;
    _sensorService.manualAge = int.tryParse(_ageController.text) ?? 30;
  }

  Future<void> _initializeSensor() async {
    await _sensorService.initialize();
    
    _statusSubscription = _sensorService.statusStream.listen((status) {
      setState(() {
        _isConnected = status.isConnected;
        _isScanning = status.isScanning;
      });
    });
    
    _dataSubscription = _sensorService.sensorDataStream.listen((data) {
      setState(() {
        _hemoglobin = data.hemoglobin;  // LIVE Hb
        _spo2 = data.spo2;
        _heartRate = data.heartRate;
        _quality = data.quality;
        _isDisplayReady = _sensorService.isDisplayReady;
        
        // AS7341 Spectral data - USE NORMALIZED VALUES (0-255)
        if (data.hasSpectralData) {
          _hasSpectralData = true;
          _spectralR = data.spectralR;  // Already normalized 0-255
          _spectralG = data.spectralG;  // Already normalized 0-255
          _spectralB = data.spectralB;  // Already normalized 0-255
        }
      });
    });
    
    _ppgSubscription = _sensorService.ppgStream.listen((ppgData) {
      setState(() {
        _ppgData = ppgData;
      });
    });
    
    setState(() {
      _isConnected = _sensorService.isConnected;
    });
  }

  Future<void> _connectSensor() async {
    setState(() => _isScanning = true);
    await _sensorService.scanAndConnect();
    setState(() => _isScanning = false);
  }

  @override
  void dispose() {
    _saveManualValues();
    _dataSubscription?.cancel();
    _statusSubscription?.cancel();
    _ppgSubscription?.cancel();
    _rController.dispose();
    _gController.dispose();
    _bController.dispose();
    _skinToneController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161B22),
        title: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _isConnected 
                    ? const Color(0xFF39D353) 
                    : Colors.red,
                boxShadow: [
                  BoxShadow(
                    color: (_isConnected ? const Color(0xFF39D353) : Colors.red)
                        .withOpacity(0.5),
                    blurRadius: 8,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'BIO-DASHBOARD',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _isScanning ? null : _connectSensor,
            icon: _isScanning 
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _isConnected ? Icons.bluetooth_connected : Icons.bluetooth_searching,
                    color: _isConnected ? const Color(0xFF39D353) : Colors.orange,
                  ),
            label: Text(
              _isConnected ? 'CONNECTED' : (_isScanning ? 'SCANNING...' : 'CONNECT'),
              style: TextStyle(
                color: _isConnected ? const Color(0xFF39D353) : Colors.orange,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // PPG Waveform
            _buildPPGWaveform(),
            const SizedBox(height: 16),
            
            // FFT Spectrum Visualization
            FFTSpectrumWidget(sensorService: _sensorService),
            const SizedBox(height: 24),
            
            // Section Header: LIVE VITALS
            _buildSectionHeader('LIVE VITALS', Colors.green, 'FROM MAX30102'),
            const SizedBox(height: 12),
            
            // Live Sensor Cards (Hb, SpO2, BPM) - ALL THREE NOW LIVE
            Row(
              children: [
                Expanded(child: _buildLiveCard(
                  label: 'Hb',
                  value: _quality > 0 ? (_isDisplayReady ? _hemoglobin.toStringAsFixed(1) : '...') : '--',
                  unit: 'g/dL',
                  color: const Color(0xFFFF7B72),
                  icon: Icons.bloodtype,
                  isLive: _quality > 0,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildLiveCard(
                  label: 'SpO₂',
                  value: _quality > 0 ? (_isDisplayReady ? _spo2.toStringAsFixed(0) : '...') : '--',
                  unit: '%',
                  color: const Color(0xFF58A6FF),
                  icon: Icons.water_drop,
                  isLive: _quality > 0,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildLiveCard(
                  label: 'BPM',
                  value: _quality > 0 ? (_isDisplayReady ? _heartRate.toStringAsFixed(0) : '...') : '--',
                  unit: 'bpm',
                  color: const Color(0xFFFF6B6B),
                  icon: Icons.favorite,
                  isLive: _quality > 0,
                )),
              ],
            ),
            const SizedBox(height: 8),
            
            // Quality indicator
            _buildQualityBar(),
            
            const SizedBox(height: 24),
            
            // Section Header: MANUAL INPUTS
            _buildSectionHeader('MANUAL INPUTS', Colors.orange, 'SKIN TONE • AGE'),
            const SizedBox(height: 12),
            
            // Manual Input Cards Row 1 (SkinTone, Age)
            Row(
              children: [
                Expanded(child: _buildManualCard(
                  label: 'Skin Tone',
                  controller: _skinToneController,
                  unit: '1-6',
                  color: const Color(0xFFD2A679),
                  icon: Icons.palette,
                  hint: 'Fitzpatrick',
                  isInteger: true,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildManualCard(
                  label: 'Age',
                  controller: _ageController,
                  unit: 'years',
                  color: const Color(0xFFA5D6A7),
                  icon: Icons.cake,
                  hint: '1-100',
                  isInteger: true,
                )),
              ],
            ),
            const SizedBox(height: 24),
            
            // Section Header: SPECTRAL DATA (AS7341)
            _buildSectionHeader(
              'SPECTRAL DATA (AS7341)', 
              _hasSpectralData ? Colors.purple : Colors.grey,
              _hasSpectralData ? 'LIVE FROM SENSOR' : 'انتظار الحساس...',
            ),
            const SizedBox(height: 12),
            
            // AS7341 R/G/B Cards (LIVE when available, otherwise manual)
            Row(
              children: [
                Expanded(child: _buildLiveCard(
                  label: 'R (630nm)',
                  value: _hasSpectralData ? _spectralR.toStringAsFixed(0) : _rController.text,
                  unit: '',
                  color: Colors.red,
                  icon: Icons.circle,
                  isLive: _hasSpectralData,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildLiveCard(
                  label: 'G (515nm)',
                  value: _hasSpectralData ? _spectralG.toStringAsFixed(0) : _gController.text,
                  unit: '',
                  color: Colors.green,
                  icon: Icons.circle,
                  isLive: _hasSpectralData,
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildLiveCard(
                  label: 'B (445nm)',
                  value: _hasSpectralData ? _spectralB.toStringAsFixed(0) : _bController.text,
                  unit: '',
                  color: Colors.blue,
                  icon: Icons.circle,
                  isLive: _hasSpectralData,
                )),
              ],
            ),
            
            // Show manual R/G/B inputs only if no spectral data
            if (!_hasSpectralData) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.orange, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AS7341 غير متصل - استخدم القيم اليدوية:',
                        style: TextStyle(color: Colors.orange, fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _buildManualCard(
                    label: 'R',
                    controller: _rController,
                    unit: '',
                    color: Colors.red,
                    icon: Icons.circle,
                    hint: '0-65535',
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: _buildManualCard(
                    label: 'G',
                    controller: _gController,
                    unit: '',
                    color: Colors.green,
                    icon: Icons.circle,
                    hint: '0-65535',
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: _buildManualCard(
                    label: 'B',
                    controller: _bController,
                    unit: '',
                    color: Colors.blue,
                    icon: Icons.circle,
                    hint: '0-65535',
                  )),
                ],
              ),
            ],
            
            const SizedBox(height: 32),
            
            // Ready to Diagnose Button
            _buildDiagnoseButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color, String subtitle) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 24,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                letterSpacing: 2,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(
                color: Colors.grey[600],
                fontSize: 10,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPPGWaveform() {
    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _quality > 0 ? const Color(0xFF39D353) : Colors.grey[800]!,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  Icons.show_chart,
                  color: _quality > 0 ? const Color(0xFF39D353) : Colors.grey,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  'PPG WAVEFORM',
                  style: TextStyle(
                    color: _quality > 0 ? const Color(0xFF39D353) : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                    letterSpacing: 1,
                  ),
                ),
                const Spacer(),
                if (_quality > 0)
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
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: _quality > 0 && _ppgData.isNotEmpty
                  ? CustomPaint(
                      size: Size.infinite,
                      painter: PPGWaveformPainter(
                        data: _ppgData,
                        color: const Color(0xFF39D353),
                      ),
                    )
                  : Center(
                      child: Text(
                        _isConnected 
                            ? 'Place finger on sensor...'
                            : 'Connect sensor to view waveform',
                        style: TextStyle(
                          color: Colors.grey[600],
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

  Widget _buildLiveCard({
    required String label,
    required String value,
    required String unit,
    required Color color,
    required IconData icon,
    required bool isLive,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLive ? color.withOpacity(0.5) : Colors.grey[800]!,
          width: isLive ? 2 : 1,
        ),
        boxShadow: isLive ? [
          BoxShadow(
            color: color.withOpacity(0.2),
            blurRadius: 12,
            spreadRadius: 0,
          ),
        ] : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.grey[400],
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
              if (isLive)
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.5),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  unit,
                  style: TextStyle(
                    color: Colors.grey[500],
                    fontSize: 14,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualCard({
    required String label,
    required TextEditingController controller,
    required String unit,
    required Color color,
    required IconData icon,
    required String hint,
    bool isInteger = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.grey[400],
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: TextInputType.numberWithOptions(decimal: !isInteger),
            inputFormatters: isInteger 
                ? [FilteringTextInputFormatter.digitsOnly]
                : [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
              hintText: hint,
              hintStyle: TextStyle(
                color: Colors.grey[700],
                fontSize: 24,
                fontFamily: 'monospace',
              ),
              suffixText: unit,
              suffixStyle: TextStyle(
                color: Colors.grey[500],
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
            onChanged: (_) => _saveManualValues(),
          ),
        ],
      ),
    );
  }

  Widget _buildQualityBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Text(
            'SIGNAL QUALITY',
            style: TextStyle(
              color: Colors.grey[500],
              fontSize: 10,
              fontFamily: 'monospace',
              letterSpacing: 1,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _quality / 100,
                backgroundColor: Colors.grey[800],
                valueColor: AlwaysStoppedAnimation(
                  _quality > 70 ? const Color(0xFF39D353) 
                      : _quality > 30 ? Colors.orange 
                      : Colors.red,
                ),
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$_quality%',
            style: TextStyle(
              color: _quality > 70 ? const Color(0xFF39D353) 
                  : _quality > 30 ? Colors.orange 
                  : Colors.red,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnoseButton() {
    final isReady = _quality > 50;  // Require decent signal quality
    
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: isReady ? _returnToDiagnose : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: isReady ? const Color(0xFF238636) : Colors.grey[800],
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: isReady ? 4 : 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isReady ? Icons.check_circle : Icons.sensors_off,
              size: 24,
            ),
            const SizedBox(width: 12),
            Text(
              isReady ? 'READY TO DIAGNOSE' : 'WAITING FOR SENSOR DATA',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _returnToDiagnose() {
    _saveManualValues();
    
    // Show confirmation with the values that will be used
    final sensorVector = _sensorService.getSensorVector();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        title: const Text(
          'SENSOR VECTOR READY',
          style: TextStyle(
            color: Colors.white,
            fontFamily: 'monospace',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The following values will be sent to the AI model:',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            _buildValueRow('Hb', sensorVector[0].toStringAsFixed(1), 'g/dL', const Color(0xFFFF7B72), isLive: _quality > 0 && _hemoglobin > 0),
            _buildValueRow('R', sensorVector[1].toStringAsFixed(0), '', Colors.red),
            _buildValueRow('G', sensorVector[2].toStringAsFixed(0), '', Colors.green),
            _buildValueRow('B', sensorVector[3].toStringAsFixed(0), '', Colors.blue),
            _buildValueRow('SpO₂', sensorVector[4].toStringAsFixed(0), '%', const Color(0xFF58A6FF), isLive: _quality > 0),
            _buildValueRow('Skin', sensorVector[5].toStringAsFixed(0), '', Colors.orange),
            _buildValueRow('Age', sensorVector[6].toStringAsFixed(0), '', Colors.green),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);  // Close dialog
              Navigator.pop(context);  // Return to DiagnosticLab
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF238636),
            ),
            child: const Text('PROCEED TO DIAGNOSE'),
          ),
        ],
      ),
    );
  }

  Widget _buildValueRow(String label, String value, String unit, Color color, {bool isLive = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.grey[400],
                  fontFamily: 'monospace',
                ),
              ),
              if (isLive) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'LIVE',
                    style: TextStyle(
                      color: color,
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ],
          ),
          Text(
            '$value $unit',
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter for PPG waveform visualization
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
