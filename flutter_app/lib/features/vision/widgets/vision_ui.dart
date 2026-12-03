import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/theme_service.dart';
import '../models/vision_models.dart';

/// Shared visual language for the vision tab — follows the app's light/dark theme
/// (ThemeService), with the same palette as the rest of the app.
class VColors {
  VColors._();
  static bool get dark => ThemeService.instance.isDarkMode;

  static Color get bg => dark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FA);
  static Color get card => dark ? const Color(0xFF161B22) : Colors.white;
  static Color get cardHi => dark ? const Color(0xFF1C2330) : const Color(0xFFEEF2F7);
  static Color get border => dark ? const Color(0xFF21262D) : const Color(0xFFE0E0E0);
  static Color get text => dark ? const Color(0xFFE6EDF3) : const Color(0xFF1A1A1A);
  static Color get muted => dark ? const Color(0xFF8B949E) : const Color(0xFF666666);
  static Color get cyan => dark ? const Color(0xFF00D9FF) : const Color(0xFF0277BD);
  static Color get blue => dark ? const Color(0xFF0066FF) : const Color(0xFF1565C0);
  static Color get green => dark ? const Color(0xFF39D353) : const Color(0xFF2E7D32);
  static Color get amber => dark ? const Color(0xFFD29922) : const Color(0xFFB7791F);
  static Color get orange => dark ? const Color(0xFFFF9800) : const Color(0xFFE65100);
  static Color get red => dark ? const Color(0xFFF85149) : const Color(0xFFC62828);
  static Color get purple => dark ? const Color(0xFFB04BD0) : const Color(0xFF7B1FA2);
  static LinearGradient get gradient => LinearGradient(colors: [
        dark ? const Color(0xFF00D9FF) : const Color(0xFF1976D2),
        dark ? const Color(0xFF0066FF) : const Color(0xFF0D47A1),
      ]);

  static Color severity(VisionSeverity s) {
    switch (s) {
      case VisionSeverity.normal:
        return green;
      case VisionSeverity.watch:
        return amber;
      case VisionSeverity.refer:
        return orange;
      case VisionSeverity.urgent:
        return red;
    }
  }
}

TextStyle vText(double size, {Color? color, FontWeight weight = FontWeight.w400, double? height}) =>
    GoogleFonts.cairo(fontSize: size, color: color ?? VColors.text, fontWeight: weight, height: height);

class VScaffold extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottom;
  const VScaffold({super.key, required this.title, required this.body, this.actions, this.bottom});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: VColors.bg,
        appBar: AppBar(
          backgroundColor: VColors.bg,
          elevation: 0,
          foregroundColor: VColors.text,
          title: Text(title, style: vText(18, weight: FontWeight.w700)),
          actions: actions,
        ),
        body: SafeArea(child: body),
        bottomNavigationBar: bottom == null ? null : SafeArea(child: bottom!),
      ),
    );
  }
}

class VCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;
  final Gradient? gradient;
  final VoidCallback? onTap;
  const VCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.borderColor, this.gradient, this.onTap});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? VColors.card : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor ?? VColors.border),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: box),
    );
  }
}

class VPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  const VPrimaryButton({super.key, required this.label, this.icon, this.onPressed, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onPressed : null,
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              gradient: VColors.gradient,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: VColors.cyan.withOpacity(0.25), blurRadius: 14, offset: const Offset(0, 5))],
            ),
            alignment: Alignment.center,
            child: busy
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, color: Colors.white), const SizedBox(width: 8)],
                      Text(label, style: vText(16, color: Colors.white, weight: FontWeight.w700)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class VSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;
  const VSecondaryButton({super.key, required this.label, this.icon, this.onPressed, this.color});

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? VColors.cyan;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon ?? Icons.arrow_back, size: 18, color: color),
      label: Text(label, style: vText(14, color: color, weight: FontWeight.w600)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: color.withOpacity(0.6)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

class VChip extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;
  const VChip(this.label, {super.key, this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? VColors.cyan;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(label, style: vText(12, color: color, weight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class VSectionTitle extends StatelessWidget {
  final String text;
  final String? sub;
  const VSectionTitle(this.text, {super.key, this.sub});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: vText(17, weight: FontWeight.w700)),
          if (sub != null) Text(sub!, style: vText(12.5, color: VColors.muted)),
        ],
      ),
    );
  }
}

class VInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const VInfoRow(this.label, this.value, {super.key, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: vText(13, color: VColors.muted))),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.left,
                style: vText(13.5, color: valueColor ?? VColors.text, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class VRecommendationTile extends StatelessWidget {
  final VisionRecommendation rec;
  const VRecommendationTile(this.rec, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = VColors.severity(rec.severity);
    IconData icon;
    switch (rec.severity) {
      case VisionSeverity.normal:
        icon = Icons.check_circle_rounded;
        break;
      case VisionSeverity.watch:
        icon = Icons.info_rounded;
        break;
      case VisionSeverity.refer:
        icon = Icons.local_hospital_rounded;
        break;
      case VisionSeverity.urgent:
        icon = Icons.warning_rounded;
        break;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rec.title, style: vText(14.5, weight: FontWeight.w700, color: c)),
                const SizedBox(height: 4),
                Text(rec.detail, style: vText(13, color: VColors.text, height: 1.55)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class VDisclaimer extends StatelessWidget {
  final String? text;
  const VDisclaimer({super.key, this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, size: 16, color: VColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text ?? 'أداة فحص وفرز (Screening) لا تُعد تشخيصاً طبياً ولا وصفة نظارة. راجع مختص العيون لتأكيد النتائج.',
              style: vText(11.5, color: VColors.muted, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> vConfirm(BuildContext context, String title, String body, {String ok = 'متابعة'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: VColors.card,
        title: Text(title, style: vText(17, weight: FontWeight.w700)),
        content: Text(body, style: vText(14, height: 1.6)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('إلغاء', style: vText(14, color: VColors.muted))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(ok, style: vText(14, color: VColors.cyan))),
        ],
      ),
    ),
  );
  return r ?? false;
}
