import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'features/diagnosis/bloc/diagnosis_bloc.dart';
import 'features/lab/screens/diagnostic_lab_screen.dart';
import 'shared/theme/app_theme.dart';
import 'core/utils/medical_logger.dart';
import 'core/utils/medical_bloc_observer.dart';

/// Desktop Diagnostic Lab Entry Point
/// Run with: flutter run -d linux -t lib/main_lab.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  MedicalLogger.verbose = true;
  Bloc.observer = MedicalBlocObserver();

  debugPrint('');
  debugPrint(
      '╔══════════════════════════════════════════════════════════════╗');
  debugPrint(
      '║       DIAGNOSTIC LAB - DESKTOP TESTING INTERFACE             ║');
  debugPrint(
      '║                  Vision-First Model Validation               ║');
  debugPrint(
      '╠══════════════════════════════════════════════════════════════╣');
  debugPrint(
      '║  Timestamp: ${DateTime.now().toIso8601String()}               ║');
  debugPrint(
      '║  Platform:  ${Platform.operatingSystem}                       ║');
  debugPrint(
      '╚══════════════════════════════════════════════════════════════╝');
  debugPrint('');

  runApp(const DiagnosticLabApp());
}

class DiagnosticLabApp extends StatelessWidget {
  const DiagnosticLabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => DiagnosisBloc()),
      ],
      child: MaterialApp(
        title: 'Diagnostic Lab',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: const DiagnosticLabScreen(),
      ),
    );
  }
}
