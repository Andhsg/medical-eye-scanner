import 'package:flutter/material.dart';

import '../../../shared/theme/app_theme.dart';
import '../../../core/services/sensor_status_service.dart';
import '../../../core/services/esp32_sensor_service.dart';

/// Device Connection Screen - Connect to ESP32 sensors
class DeviceConnectionScreen extends StatefulWidget {
  const DeviceConnectionScreen({super.key});

  @override
  State<DeviceConnectionScreen> createState() => _DeviceConnectionScreenState();
}

class _DeviceConnectionScreenState extends State<DeviceConnectionScreen> {
  final SensorStatusService _sensorService = SensorStatusService();
  final ESP32SensorService _esp32Service = ESP32SensorService();
  
  bool _isScanning = false;
  int _skinTone = 3;
  int _age = 30;

  @override
  Widget build(BuildContext context) {
    final esp32Status = _esp32Service.currentStatus;

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        title: const Text('Device Connection'),
        backgroundColor: Colors.transparent,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildESP32Section(esp32Status),
            const SizedBox(height: 32),
            _buildUserInputSection(),
            const SizedBox(height: 32),
            _buildHardwareGuide(),
          ],
        ),
      ),
    );
  }

  Widget _buildESP32Section(ESP32Status status) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.bluetooth,
                color: status.isConnected ? AppTheme.success : AppTheme.textMuted,
              ),
              const SizedBox(width: 12),
              Text(
                'ESP32 Sensor Hub',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppTheme.textPrimary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                _statusRow('ESP32', status.isConnected),
                _statusRow('MAX30102 (Hb/SpO2)', status.hasMAXData),
                _statusRow('AS7341 (Spectral)', status.hasSpectralData),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isScanning ? null : _scanForDevices,
              icon: _isScanning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.bluetooth_searching),
              label: Text(_isScanning ? 'Scanning...' : 'Scan for ESP32'),
            ),
          ),
          if (!status.isConnected) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.warning.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: AppTheme.warning, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No ESP32 connected. App will use camera-only mode with default sensor values.',
                      style: TextStyle(color: AppTheme.warning, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusRow(String label, bool connected) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: (connected ? AppTheme.success : AppTheme.textMuted).withOpacity(0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              connected ? 'Connected' : 'Not Connected',
              style: TextStyle(
                color: connected ? AppTheme.success : AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserInputSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Patient Information',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.textPrimary,
                ),
          ),
          const SizedBox(height: 16),
          Text('Skin Tone (Fitzpatrick Scale)', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          const SizedBox(height: 8),
          Slider(
            value: _skinTone.toDouble(),
            min: 1,
            max: 6,
            divisions: 5,
            label: '$_skinTone',
            activeColor: AppTheme.primaryTeal,
            onChanged: (v) {
              setState(() => _skinTone = v.round());
              _sensorService.setUserData(skinTone: _skinTone);
            },
          ),
          const SizedBox(height: 16),
          Text('Age', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          const SizedBox(height: 8),
          Slider(
            value: _age.toDouble(),
            min: 1,
            max: 100,
            divisions: 99,
            label: '$_age years',
            activeColor: AppTheme.primaryTeal,
            onChanged: (v) {
              setState(() => _age = v.round());
              _sensorService.setUserData(age: _age);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHardwareGuide() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hardware Setup',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.textPrimary,
                ),
          ),
          const SizedBox(height: 16),
          const _GuideStep(number: '1', text: 'Upload firmware to ESP32'),
          const _GuideStep(number: '2', text: 'Wire MAX30102 and AS7341 to I2C'),
          const _GuideStep(number: '3', text: 'Power on ESP32'),
          const _GuideStep(number: '4', text: 'Tap "Scan for ESP32" above'),
          const SizedBox(height: 16),
          Text(
            'Device name: MedicalEyeScanner',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }

  Future<void> _scanForDevices() async {
    setState(() => _isScanning = true);
    
    final connected = await _esp32Service.scanAndConnect();
    
    setState(() => _isScanning = false);
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(connected
              ? 'ESP32 connected successfully!'
              : 'No ESP32 found. Make sure device is powered on.'),
          backgroundColor: connected ? AppTheme.success : AppTheme.warning,
        ),
      );
    }
  }
}

class _GuideStep extends StatelessWidget {
  final String number;
  final String text;

  const _GuideStep({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: AppTheme.primaryTeal.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(number, style: TextStyle(color: AppTheme.primaryTeal, fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(width: 12),
          Text(text, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        ],
      ),
    );
  }
}
