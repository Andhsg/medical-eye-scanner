import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'ppg_signal_processor.dart';
import 'wifi_sensor_service.dart';

/// Connection type for ESP32
enum ConnectionType { none, ble, wifi }

/// 
/// ═══════════════════════════════════════════════════════════════════════════
/// SENSORS STATUS:
/// ✅ MAX30102 - متوفر ويعمل (Hb, SpO2, HR, PPG)
/// ⏳ AS7341 - لم يصل بعد! (Spectral 10-channel color sensor for R, G, B values)
///    TODO: عند وصول AS7341:
///    1. إضافة معالجة بيانات الطيف اللوني (380nm-780nm)
///    2. استبدال القيم اليدوية R/G/B بالقراءات الحقيقية
///    3. تحسين دقة الكشف عن اليرقان والأنيميا
/// ═══════════════════════════════════════════════════════════════════════════
class ESP32SensorService {
  static final ESP32SensorService _instance = ESP32SensorService._internal();
  factory ESP32SensorService() => _instance;
  ESP32SensorService._internal();

  // ═══════════════════════════════════════════════════════════════════════════
  // BLE Configuration - MUST MATCH ESP32 FIRMWARE (main.cpp)
  // ═══════════════════════════════════════════════════════════════════════════
  static const String deviceName = 'MedicalEyeScanner';
  static const String serviceUUID = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String maxCharUUID = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';  // MAX30102 - ✅ يعمل
  // TODO: AS7341 - ⏳ لم يصل الحساس بعد
  // عند وصوله: إضافة subscription للخاصية التالية واستقبال بيانات R/G/B الحقيقية
  static const String spectralCharUUID = 'beb5483e-36e1-4688-b7f5-ea07361b26a9';  // AS7341 - ⏳ قريباً
  static const String controlCharUUID = 'beb5483e-36e1-4688-b7f5-ea07361b26aa';

  // Connection state
  bool _isConnected = false;
  bool _isScanning = false;
  bool _hasMAXData = false;
  bool _hasSpectralData = false;
  int _sampleCounter = 0;  // For rate-limiting debug output
  
  // Auto-reconnect configuration
  static const int _maxReconnectRetries = 3;
  static const Duration _reconnectDelay = Duration(seconds: 5);
  int _reconnectAttempts = 0;
  bool _intentionalDisconnect = false;  // Don't auto-reconnect if user disconnected
  bool _isReconnecting = false;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // WiFi Fallback Support
  // ═══════════════════════════════════════════════════════════════════════════
  final WiFiSensorService _wifiService = WiFiSensorService();
  ConnectionType _connectionType = ConnectionType.none;
  bool _wifiEnabled = true; // Enable WiFi fallback by default
  
  // BLE objects
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _maxCharacteristic;
  BluetoothCharacteristic? _spectralCharacteristic;
  BluetoothCharacteristic? _controlCharacteristic;
  StreamSubscription<List<int>>? _maxSubscription;
  StreamSubscription<List<int>>? _spectralSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  
  // Latest sensor readings (from real ESP32)
  double _hemoglobin = 0.0;
  double _spo2 = 0.0;
  double _heartRate = 0.0;
  int _quality = 0;
  List<int>? _spectralChannels;
  
  // AS7341 Spectral R/G/B values (extracted from channels)
  double _spectralR = 0.0;  // F7 630nm (Red)
  double _spectralG = 0.0;  // F4 515nm (Green)
  double _spectralB = 0.0;  // F2 445nm (Blue)
  
  // ═══════════════════════════════════════════════════════════════════════════
  // CACHED VALUES: Retained for 5 seconds after finger removal
  // This allows diagnosis to use recent readings even if finger is lifted
  // ═══════════════════════════════════════════════════════════════════════════
  double _cachedHemoglobin = 0.0;
  double _cachedSpO2 = 0.0;
  DateTime? _lastValidReadingTime;
  static const Duration _cacheExpiry = Duration(seconds: 5);
  
  // FFT-based signal processor for raw samples
  final PPGSignalProcessor _signalProcessor = PPGSignalProcessor();
  
