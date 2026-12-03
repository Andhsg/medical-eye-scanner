"""
Central configuration for the Medical Eye Diagnosis training pipeline.

All paths are relative to the AI_Training folder (run scripts from there),
and can be overridden with environment variables so no machine-specific
paths are ever committed.
"""
from __future__ import annotations

import os
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import List, Optional, Tuple

PROJECT_ROOT = Path(__file__).resolve().parent.parent


def _p(env: str, default: str) -> Path:
    return Path(os.environ.get(env, PROJECT_ROOT / default))


@dataclass
class PathsConfig:
    data_dir: Path = field(default_factory=lambda: _p("EYE_DATA_DIR", "data"))
    trained_dir: Path = field(default_factory=lambda: _p("EYE_TRAINED_DIR", "models/trained"))
    checkpoints_dir: Path = field(default_factory=lambda: _p("EYE_CHECKPOINTS_DIR", "models/checkpoints"))
    results_dir: Path = field(default_factory=lambda: _p("EYE_RESULTS_DIR", "results"))

    def create(self) -> None:
        for p in (self.trained_dir, self.checkpoints_dir, self.results_dir):
            p.mkdir(parents=True, exist_ok=True)


@dataclass
class DataConfig:
    train_dir: Path = field(default_factory=lambda: _p("EYE_TRAIN_DIR", "data/processed/train"))
    val_dir: Path = field(default_factory=lambda: _p("EYE_VAL_DIR", "data/processed/val"))
    test_dir: Path = field(default_factory=lambda: _p("EYE_TEST_DIR", "data/processed/test"))
    sensor_data_path: Path = field(default_factory=lambda: _p("EYE_SENSOR_CSV", "data/sensor_data.csv"))
    image_size: Tuple[int, int] = (224, 224)


@dataclass
class ModelConfig:
    num_classes: int = 4
    class_names: Tuple[str, ...] = ("anemia", "jaundice", "conjunctivitis", "normal")
    # Vision branch
    vision_backbone: str = "efficientnet_v2_s"
    vision_pretrained: bool = True
    vision_output_dim: int = 512
    vision_freeze_layers: int = 0
    # Sensor branch: [hb, r, g, b, spo2, skin_tone, age]
    sensor_input_dim: int = 7
    sensor_hidden_dims: List[int] = field(default_factory=lambda: [64, 128, 256])
    # Fusion
    fusion_type: str = "cross_attention"  # or "concat"
    fusion_dim: int = 256
    num_attention_heads: int = 8
    dropout_rate: float = 0.3
    use_uncertainty: bool = True


@dataclass
class TrainingConfig:
    epochs: int = 30
    batch_size: int = 32
    learning_rate: float = 1e-4
    weight_decay: float = 0.01
    gradient_clip: float = 1.0
    scheduler_type: str = "cosine_warmup"  # or "one_cycle"
    class_weights: Optional[Tuple[float, ...]] = (1.5, 1.2, 1.0, 1.0)
    focal_gamma: float = 2.0
    label_smoothing: float = 0.1
    mixed_precision: bool = True
    early_stopping_patience: int = 7
    early_stopping_min_delta: float = 1e-4
    log_interval: int = 10


@dataclass
class Config:
    paths: PathsConfig = field(default_factory=PathsConfig)
    data: DataConfig = field(default_factory=DataConfig)
    model: ModelConfig = field(default_factory=ModelConfig)
    training: TrainingConfig = field(default_factory=TrainingConfig)

    def to_dict(self) -> dict:
        return asdict(self)


_CONFIG: Optional[Config] = None


def get_config() -> Config:
    """Return the shared configuration (created on first call)."""
    global _CONFIG
    if _CONFIG is None:
        _CONFIG = Config()
        _CONFIG.paths.create()
    return _CONFIG
