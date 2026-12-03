import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/biometric_service.dart';
import '../../../core/services/theme_service.dart';

/// Lock Screen - PIN and Biometric Authentication
/// شاشة القفل - البصمة و PIN
class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  
  const LockScreen({super.key, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> with SingleTickerProviderStateMixin {
  final BiometricService _biometricService = BiometricService();
  final List<String> _enteredPin = [];
  bool _isLoading = true;
  bool _showError = false;
  String _errorMessage = '';
  bool _biometricAvailable = false;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  // Theme
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F5F5);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : Colors.black87;
  Color get _accentColor => const Color(0xFF58A6FF);

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 10).chain(
      CurveTween(curve: Curves.elasticIn),
    ).animate(_shakeController);
    
    _initialize();
  }

  Future<void> _initialize() async {
    await _biometricService.init();
    _biometricAvailable = await _biometricService.isBiometricAvailable();
    setState(() => _isLoading = false);
    
    // Try biometric auth on start if enabled
    if (_biometricService.isBiometricEnabled && _biometricAvailable) {
      _authenticateWithBiometric();
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _onKeyPressed(String key) {
    HapticFeedback.lightImpact();
    
    if (_enteredPin.length < 4) {
      setState(() {
        _enteredPin.add(key);
        _showError = false;
      });

      if (_enteredPin.length == 4) {
        _verifyPin();
      }
    }
  }

  void _onBackspace() {
    HapticFeedback.lightImpact();
    if (_enteredPin.isNotEmpty) {
      setState(() {
        _enteredPin.removeLast();
        _showError = false;
      });
    }
  }

  Future<void> _verifyPin() async {
    final pin = _enteredPin.join();
    final isValid = await _biometricService.verifyPin(pin);

    if (isValid) {
      widget.onUnlocked();
    } else {
      _shakeController.forward().then((_) {
        _shakeController.reset();
      });
      setState(() {
        _enteredPin.clear();
        _showError = true;
        _errorMessage = 'رمز PIN غير صحيح';
      });
    }
  }

  Future<void> _authenticateWithBiometric() async {
    final success = await _biometricService.authenticateWithBiometric();
    if (success) {
      widget.onUnlocked();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: SafeArea(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: _accentColor))
            : AnimatedBuilder(
                animation: _shakeAnimation,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(_shakeAnimation.value, 0),
                    child: child,
                  );
                },
                child: Column(
                  children: [
                    const Spacer(),
                    
                    // Lock Icon
                    Icon(
                      Icons.lock_rounded,
                      size: 64,
                      color: _accentColor,
                    ),
                    const SizedBox(height: 24),
                    
                    // Title
                    Text(
                      'ادخل رمز PIN',
                      style: GoogleFonts.cairo(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: _textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'أدخل الرمز المكون من 4 أرقام',
                      style: GoogleFonts.cairo(
                        fontSize: 14,
                        color: _textPrimary.withOpacity(0.6),
                      ),
                    ),
                    const SizedBox(height: 32),
                    
                    // PIN Dots - fill from right to left for RTL
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(4, (index) {
                        // Reverse index for RTL: show filled dots from right
                        final reverseIndex = 3 - index;
                        final isFilled = reverseIndex < _enteredPin.length;
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isFilled
                                ? (_showError ? Colors.red : _accentColor)
                                : Colors.transparent,
                            border: Border.all(
                              color: _showError
                                  ? Colors.red
                                  : (_isDark ? Colors.white30 : Colors.black26),
                              width: 2,
                            ),
                          ),
                        );
                      }),
                    ),
                    
                    // Error Message
                    if (_showError)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          _errorMessage,
                          style: GoogleFonts.cairo(
                            color: Colors.red,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    
                    const Spacer(),
                    
                    // Keypad
                    _buildKeypad(),
                    
                    // Biometric Button
                    if (_biometricAvailable && _biometricService.isBiometricEnabled)
                      Padding(
                        padding: const EdgeInsets.only(top: 16, bottom: 32),
                        child: TextButton.icon(
                          onPressed: _authenticateWithBiometric,
                          icon: const Icon(Icons.fingerprint, size: 28),
                          label: Text(
                            'استخدم البصمة',
                            style: GoogleFonts.cairo(fontSize: 16),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: _accentColor,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 48),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildKeypad() {
    const keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'back'],
    ];

    // Wrap with LTR directionality to show numbers correctly (1,2,3 not 3,2,1)
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          children: keys.map((row) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: row.map((key) {
                if (key.isEmpty) {
                  return const SizedBox(width: 60, height: 60);
                }
                
                if (key == 'back') {
                  return _buildKeyButton(
                    child: Icon(Icons.backspace_outlined, color: _textPrimary),
                    onPressed: _onBackspace,
                  );
                }
                
                return _buildKeyButton(
                  child: Text(
                    key,
                    style: GoogleFonts.cairo(
                      fontSize: 24,
                      fontWeight: FontWeight.w500,
                      color: _textPrimary,
                    ),
                  ),
                  onPressed: () => _onKeyPressed(key),
                );
              }).toList(),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildKeyButton({required Widget child, required VoidCallback onPressed}) {
    return Container(
      margin: const EdgeInsets.all(6),
      child: Material(
        color: _cardColor,
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(30),
          child: Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}

