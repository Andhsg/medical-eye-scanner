import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';

/// Biometric & PIN Authentication Service
/// خدمة المصادقة بالبصمة و PIN
/// Note: Uses SharedPreferences with SHA256 hashed PIN for cross-platform compatibility
class BiometricService {
  static final BiometricService _instance = BiometricService._internal();
  factory BiometricService() => _instance;
  BiometricService._internal();

  final LocalAuthentication _localAuth = LocalAuthentication();
  
  static const String _pinKey = 'app_pin_hash';
  static const String _biometricEnabledKey = 'biometric_enabled';
  static const String _lockEnabledKey = 'lock_enabled';
  
  SharedPreferences? _prefs;

  /// Initialize the service
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Lock Status / حالة القفل
  // ═══════════════════════════════════════════════════════════════════════════

  /// Check if app lock is enabled
  bool get isLockEnabled => _prefs?.getBool(_lockEnabledKey) ?? false;

  /// Enable/disable app lock
  Future<void> setLockEnabled(bool enabled) async {
    await _prefs?.setBool(_lockEnabledKey, enabled);
  }

  /// Check if biometric is enabled
  bool get isBiometricEnabled => _prefs?.getBool(_biometricEnabledKey) ?? false;

  /// Enable/disable biometric
  Future<void> setBiometricEnabled(bool enabled) async {
    await _prefs?.setBool(_biometricEnabledKey, enabled);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Biometric / البصمة
  // ═══════════════════════════════════════════════════════════════════════════

  /// Check if device supports biometric
  Future<bool> isBiometricAvailable() async {
    try {
      final canCheckBiometrics = await _localAuth.canCheckBiometrics;
      final isDeviceSupported = await _localAuth.isDeviceSupported();
      debugPrint('🔐 [BIO] canCheckBiometrics: $canCheckBiometrics, isDeviceSupported: $isDeviceSupported');
      return canCheckBiometrics && isDeviceSupported;
    } on PlatformException catch (e) {
      debugPrint('🔐 [BIO] Error checking biometric: $e');
      return false;
    }
  }

  /// Get available biometric types
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _localAuth.getAvailableBiometrics();
    } on PlatformException catch (e) {
      debugPrint('🔐 [BIO] Error getting biometrics: $e');
      return [];
    }
  }

  /// Authenticate with biometric
  Future<bool> authenticateWithBiometric() async {
    try {
      debugPrint('🔐 [BIO] Starting biometric authentication...');
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'يرجى التحقق من هويتك للوصول للتطبيق',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false, // Allow PIN/pattern fallback
          useErrorDialogs: true,
        ),
      );
      debugPrint('🔐 [BIO] Authentication result: $authenticated');
      return authenticated;
    } on PlatformException catch (e) {
      debugPrint('🔐 [BIO] Authentication error: $e');
      return false;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PIN / رمز PIN (using SharedPreferences with SHA256 hash)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Check if PIN is set
  Future<bool> isPinSet() async {
    final pinHash = _prefs?.getString(_pinKey);
    return pinHash != null && pinHash.isNotEmpty;
  }

  /// Set new PIN (hash it before storing)
  Future<void> setPin(String pin) async {
    final hash = _hashPin(pin);
    await _prefs?.setString(_pinKey, hash);
    debugPrint('🔐 [PIN] PIN set successfully');
  }

  /// Verify PIN
  Future<bool> verifyPin(String pin) async {
    final storedHash = _prefs?.getString(_pinKey);
    if (storedHash == null) return false;
    
    final inputHash = _hashPin(pin);
    final result = storedHash == inputHash;
    debugPrint('🔐 [PIN] Verification result: $result');
    return result;
  }

  /// Remove PIN
  Future<void> removePin() async {
    await _prefs?.remove(_pinKey);
    await setLockEnabled(false);
    await setBiometricEnabled(false);
    debugPrint('🔐 [PIN] PIN removed');
  }

  /// Hash PIN using SHA256
  String _hashPin(String pin) {
    final bytes = utf8.encode(pin);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Combined Authentication / المصادقة المجمعة
  // ═══════════════════════════════════════════════════════════════════════════

  /// Authenticate using biometric or PIN
  /// Returns: 'success', 'failed', 'cancelled', 'no_biometric'
  Future<String> authenticate() async {
    if (!isLockEnabled) return 'success';
    
    // Try biometric first if enabled
    if (isBiometricEnabled && await isBiometricAvailable()) {
      final biometricResult = await authenticateWithBiometric();
      if (biometricResult) return 'success';
    }
    
    // Fallback to PIN
    return 'need_pin';
  }
}

