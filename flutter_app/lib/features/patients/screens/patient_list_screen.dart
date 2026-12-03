import 'package:flutter/material.dart';
import '../../../core/models/patient.dart';
import '../../../core/repositories/patient_repository.dart';
import '../../../core/repositories/diagnosis_repository.dart';
import '../../../core/services/auth_service.dart';
import 'patient_form_screen.dart';
import 'patient_detail_screen.dart';
import '../../../core/services/theme_service.dart';

/// Patient List Screen - Shows all patients for the current doctor
class PatientListScreen extends StatefulWidget {
  /// If true, selecting a patient pops with the patient instead of opening details
  final bool selectionMode;
  
  const PatientListScreen({super.key, this.selectionMode = false});

  @override
  State<PatientListScreen> createState() => _PatientListScreenState();
}

class _PatientListScreenState extends State<PatientListScreen> {
  final _patientRepository = PatientRepository();
  final _diagnosisRepository = DiagnosisRepository();
  final _authService = AuthService();
  final _searchController = TextEditingController();
  
  List<Patient> _patients = [];
  Map<String, int> _diagnosisCounts = {};
  bool _isLoading = true;
  String? _searchQuery;

  // Theme helpers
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
    _loadPatients();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPatients() async {
    if (_authService.currentUserId == null) return;

    setState(() => _isLoading = true);

    try {
      List<Patient> patients;
      if (_searchQuery != null && _searchQuery!.isNotEmpty) {
        patients = await _patientRepository.searchPatients(
          _authService.currentUserId!,
          _searchQuery!,
        );
      } else {
        patients = await _patientRepository.getPatientsByUserId(
          _authService.currentUserId!,
        );
      }

      // Load diagnosis count for each patient
      final counts = <String, int>{};
      for (final patient in patients) {
        counts[patient.id] = await _diagnosisRepository.getDiagnosisCount(patient.id);
      }

      setState(() {
        _patients = patients;
        _diagnosisCounts = counts;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في تحميل المرضى: $e')),
        );
      }
    }
  }

  void _onSearch(String query) {
    setState(() => _searchQuery = query);
    _loadPatients();
  }

  Future<void> _addPatient() async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PatientFormScreen()),
    );
    if (result == true) {
      _loadPatients();
    }
  }

  Future<void> _openPatient(Patient patient) async {
    // Selection mode: return the patient immediately
    if (widget.selectionMode) {
      Navigator.of(context).pop(patient);
      return;
    }
    
    // Normal mode: open patient details
    final result = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PatientDetailScreen(patient: patient)),
    );
    if (result == true) {
      _loadPatients();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _cardColor,
        iconTheme: IconThemeData(color: _textPrimary),
        title: Text(
          'المرضى',
          style: TextStyle(color: _textPrimary, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: _textPrimary),
            onPressed: _loadPatients,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPatient,
        backgroundColor: _primaryColor,
        icon: Icon(Icons.person_add, color: _isDark ? Colors.black : Colors.white),
        label: Text('إضافة مريض', style: TextStyle(color: _isDark ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          // Search bar
          Container(
            padding: const EdgeInsets.all(16),
            color: _cardColor,
            child: TextField(
              controller: _searchController,
              onChanged: _onSearch,
              style: TextStyle(color: _textPrimary),
              decoration: InputDecoration(
                hintText: 'البحث عن مريض...',
                hintStyle: TextStyle(color: _textSecondary),
                prefixIcon: Icon(Icons.search, color: _textSecondary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, color: _textSecondary),
                        onPressed: () {
                          _searchController.clear();
                          _onSearch('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: _bgColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF21262D)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF21262D)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF00D9FF)),
                ),
              ),
            ),
          ),
          
          // Patient list
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF00D9FF)))
                : _patients.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _patients.length,
                        itemBuilder: (context, index) {
                          return _buildPatientCard(_patients[index]);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _searchQuery != null && _searchQuery!.isNotEmpty
                ? Icons.search_off
                : Icons.people_outline,
            size: 80,
            color: _textSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            _searchQuery != null && _searchQuery!.isNotEmpty
                ? 'لا توجد نتائج للبحث'
                : 'لا يوجد مرضى بعد',
            style: TextStyle(
              fontSize: 18,
              color: _textSecondary,
            ),
          ),
          if (_searchQuery == null || _searchQuery!.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'اضغط + لإضافة مريض جديد',
              style: TextStyle(
                fontSize: 14,
                color: _textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPatientCard(Patient patient) {
    final diagnosisCount = _diagnosisCounts[patient.id] ?? 0;
    
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderColor),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: _primaryColor.withOpacity(0.2),
          child: Text(
            patient.name.isNotEmpty ? patient.name[0].toUpperCase() : '?',
            style: TextStyle(
              color: _primaryColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(
          patient.name,
          style: TextStyle(
            color: _textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Row(
          children: [
            Icon(Icons.calendar_today, size: 12, color: _textSecondary),
            const SizedBox(width: 4),
            Text(
              '${patient.age} سنة',
              style: TextStyle(color: _textSecondary, fontSize: 12),
            ),
            const SizedBox(width: 12),
            Icon(Icons.medical_services, size: 12, color: _textSecondary),
            const SizedBox(width: 4),
            Text(
              '$diagnosisCount فحص',
              style: TextStyle(color: _textSecondary, fontSize: 12),
            ),
          ],
        ),
        trailing: Icon(Icons.chevron_right, color: _textSecondary),
        onTap: () => _openPatient(patient),
      ),
    );
  }
}
