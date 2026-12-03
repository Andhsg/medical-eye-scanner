import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/esp32_sensor_service.dart';
import '../../../core/models/patient.dart';
import 'sensor_graph_widget.dart';

/// SensorConnectionCard - Desktop ICU-style Bio-Dashboard
/// Displays live ESP32 sensor data with dark theme and monospace fonts
/// 
/// SENSORS:
/// ✅ MAX30102 - يعرض: Hb, SpO2, HR, PPG waveform
/// ⏳ AS7341 - لم يصل بعد! عند وصوله:
///    TODO: إضافة عرض قيم R/G/B الحقيقية من الطيف اللوني
class SensorConnectionCard extends StatefulWidget {
  final VoidCallback? onConnectPressed;
  final VoidCallback? onDisconnectPressed;
  final int initialAge;
  final int initialSkinTone;
  final ValueChanged<int>? onAgeChanged;
  final ValueChanged<int>? onSkinToneChanged;
  
  // Doctor Mode patient selection
  final bool showPatientSelector;  // If true, show patient selector instead of age/skin input
  final Patient? selectedPatient;  // Currently selected patient
  final VoidCallback? onSelectPatient;  // Called when user wants to select a patient
  final VoidCallback? onAddPatient;  // Called when user wants to add new patient
  
  const SensorConnectionCard({
    super.key,
    this.onConnectPressed,
    this.onDisconnectPressed,
    this.initialAge = 30,
    this.initialSkinTone = 3,
    this.onAgeChanged,
    this.onSkinToneChanged,
    // Doctor Mode patient selection
    this.showPatientSelector = false,
    this.selectedPatient,
    this.onSelectPatient,
    this.onAddPatient,
  });

  @override
  State<SensorConnectionCard> createState() => _SensorConnectionCardState();
}

class _SensorConnectionCardState extends State<SensorConnectionCard> {
  final ESP32SensorService _sensorService = ESP32SensorService();
  StreamSubscription<ESP32Status>? _statusSubscription;
  StreamSubscription<ESP32SensorData>? _dataSubscription;
  
  // Age/Skin state
  late TextEditingController _ageController;
  late int _selectedSkinTone;
  bool _isAgeValid = true;
  String? _ageError;
  
  bool _isConnected = false;
  bool _isScanning = false;
  double _hemoglobin = 0.0;
  double _spo2 = 0.0;
  double _heartRate = 0.0;
  int _quality = 0;
  bool _isDisplayReady = false;

  @override
  void initState() {
    super.initState();
    _ageController = TextEditingController(text: widget.initialAge.toString());
    _selectedSkinTone = widget.initialSkinTone;
    _statusSubscription = _sensorService.statusStream.listen(_onStatusUpdate);
    _dataSubscription = _sensorService.sensorDataStream.listen(_onDataUpdate);
    _updateFromService();
  }
  
  @override
  void dispose() {
    _ageController.dispose();
    _statusSubscription?.cancel();
    _dataSubscription?.cancel();
    super.dispose();
  }

  void _updateFromService() {
    if (mounted) {
      setState(() {
        _isConnected = _sensorService.isConnected;
        _hemoglobin = _sensorService.hemoglobin;
        _spo2 = _sensorService.spo2;
        _heartRate = _sensorService.heartRate;
        _quality = _sensorService.quality;
        _isDisplayReady = _sensorService.isDisplayReady;
      });
    }
  }

  void _onStatusUpdate(ESP32Status status) {
    if (mounted) {
      setState(() {
        _isConnected = status.isConnected;
        _isScanning = status.isScanning;
      });
    }
  }

