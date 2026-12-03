import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../diagnosis/bloc/diagnosis_bloc.dart';
import '../../diagnosis/screens/camera_screen.dart';
import '../../../core/services/app_config_service.dart';
import '../../../core/repositories/diagnosis_repository.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/models/diagnosis.dart';
import 'package:intl/intl.dart';
import '../../vision/widgets/vision_entry_card.dart';

/// Personal Home Screen - Same quality as Doctor Mode, no patient management
/// الشاشة الرئيسية للوضع الشخصي - نفس جودة وضع الطبيب بدون إدارة المرضى
class PersonalHomeScreen extends StatefulWidget {
  const PersonalHomeScreen({super.key});

  @override
  State<PersonalHomeScreen> createState() => _PersonalHomeScreenState();
}

class _PersonalHomeScreenState extends State<PersonalHomeScreen> {
  int _currentIndex = 0;
  final DiagnosisRepository _repository = DiagnosisRepository();
  List<Diagnosis> _diagnoses = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final userId = AuthService().currentUserId ?? 'personal_user';
      debugPrint('📊 [PERSONAL DEBUG] ========================');
      debugPrint('📊 [PERSONAL DEBUG] Loading personal diagnoses');
      debugPrint('📊 [PERSONAL DEBUG] userId: $userId');
      debugPrint('📊 [PERSONAL DEBUG] isPersonalMode: ${AppConfigService.instance.isPersonalMode}');
      
      // Filter by personal mode to ensure data isolation
      final results = await _repository.getDiagnosesByUserId(userId, appMode: 'personal');
      
      debugPrint('📊 [PERSONAL DEBUG] Loaded ${results.length} diagnoses');
      for (var d in results) {
        debugPrint('📊 [PERSONAL DEBUG] - ${d.prediction} (appMode=${d.appMode})');
      }
      
