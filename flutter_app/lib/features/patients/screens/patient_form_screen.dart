import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/models/patient.dart';
import '../../../core/repositories/patient_repository.dart';
import '../../../core/services/auth_service.dart';

/// Patient Form Screen - Add or edit patient
class PatientFormScreen extends StatefulWidget {
  final Patient? patient; // null for new patient

  const PatientFormScreen({super.key, this.patient});

  @override
  State<PatientFormScreen> createState() => _PatientFormScreenState();
}

class _PatientFormScreenState extends State<PatientFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _patientRepository = PatientRepository();
  final _authService = AuthService();

  late TextEditingController _nameController;
  late TextEditingController _ageController;
  late TextEditingController _phoneController;
  late TextEditingController _notesController;
  
  String? _gender;
  int _skinTone = 3;
  bool _isLoading = false;

  bool get _isEditing => widget.patient != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.patient?.name ?? '');
    _ageController = TextEditingController(
      text: widget.patient?.age.toString() ?? '',
    );
    _phoneController = TextEditingController(text: widget.patient?.phone ?? '');
    _notesController = TextEditingController(text: widget.patient?.notes ?? '');
    _gender = widget.patient?.gender;
    _skinTone = widget.patient?.skinTone ?? 3;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    debugPrint('📝 [PATIENT] Save button pressed');
    
    if (!_formKey.currentState!.validate()) {
      debugPrint('📝 [PATIENT] Form validation failed');
      return;
    }
    
    debugPrint('📝 [PATIENT] Checking auth: userId=${_authService.currentUserId}');
    
    if (_authService.currentUserId == null) {
      debugPrint('📝 [PATIENT] ❌ No user logged in!');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('❌ يجب تسجيل الدخول لحفظ المرضى'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
      return;
    }

    setState(() => _isLoading = true);
    debugPrint('📝 [PATIENT] Saving patient: ${_nameController.text.trim()}');

    try {
      if (_isEditing) {
        final updated = widget.patient!.copyWith(
          name: _nameController.text.trim(),
          age: int.parse(_ageController.text),
          phone: _phoneController.text.trim().isEmpty ? null : _phoneController.text.trim(),
          gender: _gender,
          skinTone: _skinTone,
          notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
        );
        debugPrint('📝 [PATIENT] Updating existing patient: ${updated.id}');
        await _patientRepository.updatePatient(updated);
        debugPrint('📝 [PATIENT] ✓ Patient updated');
      } else {
        final patient = Patient(
          userId: _authService.currentUserId!,
          name: _nameController.text.trim(),
          age: int.parse(_ageController.text),
          phone: _phoneController.text.trim().isEmpty ? null : _phoneController.text.trim(),
          gender: _gender,
          skinTone: _skinTone,
          notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
        );
        debugPrint('📝 [PATIENT] Creating new patient: ${patient.name}');
        await _patientRepository.createPatient(patient);
        debugPrint('📝 [PATIENT] ✓ Patient created with ID: ${patient.id}');
      }

      if (mounted) {
        debugPrint('📝 [PATIENT] ✓ Navigating back');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      debugPrint('📝 [PATIENT] ❌ Error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161B22),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _isEditing ? 'تعديل بيانات المريض' : 'إضافة مريض جديد',
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            onPressed: _isLoading ? null : _save,
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00D9FF)),
                  )
                : const Text(
                    'حفظ',
                    style: TextStyle(
                      color: Color(0xFF00D9FF),
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Name
            _buildLabel('الاسم الكامل *'),
            _buildTextField(
              controller: _nameController,
              hint: 'أدخل اسم المريض',
              icon: Icons.person_outline,
              validator: (v) => v == null || v.isEmpty ? 'الاسم مطلوب' : null,
            ),
            
            const SizedBox(height: 20),
            
            // Age
            _buildLabel('العمر *'),
            _buildTextField(
              controller: _ageController,
              hint: 'العمر بالسنوات',
              icon: Icons.calendar_today_outlined,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) {
                if (v == null || v.isEmpty) return 'العمر مطلوب';
                final age = int.tryParse(v);
                if (age == null || age < 1 || age > 120) {
                  return 'العمر يجب أن يكون بين 1-120';
                }
                return null;
              },
            ),
            
            const SizedBox(height: 20),
            
            // Gender
            _buildLabel('الجنس'),
            Row(
              children: [
                _buildGenderButton('male', 'ذكر', Icons.male),
                const SizedBox(width: 12),
                _buildGenderButton('female', 'أنثى', Icons.female),
              ],
            ),
            
            const SizedBox(height: 20),
            
            // Phone
            _buildLabel('رقم الهاتف'),
            _buildTextField(
              controller: _phoneController,
              hint: 'رقم الهاتف (اختياري)',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
            ),
            
            const SizedBox(height: 20),
            
            // Skin tone
            _buildLabel('درجة لون البشرة'),
            _buildSkinTonePicker(),
            
            const SizedBox(height: 20),
            
            // Notes
            _buildLabel('ملاحظات'),
            _buildTextField(
              controller: _notesController,
              hint: 'ملاحظات إضافية (اختياري)',
              icon: Icons.notes_outlined,
              maxLines: 3,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      validator: validator,
      maxLines: maxLines,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.grey[500]),
        prefixIcon: Icon(icon, color: Colors.grey[500]),
        filled: true,
        fillColor: const Color(0xFF161B22),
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
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.red),
        ),
      ),
    );
  }

  Widget _buildGenderButton(String value, String label, IconData icon) {
    final isSelected = _gender == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _gender = value),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF00D9FF).withOpacity(0.2) : const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? const Color(0xFF00D9FF) : const Color(0xFF21262D),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: isSelected ? const Color(0xFF00D9FF) : Colors.grey),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF00D9FF) : Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkinTonePicker() {
    final colors = [
      const Color(0xFFFFDBC4),
      const Color(0xFFE5C298),
      const Color(0xFFC8A076),
      const Color(0xFFA67C52),
      const Color(0xFF8B5A2B),
      const Color(0xFF5C4033),
    ];

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: List.generate(6, (index) {
        final isSelected = _skinTone == index + 1;
        return GestureDetector(
          onTap: () => setState(() => _skinTone = index + 1),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors[index],
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? const Color(0xFF00D9FF) : Colors.transparent,
                width: 3,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: const Color(0xFF00D9FF).withOpacity(0.5),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            child: isSelected
                ? const Icon(Icons.check, color: Colors.white, size: 20)
                : null,
          ),
        );
      }),
    );
  }
}
