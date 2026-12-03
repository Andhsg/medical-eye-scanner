import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vision_native/vision_native.dart';

/// One measurement from the front camera.
class DistanceReading {
  final double? distanceMm; // smoothed estimate, null when no face
  final bool faceFound;
  final double yawDeg;
  final double pitchDeg;
  final double? leftEyeOpen; // 0..1 (only when classification is enabled)
  final double? rightEyeOpen;
  final double luma; // 0..255 mean brightness of the camera frame (room lighting proxy)
  final bool usingLandmarks; // eyes found (accurate) vs face box fallback
  const DistanceReading({
    required this.distanceMm,
    required this.faceFound,
    required this.yawDeg,
    required this.luma,
    required this.usingLandmarks,
    this.pitchDeg = 0,
    this.leftEyeOpen,
    this.rightEyeOpen,
  });

  bool get lowLight => luma > 0 && luma < 55;
}

/// ═══════════════════════════════════════════════════════════════════════════
/// Automatic distance calibration with the front camera (WHOeyes-style ADC)
///
///   distance = f_px × IPD_mm / IPD_px × k
///   • f_px  : focal length in pixels = focal_mm / sensorWidth_mm × frameLongSide_px
///             (read from Camera2 characteristics; FOV fallback when unavailable)
///   • IPD   : inter-pupillary distance (63 mm adult average, or the user's own value)
///   • IPD_px: distance between the eye landmarks (ML Kit), corrected for head yaw
///   • k     : optional personal calibration factor (ruler at 40 cm)
/// ═══════════════════════════════════════════════════════════════════════════
class DistanceService {
  static const double defaultIpdMm = 63.0;
  static const double _fallbackHfovDeg = 68.0;
  static const _kIpd = 'vision.ipd_mm';
  static const _kFactor = 'vision.distance_factor';

  /// Enable eye-open probabilities (needed for head-gesture answers).
  final bool classification;
  DistanceService({this.classification = false});

  CameraController? _controller;
  CameraDescription? _camera;
  FaceDetector? _detector;
  final _out = StreamController<DistanceReading>.broadcast();
  Stream<DistanceReading> get readings => _out.stream;

  bool _busy = false;
  bool _running = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  double? _ema;
  double? _focalMm;
  double? _sensorWidthMm;
  int _missed = 0;

  double ipdMm = defaultIpdMm;
  double factor = 1.0;
  bool intrinsicsFromDevice = false;
  String? error;

  CameraController? get controller => _controller;
  bool get isRunning => _running;

  static Future<(double, double)> loadPersonal() async {
    final p = await SharedPreferences.getInstance();
    return (p.getDouble(_kIpd) ?? defaultIpdMm, p.getDouble(_kFactor) ?? 1.0);
  }

  static Future<void> savePersonal({double? ipdMm, double? factor}) async {
    final p = await SharedPreferences.getInstance();
    if (ipdMm != null) await p.setDouble(_kIpd, ipdMm);
    if (factor != null) await p.setDouble(_kFactor, factor);
  }

