import 'package:flutter/material.dart';

class GradCAMOverlay extends StatelessWidget {
  const GradCAMOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    // This would display the actual GradCAM heatmap
    // For now, showing a placeholder gradient
    return Positioned.fill(
      child: Container(
        margin: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.2),
            radius: 0.6,
            colors: [
              Colors.red.withOpacity(0.6),
              Colors.orange.withOpacity(0.4),
              Colors.yellow.withOpacity(0.2),
              Colors.transparent,
            ],
            stops: const [0.0, 0.3, 0.6, 1.0],
          ),
        ),
      ),
    );
  }
}