  void _onDataUpdate(ESP32SensorData data) {
    if (mounted) {
      setState(() {
        _hemoglobin = data.hemoglobin;
        _spo2 = data.spo2;
        _heartRate = data.heartRate;
        _quality = data.quality;
        _isDisplayReady = data.isDisplayReady;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isConnected 
              ? const Color(0xFF39D353).withOpacity(0.3) 
              : Colors.grey.shade800,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Connection Header
          _buildConnectionHeader(),
          
          const Divider(color: Color(0xFF21262D), height: 1),
          
          // User Info Section (Age & Skin Tone)
          _buildUserInfoSection(),
          
          const Divider(color: Color(0xFF21262D), height: 1),
          
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // PPG Waveform
                SensorGraphWidget(sensorService: _sensorService),
                const SizedBox(height: 16),
                
                // Section Header
                _buildSectionHeader('LIVE VITALS', const Color(0xFF39D353), 'MAX30102 SENSOR'),
                const SizedBox(height: 12),
                
                // Live Sensor Cards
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
                    const SizedBox(width: 8),
                    Expanded(child: _buildLiveCard(
                      label: 'SpO₂',
                      value: _quality > 0 ? (_isDisplayReady ? _spo2.toStringAsFixed(0) : '...') : '--',
                      unit: '%',
                      color: const Color(0xFF58A6FF),
                      icon: Icons.water_drop,
                      isLive: _quality > 0,
                    )),
                    const SizedBox(width: 8),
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
                const SizedBox(height: 12),
                
                // Quality Bar
                _buildQualityBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionHeader() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Status indicator
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _isConnected 
                  ? const Color(0xFF39D353) 
                  : _isScanning ? Colors.orange : Colors.red,
              boxShadow: [
                BoxShadow(
                  color: (_isConnected 
                      ? const Color(0xFF39D353) 
                      : _isScanning ? Colors.orange : Colors.red)
                      .withOpacity(0.5),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isConnected ? 'CONNECTED' 
                      : _isScanning ? 'SCANNING...' 
                      : 'DISCONNECTED',
                  style: TextStyle(
                    color: _isConnected ? const Color(0xFF39D353) : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    fontFamily: 'monospace',
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  _isConnected ? 'ESP32 MAX30102' : 'Press to scan',
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          // Connect/Disconnect button
          TextButton.icon(
            onPressed: _isScanning ? null : (_isConnected 
                ? widget.onDisconnectPressed 
                : widget.onConnectPressed),
            icon: _isScanning 
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orange),
                  )
                : Icon(
                    _isConnected ? Icons.bluetooth_disabled : Icons.bluetooth_searching,
                    color: _isConnected ? Colors.red : Colors.orange,
                    size: 18,
                  ),
            label: Text(
              _isConnected ? 'قطع' : 'اتصال',
              style: TextStyle(
                color: _isConnected ? Colors.red : Colors.orange,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserInfoSection() {
    // Doctor Mode: show patient selector
    if (widget.showPatientSelector) {
      return _buildPatientSelectorSection();
    }
    
    // Personal Mode: show age/skin input
    return _buildAgeSkingInputSection();
  }
  
  // Patient selector for Doctor Mode
  Widget _buildPatientSelectorSection() {
    final hasPatient = widget.selectedPatient != null;
    
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Header
          Row(
            children: [
              Container(
                width: 3,
                height: 20,
                decoration: BoxDecoration(
                  color: const Color(0xFF9C27B0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'اختيار المريض',
                style: TextStyle(
                  color: Color(0xFF9C27B0),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
              const Spacer(),
              if (hasPatient)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('✓ محدد', style: TextStyle(color: Colors.green, fontSize: 10)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          
          // Selected patient display or selection buttons
          if (hasPatient) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF161B22),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF9C27B0).withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF9C27B0).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.person, color: Color(0xFF9C27B0)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.selectedPatient!.name,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        Text(
                          '${widget.selectedPatient!.age} سنة • ${widget.selectedPatient!.gender == 'male' ? 'ذكر' : 'أنثى'}',
                          style: TextStyle(color: Colors.grey.shade400, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onSelectPatient,
                    child: const Text('تغيير', style: TextStyle(color: Color(0xFF58A6FF))),
                  ),
                ],
              ),
            ),
          ] else ...[
            // Selection buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onSelectPatient,
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('اختيار مريض'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF58A6FF),
                      side: const BorderSide(color: Color(0xFF58A6FF)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onAddPatient,
                    icon: const Icon(Icons.person_add, size: 18),
                    label: const Text('إضافة مريض'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4CAF50),
                      side: const BorderSide(color: Color(0xFF4CAF50)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'يجب اختيار مريض قبل بدء التشخيص',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
  
  // Age/Skin input for Personal Mode
  Widget _buildAgeSkingInputSection() {
    final skinColors = [
      const Color(0xFFFFDFC4),
      const Color(0xFFF0C8A0),
      const Color(0xFFD2A679),
      const Color(0xFFA67C52),
      const Color(0xFF8D5524),
      const Color(0xFF5C3D2E),
    ];
    
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Header
          Row(
            children: [
              Container(
                width: 3,
                height: 20,
                decoration: BoxDecoration(
                  color: const Color(0xFF58A6FF),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'بيانات المريض',
                style: TextStyle(
                  color: Color(0xFF58A6FF),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          // Age Input
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF58A6FF).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.person_outline, color: Color(0xFF58A6FF), size: 18),
              ),
              const SizedBox(width: 12),
              const Text('العمر', style: TextStyle(color: Colors.white, fontSize: 14)),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 80,
                    child: TextField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _isAgeValid ? Colors.white : Colors.red,
                        fontSize: 16,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      decoration: InputDecoration(
                        hintText: '30',
                        hintStyle: TextStyle(color: Colors.grey.shade600),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        filled: true,
                        fillColor: const Color(0xFF21262D),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: _isAgeValid ? const Color(0xFF30363D) : Colors.red),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: _isAgeValid ? const Color(0xFF30363D) : Colors.red),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: _isAgeValid ? const Color(0xFF58A6FF) : Colors.red),
                        ),
                        suffixText: 'سنة',
                        suffixStyle: TextStyle(color: Colors.grey.shade500, fontSize: 10),
                      ),
                      onChanged: (value) {
                        final age = int.tryParse(value);
                        setState(() {
                          if (value.isEmpty) {
                            _isAgeValid = true;
                            _ageError = null;
                          } else if (age == null || age < 1) {
                            _isAgeValid = false;
                            _ageError = 'عمر غير صالح';
                          } else if (age > 120) {
                            _isAgeValid = false;
                            _ageError = 'الحد الأقصى 120';
                          } else {
                            _isAgeValid = true;
                            _ageError = null;
                            widget.onAgeChanged?.call(age);
                          }
                        });
                      },
                    ),
                  ),
                  if (!_isAgeValid && _ageError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _ageError!,
                        style: const TextStyle(color: Colors.red, fontSize: 10),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          
          // Skin Tone - Compact responsive layout
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFD2A679).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.contrast, color: Color(0xFFD2A679), size: 16),
              ),
              const SizedBox(width: 8),
              const Text('البشرة', style: TextStyle(color: Colors.grey, fontSize: 12)),
              const Spacer(),
              // Color circles in a fixed-size row
              ...List.generate(6, (i) {
                final isSelected = _selectedSkinTone == (i + 1);
                return Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _selectedSkinTone = i + 1);
                      widget.onSkinToneChanged?.call(i + 1);
                    },
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: skinColors[i],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.grey.shade700,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: isSelected
                          ? Icon(Icons.check, color: i < 3 ? Colors.black : Colors.white, size: 11)
                          : null,
                    ),
                  ),
                );
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color, String subtitle) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 20,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                letterSpacing: 1,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ],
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isLive ? color.withOpacity(0.5) : Colors.grey.shade800,
          width: isLive ? 2 : 1,
        ),
        boxShadow: isLive ? [
          BoxShadow(
            color: color.withOpacity(0.15),
            blurRadius: 8,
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
                  Icon(icon, color: color, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
              if (isLive)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    boxShadow: [
                      BoxShadow(color: color.withOpacity(0.5), blurRadius: 4),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: color,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(width: 2),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    unit,
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 9,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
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
              color: Colors.grey.shade500,
              fontSize: 9,
              fontFamily: 'monospace',
              letterSpacing: 1,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: _quality / 100,
                backgroundColor: Colors.grey.shade800,
                valueColor: AlwaysStoppedAnimation(
                  _quality > 70 ? const Color(0xFF39D353) 
                      : _quality > 30 ? Colors.orange 
                      : Colors.red,
                ),
                minHeight: 5,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$_quality%',
            style: TextStyle(
              color: _quality > 70 ? const Color(0xFF39D353) 
                  : _quality > 30 ? Colors.orange 
                  : Colors.red,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}
