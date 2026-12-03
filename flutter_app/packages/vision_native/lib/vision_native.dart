import 'package:flutter/services.dart';

/// Dart side of the native vision helpers.
/// كل الدوال آمنة: إذا فشل الاستدعاء الأصلي تعيد null أو false ولا ترمي استثناء.
class VisionNative {
  static const MethodChannel _channel = MethodChannel('medical_eye/vision_native');

  /// Physical display metrics: xdpi, ydpi, widthPixels, heightPixels, densityDpi, model ...
  static Future<Map<String, dynamic>?> getDisplayMetrics() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('getDisplayMetrics');
    } catch (_) {
      return null;
    }
  }

  /// Front camera focal length (mm) and sensor physical size (mm).
  static Future<Map<String, dynamic>?> getFrontCameraIntrinsics() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('getFrontCameraIntrinsics');
    } catch (_) {
      return null;
    }
  }

  /// value in [0,1]; negative = restore system brightness.
  static Future<bool> setBrightness(double value) async {
    try {
      final r = await _channel.invokeMethod<bool>('setBrightness', {'value': value});
      return r ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setMaxBrightness() => setBrightness(1.0);

  static Future<bool> resetBrightness() => setBrightness(-1.0);
}