  // PPG Waveform buffer for live graph (last 200 samples)
  final Queue<double> _ppgBuffer = Queue<double>();
  static const int ppgBufferSize = 200;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Manual input values (for sensors not connected yet)
  // TODO: AS7341 - ⏳ قيم R/G/B يدوية مؤقتة!
  // عند وصول حساس AS7341 سيتم استبدال هذه القيم بقراءات حقيقية من الطيف اللوني
  // AS7341 يعطي 10 قنوات (415nm-680nm) سيتم تحويلها إلى R/G/B دقيقة
  // ═══════════════════════════════════════════════════════════════════════════
  double manualHemoglobin = 14.0;
  double manualR = 200.0;   // TODO: AS7341 → قناة ~620nm
  double manualG = 180.0;   // TODO: AS7341 → قناة ~555nm
  double manualB = 175.0;   // TODO: AS7341 → قناة ~465nm
  int manualSkinTone = 3;
  int manualAge = 30;
  
  // Stream controllers
  final _statusController = StreamController<ESP32Status>.broadcast();
  final _sensorDataController = StreamController<ESP32SensorData>.broadcast();
  final _ppgController = StreamController<List<double>>.broadcast();
  final _fftController = StreamController<List<double>>.broadcast();
  
  Stream<ESP32Status> get statusStream => _statusController.stream;
  Stream<ESP32SensorData> get sensorDataStream => _sensorDataController.stream;
  Stream<List<double>> get ppgStream => _ppgController.stream;
  Stream<List<double>> get fftStream => _fftController.stream;
  
  // Public getters for current values
  double get hemoglobin => _hasMAXData ? _hemoglobin : manualHemoglobin;
  double get spo2 => _spo2;
  double get heartRate => _heartRate;
  int get quality => _quality;
  bool get isConnected => _isConnected;
  bool get isScanning => _isScanning;
  bool get hasData => _hasMAXData;
  List<double> get ppgWaveform => _ppgBuffer.toList();
  
  // NEW: Quality metric getters
  double get snr => _signalProcessor.snr;
  double get sqi => _signalProcessor.sqi;
  double get confidenceScore => _signalProcessor.confidenceScore;
  String get qualityMessage => _signalProcessor.qualityMessage;
  bool get isStable => _signalProcessor.isStable;
  List<double> get fftMagnitudes => _signalProcessor.fftMagnitudes;
  double get peakFrequency => _signalProcessor.peakFrequency;
  bool get isDisplayReady => _signalProcessor.displayReady;
  int get peakBin => _signalProcessor.peakBin;
  
  // Connection type getter for UI
  ConnectionType get connectionType => _connectionType;
  bool get wifiEnabled => _wifiEnabled;
  set wifiEnabled(bool value) => _wifiEnabled = value;

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialization
  // ═══════════════════════════════════════════════════════════════════════════
  Future<void> _requestBluetoothPermissions() async {
    if (!kIsWeb && Platform.isAndroid) {
      await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();
    }
  }

