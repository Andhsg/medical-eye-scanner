# Flutter Integration Map

## Backend ↔ Flutter Integration Points

### 1. AI Model Integration

```
Backend: models/trained/mobile/model_scripted_fp16.pt (49 MB)
         ↓
Flutter: assets/models/model_scripted_fp16.pt
         ↓
Service: lib/core/services/inference_service.dart
         ↓
Package: pytorch_lite (or onnxruntime_flutter)
```

### 2. Medical Explanations Integration

```
Backend: src/explainability/medical_explanations.py
         ↓
Flutter: lib/data/explanations/medical_explanations.dart
         ↓ (Mirrored data structure)
Widget:  lib/features/diagnosis/widgets/explanation_card.dart
```

### 3. Calibration Pipeline Integration

```
Backend: src/sensor/calibration_pipeline.py
         ├── ScleraCalibrator
         ├── LightingQualityChecker
         └── ImageCalibrationPipeline
         ↓
Flutter: lib/core/services/calibration_service.dart
         ├── ScleraCalibrationResult
         ├── LightingAlert
         └── CalibrationResult
```

### 4. Conflict Resolution Integration

```
Backend: src/models/hybrid_model.py (ConflictResolver)
         ↓
Flutter: lib/core/engines/medical_conflict_resolution_engine.dart
         ├── SafetyResult
         └── SafetyLevel enum
```

### 5. Longitudinal Tracking Integration

```
Backend: (Future) src/monitoring/temporal_analyzer.py
         ↓
Flutter: lib/core/engines/temporal_health_analyzer.dart
         ├── HealthRecord
         ├── TrendAnalysis
         └── HealthSummary
         ↓
Storage: SQLite (sqflite package)
```

---

## Data Flow Diagram

```
┌──────────────────────────────────────────────────────────────┐
│                        FLUTTER APP                           │
├──────────────────────────────────────────────────────────────┤
│                                                              │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────┐  │
│  │   Camera    │───▶│ LightingChecker │───▶│  Block if   │  │
│  │   Stream    │    │   (Isolate)     │    │    Poor     │  │
│  └─────────────┘    └─────────────────┘    └─────────────┘  │
│         │                                                    │
│         ▼                                                    │
│  ┌─────────────────────────────────────────────────────┐    │
│  │              CALIBRATION PIPELINE (Isolate)         │    │
│  │  ┌───────────┐  ┌───────────┐  ┌───────────────┐   │    │
│  │  │  Sclera   │─▶│    SVD    │─▶│ Illumination  │   │    │
│  │  │ Calibrator│  │ Correction│  │ Compensation  │   │    │
│  │  └───────────┘  └───────────┘  └───────────────┘   │    │
│  └─────────────────────────────────────────────────────┘    │
│         │                                                    │
│         ▼                                                    │
│  ┌─────────────────────────────────────────────────────┐    │
│  │            INFERENCE SERVICE (Isolate)              │    │
│  │  ┌───────────────────────────────────────────────┐  │    │
│  │  │  model_scripted_fp16.pt                       │  │    │
│  │  │  Input: [Image 224x224, Sensor 7 features]    │  │    │
│  │  │  Output: [Logits 4, Probabilities 4]          │  │    │
│  │  └───────────────────────────────────────────────┘  │    │
│  └─────────────────────────────────────────────────────┘    │
│         │                                                    │
│         ▼                                                    │
│  ┌───────────────────────┐                                   │
│  │ CONFLICT RESOLUTION   │ ◀── Safety Gate                  │
│  │ ENGINE                │                                   │
│  └───────────────────────┘                                   │
│         │                                                    │
│         ▼                                                    │
│  ┌───────────────────────────────────────────────────────┐  │
│  │                    RESULTS UI                          │  │
│  │  ┌─────────┐  ┌───────────────┐  ┌─────────────────┐  │  │
│  │  │ GradCAM │  │  Explanation  │  │ Recommendation  │  │  │
│  │  │ Overlay │  │  (AR/EN)      │  │    Action       │  │  │
│  │  └─────────┘  └───────────────┘  └─────────────────┘  │  │
│  └───────────────────────────────────────────────────────┘  │
│         │                                                    │
│         ▼                                                    │
│  ┌───────────────────────────────────────────────────────┐  │
│  │              TEMPORAL HEALTH ANALYZER                  │  │
│  │  ┌─────────┐  ┌───────────────┐  ┌─────────────────┐  │  │
│  │  │ Store   │  │ Trend Chart   │  │ Alert if        │  │  │
│  │  │ Record  │  │ Visualization │  │ Worsening       │  │  │
│  │  └─────────┘  └───────────────┘  └─────────────────┘  │  │
│  └───────────────────────────────────────────────────────┘  │
│                                                              │
└──────────────────────────────────────────────────────────────┘
```

---

## File Mapping Table

| Backend File | Flutter File | Purpose |
|--------------|--------------|---------|
| `hybrid_model.py` | `inference_service.dart` | Model inference |
| `calibration_pipeline.py` | `calibration_service.dart` | Image calibration |
| `medical_explanations.py` | `medical_explanations.dart` | Bilingual explanations |
| `fairness.py` | `fairness_monitor.dart` | Bias detection |
| `gradcam.py` | `inference_service.dart` | Heatmap generation |

---

## Sensor Data Interface

The model expects 7 sensor features:

| Index | Feature | Range | Source |
|-------|---------|-------|--------|
| 0 | Hemoglobin | 0-20 g/dL | External sensor |
| 1 | R | 0-255 | Camera RGB |
| 2 | G | 0-255 | Camera RGB |
| 3 | B | 0-255 | Camera RGB |
| 4 | Oxygen Saturation | 0-100% | Pulse oximeter |
| 5 | Skin Tone | 1-6 | User input (Fitzpatrick) |
| 6 | Age | 0-120 | User profile |

**Note:** If external sensors unavailable, RGB values extracted from sclera region can be used alone with default values for others.

---

## Performance Targets

| Metric | Target | Implementation |
|--------|--------|----------------|
| UI FPS | 60 FPS | All processing on Isolates |
| Inference | < 500ms | Float16 TorchScript |
| Calibration | < 100ms | Background Isolate |
| App Launch | < 2s | Lazy loading |
| Memory | < 200 MB | Efficient model loading |
