import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Spoken Arabic guidance using the phone's built-in text-to-speech engine
/// (works offline when the Arabic voice is installed — no website / no server).
/// إرشاد صوتي بالعربية من محرك النطق المدمج في الهاتف.
class VoiceGuide {
  VoiceGuide._();
  static final VoiceGuide instance = VoiceGuide._();
  static const _kEnabled = 'vision.voice_enabled';

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool enabled = true;
  bool arabicAvailable = true;
  String? _last;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> init() async {
    if (_ready) return;
    try {
      final p = await SharedPreferences.getInstance();
      enabled = p.getBool(_kEnabled) ?? true;
      dynamic ok = await _tts.isLanguageAvailable('ar-SA');
      if (ok != true) ok = await _tts.isLanguageAvailable('ar');
      arabicAvailable = ok == true;
      await _tts.setLanguage(arabicAvailable ? 'ar-SA' : 'en-US');
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      arabicAvailable = false;
    }
    _ready = true;
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kEnabled, v);
    if (!v) await stop();
  }

  /// Speaks [text]. Identical messages are not repeated within [minGap].
  Future<void> say(String text, {Duration minGap = const Duration(seconds: 4), bool interrupt = true}) async {
    if (!enabled) return;
    await init();
    if (!arabicAvailable) return;
    final now = DateTime.now();
    if (_last == text && now.difference(_lastAt) < minGap) return;
    _last = text;
    _lastAt = now;
    try {
      if (interrupt) await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
