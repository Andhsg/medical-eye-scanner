import 'package:shared_preferences/shared_preferences.dart';

/// Application mode enumeration
/// أنماط التطبيق
enum AppMode {
  /// Personal use mode - single user, no patient management
  /// الاستخدام الشخصي - مستخدم واحد بدون إدارة مرضى
  personal,

  /// Doctor/Medical mode - full patient management with PIN protection
  /// الوضع الطبي - إدارة كاملة للمرضى مع حماية PIN
  doctor,
}

/// Service for managing application configuration and mode selection.
/// 
/// This singleton handles first-launch detection, mode storage,
/// and app-wide configuration settings using SharedPreferences.
/// 
/// خدمة إدارة إعدادات التطبيق واختيار الوضع.
/// تتعامل مع اكتشاف أول تشغيل وحفظ الوضع والإعدادات العامة.
/// 
/// Example / مثال:
/// ```dart
/// final config = AppConfigService.instance;
/// await config.initialize();
/// 
/// if (!config.hasSelectedMode) {
///   // Show mode selection screen
/// }
/// 
/// final mode = config.currentMode;
/// ```
class AppConfigService {
  // Singleton pattern
  static final AppConfigService _instance = AppConfigService._internal();
  
  /// Get singleton instance
  /// الحصول على النسخة الوحيدة
  static AppConfigService get instance => _instance;
  
  AppConfigService._internal();

  // SharedPreferences keys
  static const String _keyAppMode = 'app_mode';
  static const String _keyFirstLaunch = 'first_launch_complete';
  static const String _keyAppVersion = 'app_version';
  static const String _keyLastUsed = 'last_used_timestamp';

  SharedPreferences? _prefs;
  bool _isInitialized = false;

  /// Check if service is initialized
  /// هل تم تهيئة الخدمة
  bool get isInitialized => _isInitialized;

  /// Initialize the configuration service
  /// Must be called before using any other methods
  /// 
  /// تهيئة خدمة الإعدادات
  /// يجب استدعاؤها قبل استخدام أي طرق أخرى
  Future<void> initialize() async {
    if (_isInitialized) return;
    
    _prefs = await SharedPreferences.getInstance();
    _isInitialized = true;
    
    // Update last used timestamp
    await _prefs!.setString(_keyLastUsed, DateTime.now().toIso8601String());
  }

  /// Ensure service is initialized before use
  /// التأكد من تهيئة الخدمة قبل الاستخدام
  void _ensureInitialized() {
    if (!_isInitialized) {
      throw StateError(
        'AppConfigService not initialized. Call initialize() first. '
        'لم يتم تهيئة الخدمة. استدع initialize() أولاً.'
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Mode Selection / اختيار الوضع
  // ═══════════════════════════════════════════════════════════════════════════

  /// Check if user has selected a mode
  /// هل اختار المستخدم وضعاً
  bool get hasSelectedMode {
    _ensureInitialized();
    return _prefs!.containsKey(_keyAppMode);
  }

  /// Get current app mode, defaults to doctor if not set
  /// الحصول على الوضع الحالي، افتراضي: طبيب
  AppMode get currentMode {
    _ensureInitialized();
    final modeStr = _prefs!.getString(_keyAppMode);
    if (modeStr == null) return AppMode.doctor;
    return AppMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => AppMode.doctor,
    );
  }

  /// Set app mode
  /// تعيين وضع التطبيق
  Future<void> setAppMode(AppMode mode) async {
    _ensureInitialized();
    await _prefs!.setString(_keyAppMode, mode.name);
  }

  /// Check if current mode is personal
  /// هل الوضع الحالي شخصي
  bool get isPersonalMode => currentMode == AppMode.personal;

  /// Check if current mode is doctor
  /// هل الوضع الحالي طبي
  bool get isDoctorMode => currentMode == AppMode.doctor;

  // ═══════════════════════════════════════════════════════════════════════════
  // First Launch / أول تشغيل
  // ═══════════════════════════════════════════════════════════════════════════

  /// Check if this is the first app launch
  /// هل هذا أول تشغيل للتطبيق
  bool get isFirstLaunch {
    _ensureInitialized();
    return !(_prefs!.getBool(_keyFirstLaunch) ?? false);
  }

  /// Mark first launch as complete
  /// تحديد أول تشغيل كمكتمل
  Future<void> setFirstLaunchComplete() async {
    _ensureInitialized();
    await _prefs!.setBool(_keyFirstLaunch, true);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // App Version / إصدار التطبيق
  // ═══════════════════════════════════════════════════════════════════════════

  /// Get stored app version
  /// الحصول على إصدار التطبيق المحفوظ
  String? get storedAppVersion {
    _ensureInitialized();
    return _prefs!.getString(_keyAppVersion);
  }

  /// Set app version
  /// تعيين إصدار التطبيق
  Future<void> setAppVersion(String version) async {
    _ensureInitialized();
    await _prefs!.setString(_keyAppVersion, version);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Utility Methods / طرق مساعدة
  // ═══════════════════════════════════════════════════════════════════════════

  /// Get last used timestamp
  /// الحصول على آخر وقت استخدام
  DateTime? get lastUsedTimestamp {
    _ensureInitialized();
    final str = _prefs!.getString(_keyLastUsed);
    return str != null ? DateTime.tryParse(str) : null;
  }

  /// Clear all configuration (for testing/reset)
  /// مسح جميع الإعدادات (للاختبار/إعادة التعيين)
  Future<void> clearAll() async {
    _ensureInitialized();
    await _prefs!.clear();
    _isInitialized = false;
  }

  /// Reset mode selection only
  /// إعادة تعيين اختيار الوضع فقط
  Future<void> resetModeSelection() async {
    _ensureInitialized();
    await _prefs!.remove(_keyAppMode);
    await _prefs!.remove(_keyFirstLaunch);
  }
}
