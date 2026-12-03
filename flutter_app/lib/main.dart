import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'features/diagnosis/bloc/diagnosis_bloc.dart';
import 'features/diagnosis/screens/home_screen.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/lock_screen.dart';
import 'features/onboarding/screens/mode_selection_screen.dart';
import 'features/personal/screens/personal_home_screen.dart';
import 'features/settings/screens/security_settings_screen.dart';
import 'core/services/auth_service.dart';
import 'core/services/app_config_service.dart';
import 'core/services/biometric_service.dart';
import 'core/services/theme_service.dart';
import 'core/utils/medical_logger.dart';
import 'core/utils/medical_bloc_observer.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize ThemeService
  await ThemeService.instance.init();
  
  // ═══════════════════════════════════════════════════════════════════════════
  // VERBOSE SYSTEM TRACING - Enable for production validation
  // ═══════════════════════════════════════════════════════════════════════════
  MedicalLogger.verbose = true;
  Bloc.observer = MedicalBlocObserver();
  
  MedicalLogger.info('═══════════════════════════════════════════════');
  MedicalLogger.info('   MEDICAL EYE SCANNER - SYSTEM STARTUP');
  MedicalLogger.info('   Verbose Tracing: ENABLED');
  MedicalLogger.info('   Timestamp: ${DateTime.now().toIso8601String()}');
  MedicalLogger.info('═══════════════════════════════════════════════');
  
  // Lock to portrait mode for medical app
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  
  // Set system UI style
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));
  
  runApp(const MedicalEyeDiagnosisApp());
}

class MedicalEyeDiagnosisApp extends StatelessWidget {
  const MedicalEyeDiagnosisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => DiagnosisBloc()..add(InitializeDiagnosis())),
      ],
      // Listen to ThemeService changes for live theme switching
      child: AnimatedBuilder(
        animation: ThemeService.instance,
        builder: (context, _) {
          return MaterialApp(
            title: 'فاحص العين الذكي - OcuScan AI',
            debugShowCheckedModeBanner: false,
            // Dynamic theme from ThemeService
            theme: ThemeService.lightTheme,
            darkTheme: ThemeService.darkTheme,
            themeMode: ThemeService.instance.themeMode,
            home: const AuthGate(),
            locale: const Locale('ar'),
            supportedLocales: const [
              Locale('en', 'US'),
              Locale('ar', 'SA'),
            ],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            // Routes for navigation
            routes: {
              '/mode-selection': (_) => const ModeSelectionScreen(),
              '/login': (_) => const LoginScreen(),
              '/home': (context) => BlocProvider(
                create: (_) => DiagnosisBloc()..add(InitializeDiagnosis()),
                child: const HomeScreen(),
              ),
              '/personal-home': (context) => BlocProvider(
                create: (_) => DiagnosisBloc()..add(InitializeDiagnosis()),
                child: const PersonalHomeScreen(),
              ),
              '/security-settings': (_) => const SecuritySettingsScreen(),
            },
          );
        },
      ),
    );
  }
}

/// AuthGate - Checks mode selection, authentication, and lock screen
/// بوابة المصادقة - تتحقق من اختيار الوضع والمصادقة وشاشة القفل
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final AuthService _authService = AuthService();
  final BiometricService _biometricService = BiometricService();
  
  bool _isLoading = true;
  bool _isLoggedIn = false;
  bool _hasSelectedMode = true; // Default to true to avoid flash
  bool _isLocked = false; // App lock state
  bool _isPinSet = false; // PIN is configured

  @override
  void initState() {
    super.initState();
    _checkInitialState();
  }

  /// Check mode selection, authentication, and lock state
  /// التحقق من اختيار الوضع وحالة المصادقة والقفل
  Future<void> _checkInitialState() async {
    debugPrint('🔐 [AUTH GATE] Checking initial state...');
    
    // Initialize BiometricService first
    await _biometricService.init();
    
    // Check if PIN is set and lock is enabled
    _isPinSet = await _biometricService.isPinSet();
    final lockEnabled = _biometricService.isLockEnabled;
    debugPrint('🔐 [AUTH GATE] isPinSet: $_isPinSet, lockEnabled: $lockEnabled');
    
    if (_isPinSet && lockEnabled) {
      // App has lock - show lock screen first
      if (mounted) {
        setState(() {
          _isLocked = true;
          _isLoading = false;
        });
      }
      return;
    }
    
    // No lock - proceed with normal flow
    await _continueNormalFlow();
  }
  
  Future<void> _continueNormalFlow() async {
    // Initialize AppConfigService
    await AppConfigService.instance.initialize();
    
    // Check if mode has been selected
    final hasMode = AppConfigService.instance.hasSelectedMode;
    debugPrint('🔐 [AUTH GATE] hasSelectedMode: $hasMode');
    
    if (!hasMode) {
      // First launch - show mode selection
      if (mounted) {
        setState(() {
          _hasSelectedMode = false;
          _isLoading = false;
        });
      }
      return;
    }
    
    // Mode is selected - check authentication
    await _authService.initialize();
    final loggedIn = _authService.isLoggedIn;
    
    debugPrint('🔐 [AUTH GATE] isLoggedIn: $loggedIn');
    debugPrint('🔐 [AUTH GATE] currentMode: ${AppConfigService.instance.currentMode}');
    
    if (mounted) {
      setState(() {
        _isLoggedIn = loggedIn;
        _hasSelectedMode = true;
        _isLoading = false;
      });
    }
  }
  
  /// Called when user unlocks the app
  void _onUnlocked() async {
    debugPrint('🔐 [AUTH GATE] App unlocked!');
    setState(() {
      _isLocked = false;
      _isLoading = true;
    });
    await _continueNormalFlow();
  }

  @override
  Widget build(BuildContext context) {
    // Show loading splash
    if (_isLoading) {
      return Scaffold(
        backgroundColor: const Color(0xFF0D1117),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                'assets/images/eye_logo.png',
                width: 100,
                height: 100,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.remove_red_eye_outlined,
                  size: 80,
                  color: Color(0xFF00D9FF),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'فاحص العين الذكي',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF00D9FF)),
              ),
            ],
          ),
        ),
      );
    }

    // App is locked - show lock screen
    if (_isLocked) {
      return LockScreen(onUnlocked: _onUnlocked);
    }

    // First launch - show mode selection
    // أول تشغيل - عرض اختيار الوضع
    if (!_hasSelectedMode) {
      return const ModeSelectionScreen();
    }

    // Mode selected - check login status (Personal Mode doesn't require login)
    // تم اختيار الوضع - التحقق من تسجيل الدخول (الوضع الشخصي لا يتطلب تسجيل دخول)
    if (_isLoggedIn || AppConfigService.instance.isPersonalMode) {
      return const HomeScreen();
    } else {
      return const LoginScreen();
    }
  }
}