      setState(() {
        _diagnoses = results;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('📊 [PERSONAL DEBUG] Error: $e');
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => DiagnosisBloc()..add(InitializeDiagnosis()),
      child: Scaffold(
        backgroundColor: const Color(0xFF0D1117),
        appBar: _buildAppBar(),
        body: _buildBody(),
        bottomNavigationBar: _buildBottomNav(),
        floatingActionButton: _currentIndex == 0 ? _buildScanFab() : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF161B22),
      elevation: 0,
      title: const Row(
        children: [
          Icon(Icons.remove_red_eye_rounded, color: Color(0xFF00D9FF)),
          SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الماسح الطبي للعين',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              Text(
                'Personal Mode',
                style: TextStyle(fontSize: 11, color: Color(0xFF8B949E)),
              ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.settings_rounded, color: Color(0xFF8B949E)),
          onPressed: _showSettings,
        ),
      ],
    );
  }

  Widget _buildBody() {
    switch (_currentIndex) {
      case 0:
        return _buildHomeTab();
      case 1:
        return _buildHistoryTab();
      default:
        return _buildHomeTab();
    }
  }

  Widget _buildHomeTab() {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Welcome Card
              _buildWelcomeCard(state),
              const SizedBox(height: 16),

              // Vision tab — قياس النظر
              const VisionEntryCard(),
              const SizedBox(height: 24),
              
              // Quick Stats
              _buildStatsRow(),
              const SizedBox(height: 24),
              
              // Recent Results
              _buildRecentResults(),
              
              const SizedBox(height: 80), // Space for FAB
            ],
          ),
        );
      },
    );
  }

  Widget _buildWelcomeCard(DiagnosisState state) {
    final isReady = state is DiagnosisReady;
    
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1A237E), Color(0xFF303F9F)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isReady ? Colors.green : Colors.orange,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isReady ? 'جاهز للفحص' : 'جاري التحميل...',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'مرحباً بك',
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const Text(
            'فحص العين بالذكاء الاصطناعي',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'اضغط على زر الكاميرا للبدء',
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    final total = _diagnoses.length;
    final lastResult = _diagnoses.isNotEmpty ? _diagnoses.first.predictionArabic : '--';
    final lastColor = _diagnoses.isNotEmpty 
        ? (_diagnoses.first.isHealthy ? const Color(0xFF4CAF50) : const Color(0xFFFF5252))
        : const Color(0xFF8B949E);

    return Row(
      children: [
        Expanded(child: _buildStatCard('$total', 'فحوصات', Icons.assignment_rounded, const Color(0xFF00D9FF))),
        const SizedBox(width: 12),
        Expanded(child: _buildStatCard(lastResult, 'آخر نتيجة', Icons.check_circle_rounded, lastColor)),
      ],
    );
  }

  Widget _buildStatCard(String value, String label, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30363D)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF8B949E))),
        ],
      ),
    );
  }

  Widget _buildRecentResults() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    
    if (_diagnoses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF30363D)),
        ),
        child: const Column(
          children: [
            Icon(Icons.history_rounded, color: Color(0xFF30363D), size: 48),
            SizedBox(height: 12),
            Text('لا توجد فحوصات سابقة', style: TextStyle(color: Color(0xFF8B949E))),
          ],
        ),
      );
    }

    // Show top 3
    final recent = _diagnoses.take(3).toList();
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'آخر الفحوصات',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        const SizedBox(height: 12),
        ...recent.map((d) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF30363D)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: d.isHealthy ? Colors.green.withOpacity(0.2) : Colors.red.withOpacity(0.2),
              child: Icon(
                d.isHealthy ? Icons.check : Icons.warning_amber_rounded,
                color: d.isHealthy ? Colors.green : Colors.red,
              ),
            ),
            title: Text(d.predictionArabic, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Text(DateFormat('yyyy/MM/dd - HH:mm').format(d.timestamp), style: const TextStyle(color: Color(0xFF8B949E), fontSize: 12)),
            trailing: Text('${(d.confidence * 100).toStringAsFixed(0)}%', style: const TextStyle(color: Color(0xFF8B949E))),
          ),
        )).toList(),
      ],
    );
  }

  Widget _buildHistoryTab() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    
    if (_diagnoses.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history_rounded, color: Color(0xFF30363D), size: 64),
            SizedBox(height: 16),
            Text('سجل الفحوصات', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('لا توجد فحوصات سابقة', style: TextStyle(color: Color(0xFF8B949E))),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: _diagnoses.length,
      itemBuilder: (context, index) {
        final d = _diagnoses[index];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF30363D)),
          ),
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: d.isHealthy ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                d.isHealthy ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                color: d.isHealthy ? Colors.green : Colors.red,
              ),
            ),
            title: Text(d.predictionArabic, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(DateFormat('yyyy/MM/dd - HH:mm').format(d.timestamp), style: const TextStyle(color: Color(0xFF8B949E), fontSize: 12)),
                if (d.hemoglobin != null)
                  Text('Hb: ${d.hemoglobin} g/dL', style: const TextStyle(color: Color(0xFF8B949E), fontSize: 12)),
              ],
            ),
            trailing: const Icon(Icons.chevron_right, color: Color(0xFF8B949E)),
          ),
        );
      },
    );
  }

  Widget _buildBottomNav() {
    return BottomAppBar(
      color: const Color(0xFF161B22),
      shape: const CircularNotchedRectangle(),
      notchMargin: 8,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildNavItem(0, Icons.home_rounded, 'الرئيسية'),
          const SizedBox(width: 48), // Space for FAB
          _buildNavItem(1, Icons.history_rounded, 'السجل'),
        ],
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isActive = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: isActive ? const Color(0xFF00D9FF) : const Color(0xFF8B949E)),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 11, color: isActive ? const Color(0xFF00D9FF) : const Color(0xFF8B949E))),
          ],
        ),
      ),
    );
  }

  Widget _buildScanFab() {
    return BlocBuilder<DiagnosisBloc, DiagnosisState>(
      builder: (context, state) {
        final isReady = state is DiagnosisReady;
        return FloatingActionButton.large(
          onPressed: isReady ? () => _startScan(context) : null,
          backgroundColor: isReady ? const Color(0xFF00D9FF) : Colors.grey,
          child: const Icon(Icons.camera_alt_rounded, size: 36, color: Colors.white),
        );
      },
    );
  }

  void _startScan(BuildContext context) {
    // Use the same camera screen as doctor mode
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: context.read<DiagnosisBloc>(),
          child: const CameraScreen(),
        ),
      ),
    );
  }

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B22),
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
              title: const Text('تغيير الوضع', style: TextStyle(color: Colors.white)),
              subtitle: const Text('Switch to Doctor Mode', style: TextStyle(color: Color(0xFF8B949E))),
              onTap: () async {
                await AppConfigService.instance.resetModeSelection();
                if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/mode-selection', (route) => false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded, color: Color(0xFF8B949E)),
              title: const Text('حول التطبيق', style: TextStyle(color: Colors.white)),
              subtitle: const Text('Version 1.0.0', style: TextStyle(color: Color(0xFF8B949E))),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
