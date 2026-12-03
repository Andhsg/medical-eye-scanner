import 'package:flutter/material.dart';
import '../../../shared/theme/app_theme.dart';

class LightingIndicator extends StatelessWidget {
  final bool isGood;
  final double? luxLevel;

  const LightingIndicator({
    super.key,
    required this.isGood,
    this.luxLevel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: (isGood ? AppTheme.success : AppTheme.warning).withOpacity(0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (isGood ? AppTheme.success : AppTheme.warning).withOpacity(0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isGood ? Icons.wb_sunny : Icons.wb_sunny_outlined,
            color: isGood ? AppTheme.success : AppTheme.warning,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            isGood ? 'Good Light' : 'Low Light',
            style: TextStyle(
              color: isGood ? AppTheme.success : AppTheme.warning,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
