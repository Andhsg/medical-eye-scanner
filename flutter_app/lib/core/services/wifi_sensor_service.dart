import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// WiFi Sensor Service - Fallback connection via WebSocket
/// 
/// Connects to ESP32 via WiFi WebSocket when BLE is unavailable
/// ESP32 AP: see Dev_Package/Sensors/src/secrets.example.h
/// WebSocket: ws://192.168.4.1:81
class WiFiSensorService {
  static const String defaultHost = '192.168.4.1';
  static const int defaultPort = 81;
  
  WebSocketChannel? _channel;
  bool _isConnected = false;
  
  // Callbacks
  Function(int ir, int red, int timestamp)? onMaxData;
  Function(List<int> channels)? onSpectralData;
  Function(bool connected)? onConnectionChanged;
  
  // Stream controllers
  final _connectionController = StreamController<bool>.broadcast();
  final _maxDataController = StreamController<Map<String, dynamic>>.broadcast();
  final _spectralDataController = StreamController<Map<String, dynamic>>.broadcast();
  
  // Public streams
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<Map<String, dynamic>> get maxDataStream => _maxDataController.stream;
  Stream<Map<String, dynamic>> get spectralDataStream => _spectralDataController.stream;
  
  bool get isConnected => _isConnected;
  
  /// Connect to ESP32 via WebSocket
  Future<bool> connect({String host = defaultHost, int port = defaultPort}) async {
    try {
      final uri = Uri.parse('ws://$host:$port');
      print('📶 [WiFi] Connecting to $uri...');
      
      _channel = WebSocketChannel.connect(uri);
      
      // Listen for messages
      _channel!.stream.listen(
        _onMessage,
        onError: _onError,
        onDone: _onDone,
      );
      
      _isConnected = true;
      _connectionController.add(true);
      onConnectionChanged?.call(true);
      
      print('📶 [WiFi] ✓ Connected to ESP32 via WebSocket');
      return true;
    } catch (e) {
      print('📶 [WiFi] ✗ Connection failed: $e');
      _isConnected = false;
      _connectionController.add(false);
      return false;
    }
  }
  
  /// Disconnect from ESP32
  void disconnect() {
    _channel?.sink.close();
    _channel = null;
    _isConnected = false;
    _connectionController.add(false);
    onConnectionChanged?.call(false);
    print('📶 [WiFi] Disconnected');
  }
  
  void _onMessage(dynamic message) {
    try {
      final data = json.decode(message as String) as Map<String, dynamic>;
      final type = data['type'] as String?;
      
      if (type == 'max') {
        // MAX30102 data: {"type":"max","ir":12345,"red":12345,"ts":12345}
        final ir = data['ir'] as int;
        final red = data['red'] as int;
        final ts = data['ts'] as int;
        
        onMaxData?.call(ir, red, ts);
        _maxDataController.add(data);
        
      } else if (type == 'spectral') {
        // Spectral data: {"type":"spectral","f1":..., "f2":..., ...}
        final channels = <int>[
          data['f1'] as int,
          data['f2'] as int,
          data['f3'] as int,
          data['f4'] as int,
          data['f5'] as int,
          data['f6'] as int,
          data['f7'] as int,
          data['f8'] as int,
          data['clear'] as int,
          data['nir'] as int,
        ];
        
        onSpectralData?.call(channels);
        _spectralDataController.add(data);
        
      } else if (type == 'connected') {
        print('📶 [WiFi] ESP32 says: ${data['device']}');
      }
    } catch (e) {
      print('📶 [WiFi] Parse error: $e');
    }
  }
  
  void _onError(Object error) {
    print('📶 [WiFi] Error: $error');
    _isConnected = false;
    _connectionController.add(false);
    onConnectionChanged?.call(false);
  }
  
  void _onDone() {
    print('📶 [WiFi] Connection closed');
    _isConnected = false;
    _connectionController.add(false);
    onConnectionChanged?.call(false);
  }
  
  void dispose() {
    disconnect();
    _connectionController.close();
    _maxDataController.close();
    _spectralDataController.close();
  }
}
