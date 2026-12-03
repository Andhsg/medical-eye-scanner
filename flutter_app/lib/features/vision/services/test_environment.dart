import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:vision_native/vision_native.dart';

/// Puts the phone in "chart mode": maximum brightness + screen always on.
/// Restores everything on exit. يرفع السطوع تلقائياً ويمنع انطفاء الشاشة.
class VisionTestEnvironment {
  VisionTestEnvironment._();
  static int _users = 0;
  static bool brightnessApplied = false;

  static Future<void> enter() async {
    _users++;
    if (_users > 1) return;
    brightnessApplied = await VisionNative.setMaxBrightness();
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  static Future<void> exit() async {
    if (_users == 0) return;
    _users--;
    if (_users > 0) return;
    await VisionNative.resetBrightness();
    brightnessApplied = false;
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }
}
