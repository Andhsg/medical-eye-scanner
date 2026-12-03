# Medical Eye Scanner — الفاحص الذكي للعين

Smartphone eye-screening system (Shiraa 2026). It combines a Flutter mobile app, a hybrid vision + sensor deep-learning model, and an ESP32 sensor module.

## Structure

| Folder | Contents |
|---|---|
| `flutter_app/` | Flutter app (Android/Linux): diagnosis flow, vision tests, patients, reports |
| `Dev_Package/AI_Training/` | PyTorch training, evaluation, Grad-CAM explainability, ONNX export |
| `Dev_Package/Sensors/` | ESP32 firmware (PPG / spectral sensors, WiFi AP + WebSocket) |
| `Dev_Package/models/` | YOLO eye-region detector training metrics |
| `Dev_Package/result/` | Model audit reports and charts |

## Configuration (no secrets in the repo)

**AI server URL** is passed at build time:

```bash
cd flutter_app
flutter run --dart-define=AI_SERVER_URL=https://your-server/eye-api \
            --dart-define=AI_SERVER_FALLBACK_URL=http://your-backup/eye-api
```

**ESP32 WiFi credentials:** copy `Dev_Package/Sensors/src/secrets.example.h` to `secrets.h` and set your own values. `secrets.h` is git-ignored.

**Android SDK paths:** Flutter regenerates `android/local.properties` on first build.

## Model weights

Weight files (`*.onnx`, `*.pt`) are not stored in the repo because of their size. Put them back locally:

- `flutter_app/assets/models/model.onnx` (if bundled on-device)
- `Dev_Package/models/trained/vision_first_model.pt`
- `Dev_Package/models/pretrained/yolo11n.pt`
- `Dev_Package/models/trained/yolo_models/eye_region_detector/weights/best.pt`

## Disclaimer

A research/screening tool, not a certified medical device.
