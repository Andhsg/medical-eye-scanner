import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../screens/vision_home_screen.dart';

/// Entry point placed on the home screens (doctor + personal).
/// بطاقة الدخول إلى تبويب قياس النظر.
class VisionEntryCard extends StatelessWidget {
  final String? patientName;
  const VisionEntryCard({super.key, this.patientName});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => VisionHomeScreen(patientName: patientName)),
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(colors: [Color(0xFF6A1B9A), Color(0xFF283593)]),
            boxShadow: [BoxShadow(color: const Color(0xFF6A1B9A).withOpacity(0.3), blurRadius: 12, offset: const Offset(0, 4))],
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.visibility_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('قياس النظر',
                        style: GoogleFonts.cairo(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
                    Text('حدة الإبصار · أرقام النظارة EyeQue · أمسلر · الاستجماتيزم',
                        style: GoogleFonts.cairo(fontSize: 12, color: Colors.white70)),
                  ],
                ),
              ),
              const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white70, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
