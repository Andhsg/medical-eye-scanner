import '../models/vision_models.dart';
import 'distance_service.dart';

/// Offline head-gesture answers for self-testing at 2 m without a helper
/// (ML Kit head pose + eye-open probability from the front camera).
///   • turn head right / left  → E points right / left
///   • tilt head up / down     → E points up / down
///   • close both eyes ~1.2 s  → "cannot see"
/// A short calibration learns the sign of yaw/pitch on this phone (front cameras
/// differ in mirroring), so the mapping is always physically correct.
class HeadGestureRecognizer {
  static const double yawTrigger = 17; // degrees
  static const double pitchTrigger = 12;
  static const double neutralBand = 8;
  static const int holdMs = 260;
  static const int eyesClosedMs = 1200;

  double yawSign = 1; // multiply raw yaw so that +ve = patient's right
  double pitchSign = 1; // multiply raw pitch so that +ve = up
  double _yaw0 = 0; // neutral offsets
  double _pitch0 = 0;

  bool _armed = true; // must return to neutral before the next answer
  EOrientation? _candidate;
  DateTime? _candidateSince;
  DateTime? _eyesClosedSince;

  /// Live values for the UI (after calibration signs).
  double yaw = 0;
  double pitch = 0;

  double get neutralYaw => _yaw0;
  double get neutralPitch => _pitch0;

  void setNeutral(DistanceReading r) {
    _yaw0 = r.yawDeg;
    _pitch0 = r.pitchDeg;
  }

  /// Calibration helpers: call while the patient holds the requested pose.
  void learnRight(DistanceReading r) {
    final d = r.yawDeg - _yaw0;
    if (d.abs() > 6) yawSign = d > 0 ? 1.0 : -1.0;
  }

  void learnUp(DistanceReading r) {
    final d = r.pitchDeg - _pitch0;
    if (d.abs() > 4) pitchSign = d > 0 ? 1.0 : -1.0;
  }

  /// Feed every reading. Returns an answer when a gesture is completed:
  /// an [EOrientation], or `null` wrapped in [GestureAnswer.cannotSee].
  GestureAnswer? feed(DistanceReading r) {
    if (!r.faceFound) {
      _candidate = null;
      _candidateSince = null;
      return null;
    }
    yaw = (r.yawDeg - _yaw0) * yawSign;
    pitch = (r.pitchDeg - _pitch0) * pitchSign;
    final now = DateTime.now();

    // eyes closed → cannot see
    final closed = (r.leftEyeOpen ?? 1) < 0.2 && (r.rightEyeOpen ?? 1) < 0.2;
    if (closed) {
      _eyesClosedSince ??= now;
      if (_armed && now.difference(_eyesClosedSince!).inMilliseconds >= eyesClosedMs) {
        _armed = false;
        _eyesClosedSince = null;
        return const GestureAnswer.cannotSee();
      }
    } else {
      _eyesClosedSince = null;
    }

    final neutral = yaw.abs() < neutralBand && pitch.abs() < neutralBand;
    if (neutral) {
      if (!closed) _armed = true;
      _candidate = null;
      _candidateSince = null;
      return null;
    }
    if (!_armed) return null;

    EOrientation? c;
    if (yaw.abs() >= pitch.abs() * 1.2) {
      if (yaw >= yawTrigger) c = EOrientation.right;
      if (yaw <= -yawTrigger) c = EOrientation.left;
    } else {
      if (pitch >= pitchTrigger) c = EOrientation.up;
      if (pitch <= -pitchTrigger) c = EOrientation.down;
    }
    if (c == null) {
      _candidate = null;
      _candidateSince = null;
      return null;
    }
    if (c != _candidate) {
      _candidate = c;
      _candidateSince = now;
      return null;
    }
    if (now.difference(_candidateSince!).inMilliseconds >= holdMs) {
      _armed = false;
      _candidate = null;
      _candidateSince = null;
      return GestureAnswer(c);
    }
    return null;
  }
}

class GestureAnswer {
  final EOrientation? orientation; // null = cannot see
  const GestureAnswer(this.orientation);
  const GestureAnswer.cannotSee() : orientation = null;
}
