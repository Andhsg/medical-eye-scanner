import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/biometric_service.dart';
import '../../../core/services/theme_service.dart';
import '../../auth/screens/setup_pin_screen.dart';

/// Security Settings Screen - Manage PIN and Biometric
/// شاشة إعدادات الأمان
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final BiometricService _biometricService = BiometricService();
  
  bool _isLoading = true;
  bool _lockEnabled = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  bool _pinSet = false;

  // Theme
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F5F5);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : Colors.black87;
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : Colors.grey.shade600;
  Color get _accentColor => const Color(0xFF58A6FF);
  Color get _borderColor => _isDark ? const Color(0xFF30363D) : Colors.grey.shade300;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    
    await _biometricService.init();
    _lockEnabled = _biometricService.isLockEnabled;
    _biometricEnabled = _biometricService.isBiometricEnabled;
    _biometricAvailable = await _biometricService.isBiometricAvailable();
    _pinSet = await _biometricService.isPinSet();
    
    setState(() => _isLoading = false);
  }

  Future<void> _setupPin() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const SetupPinScreen()),
    );
    
    if (result == true) {
      _loadSettings();
    }
  }

  Future<void> _removePin() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _cardColor,
        title: Text('إزالة رمز PIN', style: GoogleFonts.cairo(color: _textPrimary)),
        content: Text(
          'هل أنت متأكد من إزالة رمز PIN؟ سيتم إلغاء قفل التطبيق.',
          style: GoogleFonts.cairo(color: _textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('إلغاء', style: GoogleFonts.cairo(color: _textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('إزالة', style: GoogleFonts.cairo(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _biometricService.removePin();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('تم إزالة رمز PIN'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      _loadSettings();
    }
  }

  Future<void> _toggleBiometric(bool value) async {
    await _biometricService.setBiometricEnabled(value);
    setState(() => _biometricEnabled = value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios, color: _textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'إعدادات الأمان',
          style: GoogleFonts.cairo(
            fontWeight: FontWeight.bold,
            color: _textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: _accentColor))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Header Info
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [_accentColor, _accentColor.withOpacity(0.7)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.security_rounded, size: 48, color: Colors.white),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'حماية التطبيق',
                              style: GoogleFonts.cairo(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'أضف طبقة حماية إضافية لبياناتك الطبية',
                              style: GoogleFonts.cairo(
                                fontSize: 12,
                                color: Colors.white.withOpacity(0.9),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                
                const SizedBox(height: 24),
                
                // PIN Section
                Text(
                  'رمز PIN',
                  style: GoogleFonts.cairo(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                
                Container(
                  decoration: BoxDecoration(
                    color: _cardColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _borderColor),
                  ),
                  child: Column(
                    children: [
                      _buildSettingTile(
                        icon: Icons.lock_outline,
                        title: _pinSet ? 'رمز PIN مُفعّل' : 'إعداد رمز PIN',
                        subtitle: _pinSet
                            ? 'التطبيق محمي برمز PIN'
                            : 'أضف رمز PIN لحماية التطبيق',
                        trailing: _pinSet
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.green.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'مُفعّل',
                                      style: GoogleFonts.cairo(
                                        color: Colors.green,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(Icons.arrow_forward_ios, color: _textSecondary, size: 16),
                                ],
                              )
                            : Icon(Icons.arrow_forward_ios, color: _textSecondary, size: 16),
                        onTap: _pinSet ? null : _setupPin,
                      ),
                      
                      if (_pinSet) ...[
                        Divider(height: 1, color: _borderColor),
                        _buildSettingTile(
                          icon: Icons.delete_outline,
                          title: 'إزالة رمز PIN',
                          subtitle: 'إلغاء حماية التطبيق',
                          trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.red),
                          titleColor: Colors.red,
                          onTap: _removePin,
                        ),
                      ],
                    ],
                  ),
                ),
                
                const SizedBox(height: 24),
                
                // Biometric Section
                if (_biometricAvailable && _pinSet) ...[
                  Text(
                    'البصمة',
                    style: GoogleFonts.cairo(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: _textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  
                  Container(
                    decoration: BoxDecoration(
                      color: _cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _borderColor),
                    ),
                    child: _buildSettingTile(
                      icon: Icons.fingerprint,
                      title: 'فتح بالبصمة',
                      subtitle: 'استخدم بصمتك بدلاً من رمز PIN',
                      trailing: Switch(
                        value: _biometricEnabled,
                        onChanged: _toggleBiometric,
                        activeColor: _accentColor,
                      ),
                    ),
                  ),
                ],
                
                if (!_biometricAvailable && _pinSet)
                  Container(
                    margin: const EdgeInsets.only(top: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.orange.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, color: Colors.orange),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'البصمة غير متوفرة على هذا الجهاز',
                            style: GoogleFonts.cairo(color: Colors.orange),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget trailing,
    VoidCallback? onTap,
    Color? titleColor,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: titleColor ?? _accentColor, size: 28),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.cairo(
                        fontWeight: FontWeight.w600,
                        color: titleColor ?? _textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.cairo(
                        fontSize: 12,
                        color: _textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
