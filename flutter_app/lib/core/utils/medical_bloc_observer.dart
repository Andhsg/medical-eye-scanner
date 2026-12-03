import 'package:flutter_bloc/flutter_bloc.dart';
import 'medical_logger.dart';

/// Medical BLoC Observer
/// Logs all BLoC events and state transitions for debugging and validation
class MedicalBlocObserver extends BlocObserver {
  @override
  void onEvent(Bloc bloc, Object? event) {
    super.onEvent(bloc, event);
    MedicalLogger.blocEvent(
      bloc.runtimeType.toString(),
      event.runtimeType.toString(),
    );
  }

  @override
  void onTransition(Bloc bloc, Transition transition) {
    super.onTransition(bloc, transition);
    MedicalLogger.blocTransition(
      bloc.runtimeType.toString(),
      transition.currentState.runtimeType.toString(),
      transition.nextState.runtimeType.toString(),
    );
  }

  @override
  void onError(BlocBase bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    MedicalLogger.blocError(
      bloc.runtimeType.toString(),
      error.toString(),
    );
  }

  @override
  void onChange(BlocBase bloc, Change change) {
    super.onChange(bloc, change);
    // Skip for Blocs (already logged in onTransition)
    if (bloc is Bloc) return;
    
    // Log Cubit changes
    MedicalLogger.blocTransition(
      bloc.runtimeType.toString(),
      change.currentState.runtimeType.toString(),
      change.nextState.runtimeType.toString(),
    );
  }

  @override
  void onCreate(BlocBase bloc) {
    super.onCreate(bloc);
    MedicalLogger.info('BLoC created: ${bloc.runtimeType}');
  }

  @override
  void onClose(BlocBase bloc) {
    super.onClose(bloc);
    MedicalLogger.info('BLoC closed: ${bloc.runtimeType}');
  }
}
