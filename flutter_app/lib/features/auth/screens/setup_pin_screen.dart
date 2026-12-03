import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/biometric_service.dart';
import '../../../core/services/theme_service.dart';

/// Setup PIN Screen - Create new PIN
/// شاشة إعداد PIN
class SetupPinScreen extends StatefulWidget {
  const SetupPinScreen({super.key});

  @override
  State<SetupPinScreen> createState() => _SetupPinScreenState();
}

class _SetupPinScreenState extends State<SetupPinScreen> {
  final BiometricService _biometricService = BiometricService();
  final List<String> _enteredPin = [];
  final List<String> _confirmPin = [];
  bool _isConfirmStep = false;
  bool _showError = false;
  String _errorMessage = '';
  bool _biometricAvailable = false;
  bool _enableBiometric = true;

  // Theme
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F5F5);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : Colors.black87;
  Color get _accentColor => const Color(0xFF58A6FF);

  @override
  void initState() {
    super.initState();
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    await _biometricService.init();
    _biometricAvailable = await _biometricService.isBiometricAvailable();
    setState(() {});
  }

  void _onKeyPressed(String key) {
    HapticFeedback.lightImpact();
    
    final currentList = _isConfirmStep ? _confirmPin : _enteredPin;
    
    if (currentList.length < 4) {
      setState(() {
        currentList.add(key);
        _showError = false;
      });

      if (currentList.length == 4) {
        if (_isConfirmStep) {
          _verifyAndSave();
        } else {
          setState(() => _isConfirmStep = true);
        }
      }
    }
  }

  void _onBackspace() {
    HapticFeedback.lightImpact();
    final currentList = _isConfirmStep ? _confirmPin : _enteredPin;
    if (currentList.isNotEmpty) {
      setState(() {
        currentList.removeLast();
        _showError = false;
      });
    }
  }

  Future<void> _verifyAndSave() async {
    final pin = _enteredPin.join();
    final confirm = _confirmPin.join();

    if (pin == confirm) {
      await _biometricService.setPin(pin);
      await _biometricService.setLockEnabled(true);
      
      if (_enableBiometric && _biometricAvailable) {
        await _biometricService.setBiometricEnabled(true);
      }
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('✓ تم إعداد رمز PIN بنجاح'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
        Navigator.pop(context, true);
      }
    } else {
      setState(() {
        _confirmPin.clear();
        _showError = true;
        _errorMessage = 'الرمز غير متطابق، حاول مرة أخرى';
      });
    }
  }

  void _reset() {
    setState(() {
      _enteredPin.clear();
      _confirmPin.clear();
      _isConfirmStep = false;
      _showError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentList = _isConfirmStep ? _confirmPin : _enteredPin;
    
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.close, color: _textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'إعداد رمز PIN',
          style: GoogleFonts.cairo(
            fontWeight: FontWeight.bold,
            color: _textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            
            // Icon
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _accentColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _isConfirmStep ? Icons.check_circle_outline : Icons.lock_outline,
                size: 48,
                color: _accentColor,
              ),
            ),
            const SizedBox(height: 24),
            
            // Title
            Text(
              _isConfirmStep ? 'تأكيد رمز PIN' : 'أدخل رمز PIN جديد',
              style: GoogleFonts.cairo(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: _textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _isConfirmStep
                  ? 'أعد إدخال الرمز للتأكيد'
                  : 'اختر رمز مكون من 4 أرقام',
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
                final isFilled = reverseIndex < currentList.length;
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
                  style: GoogleFonts.cairo(color: Colors.red, fontSize: 14),
                ),
              ),
            
            // Reset button in confirm step
            if (_isConfirmStep)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TextButton(
                  onPressed: _reset,
                  child: Text(
                    'إعادة البدء',
                    style: GoogleFonts.cairo(color: _accentColor),
                  ),
                ),
              ),
            
            const Spacer(),
            
            // Biometric Option
            if (_biometricAvailable && !_isConfirmStep)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _isDark ? Colors.white12 : Colors.black12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.fingerprint, color: _accentColor, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'تفعيل البصمة',
                            style: GoogleFonts.cairo(
                              fontWeight: FontWeight.bold,
                              color: _textPrimary,
                            ),
                          ),
                          Text(
                            'استخدم البصمة بدلاً من PIN',
                            style: GoogleFonts.cairo(
                              fontSize: 12,
                              color: _textPrimary.withOpacity(0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _enableBiometric,
                      onChanged: (v) => setState(() => _enableBiometric = v),
                      activeColor: _accentColor,
                    ),
                  ],
                ),
              ),
            
            const SizedBox(height: 16),
            
            // Keypad
            _buildKeypad(),
            
            const SizedBox(height: 32),
          ],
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
                  return const SizedBox(width: 64, height: 64);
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
                      fontSize: 26,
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