  static Future<void> resetPersonal() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kIpd);
    await p.remove(_kFactor);
  }

  /// Returns false when no front camera / permission denied.
  Future<bool> start() async {
    if (_running) return true;
    try {
      final personal = await loadPersonal();
      ipdMm = personal.$1;
      factor = personal.$2;

      final cams = await availableCameras();
      CameraDescription? front;
      for (final c in cams) {
        if (c.lensDirection == CameraLensDirection.front) {
          front = c;
          break;
        }
      }
      if (front == null) {
        error = 'لا توجد كاميرا أمامية';
        return false;
      }
      _camera = front;

      final intr = await VisionNative.getFrontCameraIntrinsics();
      _focalMm = (intr?['focalLengthMm'] as num?)?.toDouble();
      final sw = (intr?['sensorWidthMm'] as num?)?.toDouble();
      final sh = (intr?['sensorHeightMm'] as num?)?.toDouble();
      if (sw != null && sh != null) _sensorWidthMm = math.max(sw, sh);
      intrinsicsFromDevice = _focalMm != null && _sensorWidthMm != null && _focalMm! > 0 && _sensorWidthMm! > 0;

      _controller = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await _controller!.initialize();

      _detector = FaceDetector(
        options: FaceDetectorOptions(
          enableLandmarks: true,
          enableContours: false,
          enableClassification: classification,
          enableTracking: false,
          minFaceSize: 0.04,
          performanceMode: FaceDetectorMode.fast,
        ),
      );

      await _controller!.startImageStream(_onFrame);
      _running = true;
      return true;
    } catch (e) {
      error = 'تعذّر تشغيل الكاميرا: $e';
      await stop();
      return false;
    }
  }

  Future<void> stop() async {
    _running = false;
    try {
      if (_controller != null && _controller!.value.isStreamingImages) {
        await _controller!.stopImageStream();
      }
    } catch (_) {}
    try {
      await _controller?.dispose();
    } catch (_) {}
    _controller = null;
    try {
      await _detector?.close();
    } catch (_) {}
    _detector = null;
    _ema = null;
  }

  Future<void> dispose() async {
    await stop();
    await _out.close();
  }

  double _focalPx(int frameLongSide) {
    if (intrinsicsFromDevice) return _focalMm! / _sensorWidthMm! * frameLongSide;
    final half = _fallbackHfovDeg / 2 * math.pi / 180;
    return (frameLongSide / 2) / math.tan(half);
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || !_running || _detector == null) return;
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds < 140) return; // ~7 fps is enough
    _last = now;
    _busy = true;
    try {
      final nv21 = _toNv21(image);
      final luma = _meanLuma(image);
      final rotation =
          InputImageRotationValue.fromRawValue(_camera?.sensorOrientation ?? 270) ?? InputImageRotation.rotation270deg;
      final input = InputImage.fromBytes(
        bytes: nv21,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: image.width,
        ),
      );
      final faces = await _detector!.processImage(input);
      if (faces.isEmpty) {
        _missed++;
        if (_missed > 3) _ema = null;
        _emit(DistanceReading(distanceMm: _ema, faceFound: false, yawDeg: 0, luma: luma, usingLandmarks: false));
        return;
      }
      _missed = 0;
      faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height)
          .compareTo(a.boundingBox.width * a.boundingBox.height));
      final face = faces.first;
      final yaw = (face.headEulerAngleY ?? 0).clamp(-45.0, 45.0).toDouble();
      final pitch = (face.headEulerAngleX ?? 0).clamp(-45.0, 45.0).toDouble();
      final fPx = _focalPx(math.max(image.width, image.height));

      double? raw;
      var landmarks = false;
      final le = face.landmarks[FaceLandmarkType.leftEye]?.position;
      final re = face.landmarks[FaceLandmarkType.rightEye]?.position;
      if (le != null && re != null) {
        final dx = (le.x - re.x).toDouble();
        final dy = (le.y - re.y).toDouble();
        var ipdPx = math.sqrt(dx * dx + dy * dy);
        ipdPx = ipdPx / math.cos(yaw * math.pi / 180);
        if (ipdPx > 4) {
          raw = fPx * ipdMm / ipdPx * factor;
          landmarks = true;
        }
      }
      // Fallback: average adult face width ≈ 145 mm (less accurate).
      raw ??= fPx * 145.0 / face.boundingBox.width * factor;

      if (raw.isFinite && raw > 150 && raw < 6000) {
        _ema = _ema == null ? raw : (_ema! * 0.7 + raw * 0.3);
      }
      _emit(DistanceReading(
        distanceMm: _ema,
        faceFound: true,
        yawDeg: yaw,
        pitchDeg: pitch,
        leftEyeOpen: face.leftEyeOpenProbability,
        rightEyeOpen: face.rightEyeOpenProbability,
        luma: luma,
        usingLandmarks: landmarks,
      ));
    } catch (_) {
      // a single bad frame must never break the test
    } finally {
      _busy = false;
    }
  }

  void _emit(DistanceReading r) {
    if (!_out.isClosed) _out.add(r);
  }

  /// Average several readings (used by the ruler calibration).
  Future<double?> averageDistance({int samples = 15, Duration timeout = const Duration(seconds: 8)}) async {
    final values = <double>[];
    final c = Completer<double?>();
    late StreamSubscription<DistanceReading> sub;
    final timer = Timer(timeout, () {
      if (!c.isCompleted) c.complete(values.length >= 5 ? _median(values) : null);
    });
    sub = readings.listen((r) {
      if (r.faceFound && r.usingLandmarks && r.distanceMm != null) values.add(r.distanceMm!);
      if (values.length >= samples && !c.isCompleted) c.complete(_median(values));
    });
    final res = await c.future;
    timer.cancel();
    await sub.cancel();
    return res;
  }

  /// Raw (un-factored) distance — used to compute a new personal factor.
  double unfactored(double measured) => measured / factor;

  static double _median(List<double> v) {
    final s = List<double>.from(v)..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  static double _meanLuma(CameraImage image) {
    final y = image.planes.first.bytes;
    if (y.isEmpty) return 0;
    var sum = 0;
    var n = 0;
    for (var i = 0; i < y.length; i += 97) {
      sum += y[i];
      n++;
    }
    return n == 0 ? 0 : sum / n;
  }

  /// Converts YUV_420_888 (3 planes) to NV21 expected by ML Kit on Android.
  static Uint8List _toNv21(CameraImage image) {
    if (image.planes.length == 1) return image.planes.first.bytes; // already NV21
    final w = image.width;
    final h = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
    var idx = 0;
    final yRow = yPlane.bytesPerRow;
    for (var r = 0; r < h; r++) {
      final start = r * yRow;
      if (start + w <= yPlane.bytes.length) {
        out.setRange(idx, idx + w, yPlane.bytes, start);
      }
      idx += w;
    }
    final uRow = uPlane.bytesPerRow;
    final vRow = vPlane.bytesPerRow;
    final uPix = uPlane.bytesPerPixel ?? 1;
    final vPix = vPlane.bytesPerPixel ?? 1;
    final ub = uPlane.bytes;
    final vb = vPlane.bytes;
    for (var r = 0; r < h ~/ 2; r++) {
      for (var c = 0; c < w ~/ 2; c++) {
        final vi = r * vRow + c * vPix;
        final ui = r * uRow + c * uPix;
        out[idx++] = vi < vb.length ? vb[vi] : 128;
        out[idx++] = ui < ub.length ? ub[ui] : 128;
      }
    }
    return out;
  }
}
