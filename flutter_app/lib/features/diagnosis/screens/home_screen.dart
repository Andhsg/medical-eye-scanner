import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../bloc/diagnosis_bloc.dart';
import 'diagnosis_flow_screen.dart';
import '../../settings/screens/device_connection_screen.dart';
import '../../patients/screens/patient_list_screen.dart';
import '../../../core/services/app_config_service.dart';
import '../../../core/services/esp32_sensor_service.dart';
import '../../../core/services/theme_service.dart';
import '../../dashboard/screens/doctor_dashboard_screen.dart';
import '../../reports/screens/export_reports_screen.dart';
import '../../vision/widgets/vision_entry_card.dart';

/// Redesigned Home Screen - Professional and Organized
/// الشاشة الرئيسية المحسنة - احترافية ومنظمة
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isPersonalMode = false;
  
  // Sensor status tracking
  final ESP32SensorService _sensorService = ESP32SensorService();
  StreamSubscription<ESP32Status>? _sensorSubscription;
  bool _sensorsConnected = false;
  
  // User info for Personal Mode - empty by default for user to fill
  String _userName = '';
  int? _userAge;  // null until user enters
  String _userGender = '';  // empty until user selects
  int? _skinTone;  // null until user selects
  
  // Theme-aware color helpers
  bool get _isDark => ThemeService.instance.isDarkMode;
  Color get _bgColor => _isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FA);
  Color get _cardColor => _isDark ? const Color(0xFF161B22) : Colors.white;
  Color get _textPrimary => _isDark ? Colors.white : const Color(0xFF1A1A1A);
  Color get _textSecondary => _isDark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  Color get _borderColor => _isDark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);
  Color get _primaryColor => _isDark ? const Color(0xFF00D9FF) : const Color(0xFF1976D2);

  @override
  void initState() {
    super.initState();
    _checkMode();
    _listenToSensors();
  }
  
  @override
  void dispose() {
    _sensorSubscription?.cancel();
    super.dispose();
  }
  
  void _listenToSensors() {
    _sensorSubscription = _sensorService.statusStream.listen((status) {
      if (mounted) {
        setState(() {
          _sensorsConnected = status.isConnected;
        });
      }
    });
    // Also check current state
    setState(() {
      _sensorsConnected = _sensorService.isConnected;
    });
  }

  Future<void> _checkMode() async {
    if (AppConfigService.instance.isInitialized) {
      setState(() {
        _isPersonalMode = AppConfigService.instance.isPersonalMode;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              _buildHeader(),
              const SizedBox(height: 24),
              
              // Status Card
              _buildStatusCard(),
              const SizedBox(height: 20),
              
              // Mode-specific content
              if (_isPersonalMode)
                _buildUserInfoSection()
              else
                _buildSensorSection(),
              
              const SizedBox(height: 24),
              
              // Main Action Button
              _buildStartButton(),
              const SizedBox(height: 16),

              // Vision tab — قياس النظر
              const VisionEntryCard(),
              const SizedBox(height: 20),

              // Quick Actions
              _buildQuickActions(),
              
              const SizedBox(height: 16),
              
              // Footer
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        // Logo
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _isDark 
                  ? [const Color(0xFF00D9FF), const Color(0xFF0066FF)]
                  : [const Color(0xFF1976D2), const Color(0xFF1565C0)],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: _primaryColor.withOpacity(0.3),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(Icons.remove_red_eye_rounded, color: Colors.white, size: 28),
        ),
        const SizedBox(width: 14),
        
        // Title
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الماسح الطبي للعين',
                style: GoogleFonts.cairo(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: _textPrimary,
                ),
              ),
              Text(
                _isPersonalMode ? 'الوضع الشخصي' : 'وضع الطبيب',
                style: TextStyle(
                  fontSize: 12,
                  color: _isPersonalMode ? _primaryColor : const Color(0xFF4CAF50),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        
        // Theme Toggle
        IconButton(
          onPressed: () {
            ThemeService.instance.toggleTheme();
            setState(() {}); // Force rebuild to update icon
          },
          icon: Icon(
            ThemeService.instance.isDarkMode 
                ? Icons.light_mode_rounded 
                : Icons.dark_mode_rounded,
            color: const Color(0xFFFFD54F),
          ),
          tooltip: ThemeService.instance.isDarkMode ? 'الوضع الفاتح' : 'الوضع الداكن',
        ),
        
        // Settings & Mode Switch
        IconButton(
          onPressed: _showSettings,
          icon: const Icon(Icons.settings_rounded, color: Color(0xFF8B949E)),
        ),
      ],
    );
  }

  Widget _buildStatusCard() {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        final isReady = state is DiagnosisReady;
        // Use real-time sensor status from ESP32 service
        final sensorsReady = _sensorsConnected;
        
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isReady 
                  ? (_isDark 
                      ? [const Color(0xFF1A237E), const Color(0xFF303F9F)]
                      : [const Color(0xFF1976D2), const Color(0xFF42A5F5)])
                  : (_isDark 
                      ? [Colors.grey.shade800, Colors.grey.shade700]
                      : [Colors.grey.shade400, Colors.grey.shade300]),
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _borderColor.withOpacity(0.3)),
          ),
          child: Row(
            children: [
              // Status Icon
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: isReady ? Colors.green.withOpacity(0.2) : Colors.orange.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isReady ? Icons.check_circle_rounded : Icons.hourglass_empty_rounded,
                  color: isReady ? Colors.green : Colors.orange,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              
              // Status Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isReady ? 'النظام جاهز' : 'جاري التحميل...',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isReady 
                          ? (_isPersonalMode 
                              ? 'جاهز للفحص'  // Personal Mode - no sensors
                              : (sensorsReady ? 'المستشعرات متصلة' : 'الكاميرا فقط'))
                          : 'يرجى الانتظار',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withOpacity(0.7),
                      ),
                    ),
                  ],
                ),
              ),
              
              // AI Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: isReady ? Colors.green : Colors.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('AI', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUserInfoSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_rounded, color: Color(0xFF00D9FF), size: 20),
              const SizedBox(width: 8),
              Text(
                'معلوماتي',
                style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary),
              ),
              const Spacer(),
              TextButton(
                onPressed: _editUserInfo,
                child: const Text('تعديل', style: TextStyle(color: Color(0xFF00D9FF))),
              ),
            ],
          ),
          const Divider(color: Color(0xFF30363D)),
          const SizedBox(height: 8),
          
          // User info display - show placeholder if not set
          _buildInfoRow('الاسم', _userName.isEmpty ? 'اضغط تعديل لإدخال اسمك' : _userName),
          _buildInfoRow('العمر', _userAge == null ? 'غير محدد' : '$_userAge سنة'),
          _buildInfoRow('الجنس', _userGender.isEmpty ? 'غير محدد' : (_userGender == 'male' ? 'ذكر' : 'أنثى')),
          _buildInfoRow('درجة البشرة', _skinTone == null ? 'غير محدد' : '$_skinTone من 6'),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: const TextStyle(color: Color(0xFF8B949E), fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(color: _textPrimary, fontSize: 14)),
          ),
        ],
      ),
    );
  }

  Widget _buildSensorSection() {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        final isReady = state is DiagnosisReady;
        // Use real-time sensor status from ESP32 service
        final sensorsReady = _sensorsConnected;
        
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.bluetooth_rounded,
                    color: sensorsReady ? const Color(0xFF4CAF50) : const Color(0xFF8B949E),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'المستشعرات ESP32',
                    style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: _textPrimary),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: sensorsReady ? Colors.green.withOpacity(0.2) : Colors.red.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      sensorsReady ? 'متصل' : 'غير متصل',
                      style: TextStyle(
                        fontSize: 11,
                        color: sensorsReady ? Colors.green : Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(color: Color(0xFF30363D)),
              const SizedBox(height: 8),
              
              // Sensor data or connect button
              if (sensorsReady) ...[
                _buildSensorRow('Hemoglobin', '--', 'g/dL'),
                _buildSensorRow('Heart Rate', '--', 'bpm'),
                _buildSensorRow('SpO2', '--', '%'),
              ] else ...[
                Text(
                  'اتصل بجهاز ESP32 للحصول على بيانات مستشعرات إضافية',
                  style: TextStyle(color: _textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const DeviceConnectionScreen()),
                    ),
                    icon: const Icon(Icons.bluetooth_searching),
                    label: const Text('الاتصال بالمستشعر'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primaryColor,
                      side: BorderSide(color: _primaryColor),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSensorRow(String label, String value, String unit) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF8B949E), fontSize: 13)),
          const Spacer(),
          Text(value, style: TextStyle(color: _textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(width: 4),
          Text(unit, style: const TextStyle(color: Color(0xFF8B949E), fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildStartButton() {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        final isReady = state is DiagnosisReady;
        
        return Container(
          width: double.infinity,
          height: 60,
          decoration: BoxDecoration(
            gradient: isReady
                ? const LinearGradient(colors: [Color(0xFF00D9FF), Color(0xFF0066FF)])
                : LinearGradient(colors: [Colors.grey.shade700, Colors.grey.shade600]),
            borderRadius: BorderRadius.circular(16),
            boxShadow: isReady
                ? [BoxShadow(color: const Color(0xFF00D9FF).withOpacity(0.4), blurRadius: 16, offset: const Offset(0, 6))]
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isReady ? () => _startScan(context) : null,
              borderRadius: BorderRadius.circular(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isReady ? Icons.camera_alt_rounded : Icons.hourglass_empty_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    isReady ? 'بدء فحص جديد' : 'جاري التحميل...',
                    style: GoogleFonts.cairo(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickActions() {
    return Row(
      children: [
        if (!_isPersonalMode) ...[
          Expanded(child: _buildActionCard('المرضى', Icons.people_rounded, const Color(0xFF9C27B0), () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const PatientListScreen()));
          })),
          const SizedBox(width: 12),
          Expanded(child: _buildActionCard('الأجهزة', Icons.bluetooth_rounded, const Color(0xFF00BCD4), () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const DeviceConnectionScreen()));
          })),
          const SizedBox(width: 12),
        ],
        Expanded(child: _buildActionCard('الإحصائيات', Icons.analytics_rounded, const Color(0xFF4CAF50), () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const DoctorDashboardScreen()));
        })),
        if (!_isPersonalMode) ...[
          const SizedBox(width: 12),
          Expanded(child: _buildActionCard('تصدير', Icons.file_download_rounded, const Color(0xFFFF9800), () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ExportReportsScreen()));
          })),
        ],
      ],
    );
  }

  Widget _buildActionCard(String label, IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _borderColor),
        ),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(label, style: GoogleFonts.cairo(fontSize: 12, color: _textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter() {
    return Center(
      child: Text(
        'نسخة طبية v1.0 - للأغراض البحثية',
        style: TextStyle(color: _textSecondary.withOpacity(0.5), fontSize: 11),
      ),
    );
  }

  void _startScan(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: context.read<DiagnosisBloc>(),
          child: DiagnosisFlowScreen(
            skipSensorStep: _isPersonalMode,  // Skip sensor step in Personal Mode
          ),
        ),
      ),
    );
  }

  void _editUserInfo() {
    // Local copies of values for editing
    String tempName = _userName;
    int tempAge = _userAge ?? 30;
    String tempGender = _userGender.isEmpty ? 'male' : _userGender;
    int tempSkinTone = _skinTone ?? 3;
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFF30363D), borderRadius: BorderRadius.circular(2))),
              ),
              const SizedBox(height: 20),
              Text('تعديل المعلومات الشخصية', style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(height: 20),
              
              // Name
              TextField(
                controller: TextEditingController(text: tempName),
                onChanged: (v) => tempName = v,
                decoration: InputDecoration(
                  labelText: 'الاسم',
                  hintText: 'أدخل اسمك',
                  filled: true,
                  fillColor: const Color(0xFF0D1117),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 12),
              
              // Age and Gender
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: TextEditingController(text: tempAge.toString()),
                      onChanged: (v) => tempAge = int.tryParse(v) ?? tempAge,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'العمر',
                        filled: true,
                        fillColor: const Color(0xFF0D1117),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: tempGender,
                      onChanged: (v) => setModalState(() => tempGender = v!),
                      decoration: InputDecoration(
                        labelText: 'الجنس',
                        filled: true,
                        fillColor: const Color(0xFF0D1117),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      dropdownColor: _cardColor,
                      style: const TextStyle(color: Colors.white),
                      items: const [
                        DropdownMenuItem(value: 'male', child: Text('ذكر')),
                        DropdownMenuItem(value: 'female', child: Text('أنثى')),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              
              // Skin Tone
              Text('درجة البشرة: $tempSkinTone', style: const TextStyle(color: Colors.white)),
              Slider(
                value: tempSkinTone.toDouble(),
                min: 1,
                max: 6,
                divisions: 5,
                onChanged: (v) => setModalState(() => tempSkinTone = v.toInt()),
                activeColor: const Color(0xFF00D9FF),
              ),
              
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    // Save values to parent state
                    setState(() {
                      _userName = tempName;
                      _userAge = tempAge;
                      _userGender = tempGender;
                      _skinTone = tempSkinTone;
                    });
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00D9FF),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('حفظ', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFF30363D), borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            ListTile(
              leading: const Icon(Icons.swap_horiz_rounded, color: Color(0xFF00D9FF)),
              title: Text('تغيير الوضع', style: TextStyle(color: _textPrimary)),
              subtitle: Text(_isPersonalMode ? 'التبديل إلى وضع الطبيب' : 'التبديل إلى الوضع الشخصي', style: TextStyle(color: _textSecondary)),
              onTap: () async {
                await AppConfigService.instance.resetModeSelection();
                if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/mode-selection', (route) => false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.security_rounded, color: Color(0xFF4CAF50)),
              title: Text('إعدادات الأمان', style: TextStyle(color: _textPrimary)),
              subtitle: Text('رمز PIN والبصمة', style: TextStyle(color: _textSecondary)),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/security-settings');
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded, color: Color(0xFF8B949E)),
              title: Text('حول التطبيق', style: TextStyle(color: _textPrimary)),
              subtitle: Text('Medical Eye Scanner v1.0', style: TextStyle(color: _textSecondary)),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
