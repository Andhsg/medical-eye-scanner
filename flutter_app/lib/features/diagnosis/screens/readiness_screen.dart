import 'package:flutter/material.dart';
import 'dart:async';

import '../../../shared/theme/app_theme.dart';
import '../../../core/services/sensor_status_service.dart';
import '../../../core/services/calibration_service.dart';
import 'camera_screen.dart';
import '../../settings/screens/device_connection_screen.dart';

/// Readiness Screen - Laboratory Aesthetic
/// Shows sensor status and environment calibration before capture
class ReadinessScreen extends StatefulWidget {
  const ReadinessScreen({super.key});

  @override
  State<ReadinessScreen> createState() => _ReadinessScreenState();
}

class _ReadinessScreenState extends State<ReadinessScreen>
    with TickerProviderStateMixin {
  final SensorStatusService _sensorService = SensorStatusService();

  late AnimationController _pulseController;
  late AnimationController _scanController;

  String _calibrationMessage = 'Initializing sensors...';
  bool _isCalibrating = true;
  bool _isReady = false;
  double _ambientLux = 0;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    _initializeSensors();
  }

  Future<void> _initializeSensors() async {
    await _sensorService.initialize();

    // Simulate environment calibration
    setState(() => _calibrationMessage = 'Measuring ambient lighting...');
    await Future.delayed(const Duration(seconds: 1));

    setState(() => _calibrationMessage = 'Calibrating spectral sensors...');
    await Future.delayed(const Duration(seconds: 1));

    setState(() => _calibrationMessage = 'Checking camera alignment...');
    await Future.delayed(const Duration(seconds: 1));

    // Check lighting
    final status = _sensorService.currentStatus;

    setState(() {
      _isCalibrating = false;
      _isReady = status.isFullyReady;
      _calibrationMessage = status.isPreliminaryMode
          ? 'Ready (Preliminary Mode)'
          : 'All systems ready';
      _ambientLux = 450; // Would be from actual sensor
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _scanController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              // Header with sensor icons
              _buildHeader(),

              const SizedBox(height: 40),

              // Main calibration visual
              Expanded(child: _buildCalibrationVisual()),

              // Status message
              _buildStatusMessage(),

              const SizedBox(height: 24),

              // Action buttons
              _buildActionButtons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final status = _sensorService.currentStatus;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Back button
        IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),

        // Sensor status indicators
        Row(
          children: [
            _SensorIcon(
              icon: Icons.camera_alt,
              label: 'Camera',
              isReady: status.cameraReady,
            ),
            const SizedBox(width: 16),
            _SensorIcon(
              icon: Icons.wb_sunny,
              label: 'Light',
              isReady: status.lightSensorReady,
            ),
            const SizedBox(width: 16),
            _SensorIcon(
              icon: Icons.waves,
              label: 'Spectral',
              isReady: status.spectralSensorReady,
            ),
          ],
        ),

        // Device connection button
        IconButton(
          icon: Icon(
            Icons.bluetooth,
            color: status.pulseOximeterConnected
                ? AppTheme.success
                : AppTheme.textMuted,
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const DeviceConnectionScreen(),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCalibrationVisual() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Animated scanner ring
        SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer scanning ring
              if (_isCalibrating)
                AnimatedBuilder(
                  animation: _scanController,
                  builder: (context, child) {
                    return Transform.rotate(
                      angle: _scanController.value * 2 * 3.14159,
                      child: Container(
                        width: 200,
                        height: 200,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.primaryTeal.withOpacity(0.3),
                            width: 2,
                          ),
                          gradient: SweepGradient(
                            colors: [
                              AppTheme.primaryTeal.withOpacity(0),
                              AppTheme.primaryTeal,
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // Inner circle
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return Container(
                    width: 160 + (_pulseController.value * 10),
                    height: 160 + (_pulseController.value * 10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (_isReady ? AppTheme.success : AppTheme.primaryTeal)
                          .withOpacity(0.1),
                      border: Border.all(
                        color: _isReady ? AppTheme.success : AppTheme.primaryTeal,
                        width: 3,
                      ),
                    ),
                    child: Icon(
                      _isReady
                          ? Icons.check_circle
                          : Icons.remove_red_eye_outlined,
                      size: 64,
                      color: _isReady ? AppTheme.success : AppTheme.primaryTeal,
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 32),

        // Environment readings
        if (!_isCalibrating) _buildEnvironmentReadings(),
      ],
    );
  }

  Widget _buildEnvironmentReadings() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.glassCard,
      child: Column(
        children: [
          Text(
            'Environment Analysis',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppTheme.textSecondary,
                ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _ReadingItem(
                icon: Icons.wb_sunny,
                value: '${_ambientLux.toInt()} lux',
                label: 'Ambient Light',
                isGood: _ambientLux >= 300,
              ),
              _ReadingItem(
                icon: Icons.thermostat,
                value: '23°C',
                label: 'Temperature',
                isGood: true,
              ),
              _ReadingItem(
                icon: Icons.water_drop,
                value: '45%',
                label: 'Humidity',
                isGood: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusMessage() {
    final status = _sensorService.currentStatus;

    return Column(
      children: [
        Text(
          _calibrationMessage,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w500,
              ),
          textAlign: TextAlign.center,
        ),
        if (status.isPreliminaryMode && !_isCalibrating) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.warning.withOpacity(0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline, 
                    color: AppTheme.warning, size: 16),
                const SizedBox(width: 6),
                Text(
                  'External sensors not connected',
                  style: TextStyle(
                    color: AppTheme.warning,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        // Main continue button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isReady
                ? () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CameraScreen(),
                      ),
                    );
                  }
                : null,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: _isReady ? AppTheme.success : AppTheme.cardDark,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_isReady ? Icons.check : Icons.hourglass_empty),
                const SizedBox(width: 8),
                Text(_isReady ? 'Begin Capture' : 'Calibrating...'),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Connect devices button
        TextButton.icon(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const DeviceConnectionScreen(),
              ),
            );
          },
          icon: const Icon(Icons.bluetooth_searching),
          label: const Text('Connect External Sensors'),
        ),
      ],
    );
  }
}

class _SensorIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isReady;

  const _SensorIcon({
    required this.icon,
    required this.label,
    required this.isReady,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: (isReady ? AppTheme.success : AppTheme.textMuted)
                .withOpacity(0.2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: isReady ? AppTheme.success : AppTheme.textMuted,
            size: 20,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

class _ReadingItem extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final bool isGood;

  const _ReadingItem({
    required this.icon,
    required this.value,
    required this.label,
    required this.isGood,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          color: isGood ? AppTheme.success : AppTheme.warning,
          size: 24,
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}