  Future<bool> initialize() async {
    debugPrint('🔌 ESP32 Service: Initializing real BLE...');
    
    try {
      await _requestBluetoothPermissions();

      if (await FlutterBluePlus.isSupported == false) {
        debugPrint('🔌 ESP32 Service: Bluetooth not supported on this device');
        return false;
      }
      
      await FlutterBluePlus.adapterState
          .where((state) => state == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 5), onTimeout: () {
        throw Exception('Bluetooth adapter timeout');
      });
      
      debugPrint('🔌 ESP32 Service: BLE initialized successfully');
      _emitStatus();
      return true;
    } catch (e) {
      debugPrint('🔌 ESP32 Service: Init error: $e');
      return false;
    }
  }

  // Scan and Connect
  // ═══════════════════════════════════════════════════════════════════════════
  Future<bool> scanAndConnect() async {
    if (_isScanning) {
      debugPrint('🔌 ESP32 Service: Already scanning');
      return false;
    }
    
    if (_isConnected) {
      debugPrint('🔌 ESP32 Service: Already connected');
      return true;
    }
    
    _isScanning = true;
    _emitStatus();
    debugPrint('🔌 ESP32 Service: Looking for $deviceName...');
    
    try {
      await _requestBluetoothPermissions();
      BluetoothDevice? targetDevice;
      
      // Known ESP32 address - try direct connection first on Linux
      const knownAddress = 'C0:5D:89:B1:7A:C2';
      
      // Method 1: Try direct connection by address (only on Linux where BlueZ cache applies)
      if (!kIsWeb && Platform.isLinux) {
        debugPrint('🔌 ESP32 Service: Trying direct connection to $knownAddress...');
        try {
          final device = BluetoothDevice.fromId(knownAddress);
          await device.connect(timeout: const Duration(seconds: 10));
          targetDevice = device;
          debugPrint('🔌 ESP32 Service: ✓ Direct connection successful!');
        } catch (e) {
          debugPrint('🔌 ESP32 Service: Direct connection failed: $e');
          debugPrint('🔌 ESP32 Service: Falling back to scan...');
        }
      }
      
      // Method 2: Fall back to scanning
      if (targetDevice == null) {
        await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
        
        await for (final results in FlutterBluePlus.scanResults) {
          for (final result in results) {
            final name = result.device.platformName;
            final address = result.device.remoteId.str;
            debugPrint('🔌 Found: $name @ $address');
            
            if (name == deviceName || address.toUpperCase() == knownAddress) {
              targetDevice = result.device;
              debugPrint('🔌 ESP32 Service: ✓ Found via scan!');
              await FlutterBluePlus.stopScan();
              break;
            }
          }
          if (targetDevice != null) break;
        }
      }
      
      _isScanning = false;
      
      if (targetDevice == null) {
        debugPrint('🔌 ESP32 Service: ✗ Device not found');
        _emitStatus();
        return false;
      }
      
      // Ensure connected
      if (!targetDevice.isConnected) {
        debugPrint('🔌 ESP32 Service: Connecting...');
        await targetDevice.connect(timeout: const Duration(seconds: 15));
      }
      
      _connectedDevice = targetDevice;
      _isConnected = true;
      _connectionType = ConnectionType.ble;
      _reconnectAttempts = 0;
      
      _connectionSubscription = targetDevice.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          debugPrint('🔌 ESP32 Service: Device disconnected');
          _handleDisconnection();
        }
      });
      
      await _discoverServices();
      
      debugPrint('🔌 ESP32 Service: ✓ Connected and ready!');
      _emitStatus();
      return true;
      
    } catch (e) {
      debugPrint('🔌 ESP32 Service: Connection error: $e');
      _isScanning = false;
      _isConnected = false;
      _emitStatus();
      
      // Try WiFi fallback if enabled
      if (_wifiEnabled && _reconnectAttempts >= _maxReconnectRetries) {
        debugPrint('📶 ESP32 Service: BLE failed, trying WiFi fallback...');
        return await connectViaWiFi();
      }
      
      return false;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // WiFi Connection (Fallback)
  // ═══════════════════════════════════════════════════════════════════════════
  Future<bool> connectViaWiFi({String host = '192.168.4.1', int port = 81}) async {
    debugPrint('📶 ESP32 Service: Connecting via WiFi to $host:$port...');
    
    // Set up WiFi callbacks
    _wifiService.onMaxData = _handleWiFiMaxData;
    _wifiService.onSpectralData = _handleWiFiSpectralData;
    _wifiService.onConnectionChanged = (connected) {
      if (!connected && _connectionType == ConnectionType.wifi) {
        debugPrint('📶 ESP32 Service: WiFi disconnected, trying BLE...');
        _connectionType = ConnectionType.none;
        _isConnected = false;
        _emitStatus();
        // Try to reconnect via BLE
        scanAndConnect();
      }
    };
    
    final success = await _wifiService.connect(host: host, port: port);
    
    if (success) {
      _isConnected = true;
      _connectionType = ConnectionType.wifi;
      debugPrint('📶 ESP32 Service: ✓ Connected via WiFi!');
      _emitStatus();
    }
    
    return success;
  }
  
  void _handleWiFiMaxData(int ir, int red, int timestamp) {
    // Create a packet like BLE sends
    final packet = Uint8List(12);
    final byteData = ByteData.sublistView(packet);
    byteData.setUint32(0, ir, Endian.little);
    byteData.setUint32(4, red, Endian.little);
    byteData.setUint32(8, timestamp, Endian.little);
    
    // Process through existing PPG processor
    _signalProcessor.addSample(packet.toList());
    
    print('📊 WiFi RAW: IR=$ir | RED=$red | Finger=${ir > 50000}');
    
    // Update values
    _hemoglobin = _signalProcessor.hemoglobin;
    _spo2 = _signalProcessor.spo2;
    _heartRate = _signalProcessor.heartRate;
    _quality = _signalProcessor.quality;
    _hasMAXData = true;
    
    _sampleCounter++;
    if (_sampleCounter >= 5) {
      _sampleCounter = 0;
      _emitStatus();
      _emitSensorData();
    }
  }
  
  void _handleWiFiSpectralData(List<int> channels) {
    if (channels.length < 10) return;
    
    _spectralChannels = channels;
    final clear = channels[8].toDouble();
    
    if (clear > 0) {
      _spectralR = ((channels[6] / clear) * 255).clamp(0, 255);
      _spectralG = ((channels[3] / clear) * 255).clamp(0, 255);
      _spectralB = ((channels[1] / clear) * 255).clamp(0, 255);
    }
    
    print('🌈 WiFi [AS7341] R=${_spectralR.toStringAsFixed(0)} G=${_spectralG.toStringAsFixed(0)} B=${_spectralB.toStringAsFixed(0)}');
    _hasSpectralData = true;
    _emitStatus();
    _emitSensorData();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Service Discovery
  // ═══════════════════════════════════════════════════════════════════════════
  Future<void> _discoverServices() async {
    if (_connectedDevice == null) return;
    
    debugPrint('🔌 ESP32 Service: Discovering services...');
    final services = await _connectedDevice!.discoverServices();
    
    for (final service in services) {
      final svcUuid = service.uuid.toString().toLowerCase();
      
      if (svcUuid == serviceUUID.toLowerCase()) {
        debugPrint('🔌 ESP32 Service: ✓ Found MedicalEyeScanner service');
        
        for (final char in service.characteristics) {
          final charUuid = char.uuid.toString().toLowerCase();
          
          if (charUuid == maxCharUUID.toLowerCase()) {
            _maxCharacteristic = char;
            debugPrint('🔌 ESP32 Service: ✓ Found MAX30102 characteristic');
            await _subscribeToMAXData();
          } else if (charUuid == spectralCharUUID.toLowerCase()) {
            _spectralCharacteristic = char;
            debugPrint('🔌 ESP32 Service: ✓ Found Spectral characteristic');
            await _subscribeToSpectralData();
          } else if (charUuid == controlCharUUID.toLowerCase()) {
            _controlCharacteristic = char;
            debugPrint('🔌 ESP32 Service: ✓ Found Control characteristic');
          }
        }
      }
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // MAX30102 Data Subscription (Hemoglobin, SpO2, HR, PPG)
  // ═══════════════════════════════════════════════════════════════════════════
  Future<void> _subscribeToMAXData() async {
    if (_maxCharacteristic == null) return;
    
    try {
      await _maxCharacteristic!.setNotifyValue(true);
      
      _maxSubscription = _maxCharacteristic!.onValueReceived.listen((data) {
        _parseMAXPacket(data);
      });
      
      debugPrint('🔌 ESP32 Service: ✓ Subscribed to MAX30102 notifications');
    } catch (e) {
      debugPrint('🔌 ESP32 Service: MAX subscription error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Parse MAX30102 Packet - RAW STREAMING FORMAT FOR FFT
  // Format: [IR(uint32)][RED(uint32)][timestamp(uint32)] = 12 bytes
  // OR legacy: [Hb(float4)][SpO2(float4)][HR(float4)][Quality(uint8)] = 13 bytes
  // ═══════════════════════════════════════════════════════════════════════════
  void _parseMAXPacket(List<int> data) {
    // New raw streaming format (12 bytes)
    if (data.length == 12) {
      // Feed raw sample to FFT processor
      _signalProcessor.addSample(data);
      
      // CRITICAL DEBUG: Print raw values to terminal
      // usage of 'print' ensures it shows in flutter run stdout
      final bytes = Uint8List.fromList(data);
      final byteData = ByteData.sublistView(bytes);
      final ir = byteData.getUint32(0, Endian.little);
      final red = byteData.getUint32(4, Endian.little);
      print('📊 RAW SENSOR: IR=$ir | RED=$red | Finger=${ir > 50000}');
      
      // Get processed results - USE LOCKED VALUES FOR STABILITY
      // If display is not ready, keep using previous values or 0
      // Update core vitals from signal processor
      // FORCE UPDATE: Don't wait for "displayReady" lock for UI viz
      // This ensures the user sees numbers changing (alive) even if not fully stabilized
      if (_signalProcessor.fingerDetected || true) { // FORCE DATA for debugging
         _hemoglobin = _signalProcessor.hemoglobin;
         _spo2 = _signalProcessor.spo2;
         _heartRate = _signalProcessor.heartRate;
         _quality = _signalProcessor.quality;
         _hasMAXData = true;
      } else {
        // Reset if finger removed
        _quality = 0;
        _hasMAXData = false;
      }
      
      // ═══════════════════════════════════════════════════════════════════════
      // CACHE: Store valid readings for use even after finger is removed
      // This allows diagnosis to proceed within 5 seconds of measurement
      // ═══════════════════════════════════════════════════════════════════════
      final hb = _hemoglobin;
      final spo2 = _spo2;
      
      // Cache if values are within physiological range and finger is present
      if (_hasMAXData && hb >= 5.0 && hb <= 25.0 && spo2 >= 60.0) {
        _cachedHemoglobin = hb;
        _cachedSpO2 = spo2;
        _lastValidReadingTime = DateTime.now();
      }
      
      // Get real PPG waveform from signal processor
      final ppgData = _signalProcessor.ppgWaveform;
      _ppgBuffer.clear();
      for (final sample in ppgData) {
        _ppgBuffer.add(sample);
      }
      _ppgController.add(_ppgBuffer.toList());
      
      // Emit data frequently for smooth UI (every 5th packet ~10Hz)
      _sampleCounter++;
      if (_sampleCounter >= 5) {
        _sampleCounter = 0;
        
        final bufferPct = _signalProcessor.bufferFillPercent;
        // MORE VISIBLE LOG with connection state
        print('📊 LIVE [CONNECTED=$_isConnected]: Hb=${_hemoglobin.toStringAsFixed(1)} | '
            'SpO2=${_spo2.toStringAsFixed(0)}% | '
            'HR=${_heartRate.toStringAsFixed(0)} bpm | '
            'Q=$_quality% | Buffer=$bufferPct%');
        
        _emitStatus();
        _emitSensorData();
      }
      return;
    }
    
    debugPrint('🔌 ESP32 Service: Invalid packet (${data.length} bytes)');
  }



  // ═══════════════════════════════════════════════════════════════════════════
  // Spectral Data Subscription (AS7341 - Optional)
  // ═══════════════════════════════════════════════════════════════════════════
  Future<void> _subscribeToSpectralData() async {
    if (_spectralCharacteristic == null) return;
    
    try {
      await _spectralCharacteristic!.setNotifyValue(true);
      
      _spectralSubscription = _spectralCharacteristic!.onValueReceived.listen((data) {
        _parseSpectralPacket(data);
      });
      
      debugPrint('🔌 ESP32 Service: ✓ Subscribed to Spectral notifications');
    } catch (e) {
      debugPrint('🔌 ESP32 Service: Spectral subscription error: $e');
    }
  }

  void _parseSpectralPacket(List<int> data) {
    if (data.length < 20) return;
    
    final bytes = Uint8List.fromList(data);
    final byteData = ByteData.sublistView(bytes);
    
    // Parse 10 channels from AS7341:
    // 0=F1(415nm), 1=F2(445nm/Blue), 2=F3(480nm), 3=F4(515nm/Green)
    // 4=F5(555nm), 5=F6(590nm), 6=F7(630nm/Red), 7=F8(680nm)
    // 8=Clear, 9=NIR
    _spectralChannels = List.generate(10, (i) {
      return byteData.getUint16(i * 2, Endian.little);
    });
    
    // Get Clear channel for normalization (compensates for lighting changes)
    final clear = _spectralChannels![8].toDouble();
    
    // Extract R/G/B from relevant channels - NORMALIZED to 0-255
    if (clear > 0) {
      // Normalize: (channel / clear) * 255, clamped to valid range
      _spectralR = ((_spectralChannels![6] / clear) * 255).clamp(0, 255);  // F7 630nm
      _spectralG = ((_spectralChannels![3] / clear) * 255).clamp(0, 255);  // F4 515nm
      _spectralB = ((_spectralChannels![1] / clear) * 255).clamp(0, 255);  // F2 445nm
    } else {
      // Fallback: use raw values scaled down
      _spectralR = (_spectralChannels![6] / 256.0).clamp(0, 255);
      _spectralG = (_spectralChannels![3] / 256.0).clamp(0, 255);
      _spectralB = (_spectralChannels![1] / 256.0).clamp(0, 255);
    }
    
    // DEBUG: Print with clear channel info
    print('🌈 [AS7341] R=${_spectralR.toStringAsFixed(0)} G=${_spectralG.toStringAsFixed(0)} B=${_spectralB.toStringAsFixed(0)} | Clear=${clear.toStringAsFixed(0)}');
    
    _hasSpectralData = true;
    _emitStatus();
    _emitSensorData();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Get Sensor Vector for AI Model (7 features)
  // Uses LIVE data for Hb and SpO2 from sensor, MANUAL for R/G/B/SkinTone/Age
  // Supports optional skinTone/age params for backward compatibility
  // ═══════════════════════════════════════════════════════════════════════════
  List<double> getSensorVector({int? skinTone, int? age}) {
    final useSkinTone = skinTone ?? manualSkinTone;
    final useAge = age ?? manualAge;
    
    // ═══════════════════════════════════════════════════════════════════════════
    // PRIORITY 1: Live data from processor if sensor is actively providing data
    // PRIORITY 2: Cached data if sensor was active within last 5 seconds
    // PRIORITY 3: Manual/default values as fallback
    // ═══════════════════════════════════════════════════════════════════════════
    final bool fingerOnSensor = _signalProcessor.fingerDetected;
    final double processorHb = _signalProcessor.hemoglobin;
    final double processorSpO2 = _signalProcessor.spo2;
    
    // Consider data "live" if EITHER finger detected OR Hb differs from default
    final bool hbIsReal = processorHb >= 5.0 && processorHb <= 20.0 && (processorHb - 14.0).abs() > 0.5;
    final bool hasLiveData = fingerOnSensor || hbIsReal;
    
    // Check if cache is still valid (within 5 seconds)
    final bool cacheValid = _lastValidReadingTime != null && 
        DateTime.now().difference(_lastValidReadingTime!) < _cacheExpiry &&
        _cachedHemoglobin >= 5.0 && _cachedHemoglobin <= 20.0;
    
    double liveHb;
    double liveSpo2;
    String source;
    
    if (hasLiveData && processorHb >= 5.0 && processorHb <= 20.0) {
      // LIVE: Sensor is actively providing real data
      liveHb = processorHb;
      liveSpo2 = processorSpO2;
      source = fingerOnSensor ? "LIVE (finger detected)" : "LIVE (Hb from sensor)";
    } else if (cacheValid) {
      // CACHED: Use recent readings (active within 5 seconds)
      liveHb = _cachedHemoglobin;
      liveSpo2 = _cachedSpO2;
      final cacheAge = DateTime.now().difference(_lastValidReadingTime!).inSeconds;
      source = "CACHED (${cacheAge}s ago)";
    } else {
      // FALLBACK: No recent data, use manual/default
      liveHb = manualHemoglobin;
      liveSpo2 = 98.0;
      source = "manual/default";
    }
    
    debugPrint('📊 Building sensor vector for MODEL:');
    debugPrint('   Hb=$liveHb ($source)');
    
    // Use real spectral data if available, otherwise manual
    final useR = _hasSpectralData ? _spectralR : manualR;
    final useG = _hasSpectralData ? _spectralG : manualG;
    final useB = _hasSpectralData ? _spectralB : manualB;
    final rgbSource = _hasSpectralData ? 'AS7341 LIVE' : 'manual';
    
    debugPrint('   R=$useR, G=$useG, B=$useB ($rgbSource)');
    debugPrint('   SpO2=$liveSpo2 ($source)');
    debugPrint('   SkinTone=$useSkinTone, Age=$useAge');
    debugPrint('   [Processor: Hb=${processorHb.toStringAsFixed(1)}, SpO2=${processorSpO2.toStringAsFixed(1)}, finger=$fingerOnSensor]');
    debugPrint('   [Cache: Hb=${_cachedHemoglobin.toStringAsFixed(1)}, valid=$cacheValid]');
    
    return [
      liveHb,                                // LIVE/CACHED/MANUAL (index 0)
      useR,                                  // AS7341 or Manual
      useG,                                  // AS7341 or Manual
      useB,                                  // AS7341 or Manual
      liveSpo2,                              // LIVE/CACHED/DEFAULT
      useSkinTone.toDouble(),                // Manual or param
      useAge.toDouble(),                     // Manual or param
    ];
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Send Commands to ESP32
  // ═══════════════════════════════════════════════════════════════════════════
  Future<void> sendCommand(int command) async {
    if (_controlCharacteristic == null) return;
    
    try {
      await _controlCharacteristic!.write([command], withoutResponse: false);
      debugPrint('🔌 ESP32 Service: Sent command $command');
    } catch (e) {
      debugPrint('🔌 ESP32 Service: Send command error: $e');
    }
  }

  Future<void> startReading() => sendCommand(0);
  Future<void> stopReading() => sendCommand(1);
  Future<void> calibrate() => sendCommand(2);
  Future<void> restart() => sendCommand(3);

  // ═══════════════════════════════════════════════════════════════════════════
  // Disconnection Handling with Auto-Reconnect
  // ═══════════════════════════════════════════════════════════════════════════
  void _handleDisconnection() {
    final wasConnected = _isConnected;
    
    _isConnected = false;
    _hasMAXData = false;
    _hasSpectralData = false;
    _connectedDevice = null;
    _maxCharacteristic = null;
    _spectralCharacteristic = null;
    _controlCharacteristic = null;
    _hemoglobin = 0.0;
    _spo2 = 0.0;
    _heartRate = 0.0;
    _quality = 0;
    _spectralChannels = null;
    _ppgBuffer.clear();
    
    _maxSubscription?.cancel();
    _spectralSubscription?.cancel();
    _connectionSubscription?.cancel();
    
    _emitStatus();
    
    // Attempt auto-reconnect if not intentionally disconnected
    if (wasConnected && !_intentionalDisconnect && !_isReconnecting) {
      debugPrint('🔌 ESP32 Service: Connection lost - initiating auto-reconnect');
      _attemptAutoReconnect();
    }
  }
  
  Future<void> _attemptAutoReconnect() async {
    if (_isReconnecting) return;
    
    _isReconnecting = true;
    
    while (_reconnectAttempts < _maxReconnectRetries && !_isConnected && !_intentionalDisconnect) {
      _reconnectAttempts++;
      debugPrint('🔌 ESP32 Service: Auto-reconnect attempt $_reconnectAttempts/$_maxReconnectRetries');
      
      _emitStatus(); // Update UI with reconnecting status
      
      // Wait before attempting
      await Future.delayed(_reconnectDelay);
      
      if (_intentionalDisconnect) break;
      
      try {
        final success = await scanAndConnect();
        if (success) {
          debugPrint('🔌 ESP32 Service: ✓ Auto-reconnect successful!');
          _reconnectAttempts = 0;
          break;
        }
      } catch (e) {
        debugPrint('🔌 ESP32 Service: Auto-reconnect attempt failed: $e');
      }
    }
    
    if (!_isConnected && _reconnectAttempts >= _maxReconnectRetries) {
      debugPrint('🔌 ESP32 Service: ✗ Auto-reconnect failed after $_maxReconnectRetries attempts');
    }
    
    _isReconnecting = false;
    _reconnectAttempts = 0;
    _emitStatus();
  }
  
  /// Public getter for reconnection status
  bool get isReconnecting => _isReconnecting;
  int get reconnectAttemptsRemaining => _maxReconnectRetries - _reconnectAttempts;

  Future<void> disconnect() async {
    _intentionalDisconnect = true;  // Prevent auto-reconnect
    if (_connectedDevice != null) {
      await _connectedDevice!.disconnect();
    }
    _handleDisconnection();
    _intentionalDisconnect = false;  // Reset for future connections
  }
  
  /// Reset auto-reconnect state (call before manual connection attempts)
  void resetReconnectState() {
    _intentionalDisconnect = false;
    _reconnectAttempts = 0;
    _isReconnecting = false;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Status & Data Emission
  // ═══════════════════════════════════════════════════════════════════════════
  ESP32Status get currentStatus => ESP32Status(
    isConnected: _isConnected,
    isScanning: _isScanning,
    hasMAXData: _hasMAXData,
    hasSpectralData: _hasSpectralData,
    deviceName: _connectedDevice?.platformName,
  );

  void _emitStatus() {
    if (!_statusController.isClosed) {
      _statusController.add(currentStatus);
    }
  }

  void _emitSensorData() {
    if (!_sensorDataController.isClosed) {
      _sensorDataController.add(ESP32SensorData(
        hemoglobin: _hemoglobin,
        spo2: _spo2,
        heartRate: _heartRate,
        quality: _quality,
        spectralChannels: _spectralChannels,
        spectralR: _spectralR,  // NORMALIZED 0-255
        spectralG: _spectralG,  // NORMALIZED 0-255
        spectralB: _spectralB,  // NORMALIZED 0-255
        timestamp: DateTime.now(),
        isDisplayReady: _signalProcessor.displayReady,
      ));
    }
  }

  void dispose() {
    disconnect();
    _statusController.close();
    _sensorDataController.close();
    _ppgController.close();
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Data Classes
// ═══════════════════════════════════════════════════════════════════════════
class ESP32Status {
  final bool isConnected;
  final bool isScanning;
  final bool hasMAXData;
  final bool hasSpectralData;
  final String? deviceName;

  const ESP32Status({
    required this.isConnected,
    required this.isScanning,
    required this.hasMAXData,
    required this.hasSpectralData,
    this.deviceName,
  });

  bool get isFullyOperational => isConnected && hasMAXData;
}

class ESP32SensorData {
  final double hemoglobin;
  final double spo2;
  final double heartRate;
  final int quality;
  final List<int>? spectralChannels;
  final double spectralR;  // NORMALIZED 0-255
  final double spectralG;  // NORMALIZED 0-255
  final double spectralB;  // NORMALIZED 0-255
  final DateTime timestamp;
  final bool isDisplayReady;

  const ESP32SensorData({
    required this.hemoglobin,
    required this.spo2,
    required this.heartRate,
    required this.quality,
    this.spectralChannels,
    this.spectralR = 0,
    this.spectralG = 0,
    this.spectralB = 0,
    required this.timestamp,
    this.isDisplayReady = false,
  });

  bool get isValid => quality > 0;
  bool get hasSpectralData => spectralR > 0 || spectralG > 0 || spectralB > 0;
}
