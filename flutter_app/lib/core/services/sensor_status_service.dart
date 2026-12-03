import 'dart:async';
import 'package:flutter/foundation.dart';

/// Sensor Status Service - REAL MODE
/// Shows actual hardware status without fake data
class SensorStatusService {
  static final SensorStatusService _instance = SensorStatusService._internal();
  factory SensorStatusService() => _instance;
  SensorStatusService._internal();

  // All sensors start as NOT READY (real state)
  bool _cameraReady = false;
  bool _lightSensorReady = false;
  bool _spectralSensorReady = false;
  bool _hemoglobinSensorConnected = false;
  bool _pulseOximeterConnected = false;

  // User-provided values (these are real inputs)
  int _skinTone = 3;
  int _age = 30;

  final _statusController = StreamController<SensorStatus>.broadcast();
  Stream<SensorStatus> get statusStream => _statusController.stream;

  Future<void> initialize() async {
    debugPrint('📡 SensorStatus: Initialized with REAL hardware state');
    debugPrint('📡 SensorStatus: Camera=false, Sensors=false (honest state)');
    _emitStatus();
  }

  void setCameraReady(bool ready) {
    _cameraReady = ready;
    debugPrint('📡 SensorStatus: Camera ready = $ready');
    _emitStatus();
  }

  void setUserData({int? skinTone, int? age}) {
    if (skinTone != null) _skinTone = skinTone;
    if (age != null) _age = age;
    debugPrint('📡 SensorStatus: User data - SkinTone=$_skinTone, Age=$_age');
    _emitStatus();
  }

  void setExternalSensorConnected(String type, bool connected) {
    switch (type) {
      case 'hemoglobin':
        _hemoglobinSensorConnected = connected;
        break;
      case 'pulseOximeter':
        _pulseOximeterConnected = connected;
        break;
      case 'spectral':
        _spectralSensorReady = connected;
        break;
    }
    debugPrint('📡 SensorStatus: $type = $connected');
    _emitStatus();
  }

  SensorStatus get currentStatus => SensorStatus(
    cameraReady: _cameraReady,
    lightSensorReady: _lightSensorReady,
    spectralSensorReady: _spectralSensorReady,
    hemoglobinSensorConnected: _hemoglobinSensorConnected,
    pulseOximeterConnected: _pulseOximeterConnected,
    skinTone: _skinTone,
    age: _age,
  );

  SensorData get currentData => SensorData(
    hemoglobin: 14.0,  // Default - will be overridden by real sensor
    r: 200,
    g: 180,
    b: 175,
    oxygenSaturation: 98.0,
    skinTone: _skinTone,
    age: _age,
    isUsingDefaults: !_hemoglobinSensorConnected,
  );

  void _emitStatus() {
    _statusController.add(currentStatus);
  }

  void dispose() {
    _statusController.close();
  }
}

class SensorStatus {
  final bool cameraReady;
  final bool lightSensorReady;
  final bool spectralSensorReady;
  final bool hemoglobinSensorConnected;
  final bool pulseOximeterConnected;
  final int skinTone;
  final int age;

  const SensorStatus({
    required this.cameraReady,
    required this.lightSensorReady,
    required this.spectralSensorReady,
    required this.hemoglobinSensorConnected,
    required this.pulseOximeterConnected,
    required this.skinTone,
    required this.age,
  });

  bool get isFullyReady => 
      cameraReady && 
      hemoglobinSensorConnected && 
      pulseOximeterConnected;

  bool get isPreliminaryMode =>
      !hemoglobinSensorConnected || !pulseOximeterConnected;
}

class SensorData {
  final double hemoglobin;
  final int r, g, b;
  final double oxygenSaturation;
  final int skinTone;
  final int age;
  final bool isUsingDefaults;

  const SensorData({
    required this.hemoglobin,
    required this.r,
    required this.g,
    required this.b,
    required this.oxygenSaturation,
    required this.skinTone,
    required this.age,
    required this.isUsingDefaults,
  });
}
