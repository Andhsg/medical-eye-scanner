"""
Advanced Data Loading for Medical Eye Diagnosis
Provides PyTorch-compatible datasets with caching and augmentation
"""
import torch
from torch.utils.data import Dataset, DataLoader
import numpy as np
import pandas as pd
from pathlib import Path
from typing import Dict, List, Optional, Tuple, Callable
import cv2
from PIL import Image
import random
import sys

sys.path.insert(0, str(Path(__file__).parent.parent.parent))

from config.settings import get_config


class MedicalEyeDataset(Dataset):
    """
    PyTorch Dataset for medical eye diagnosis.
    Pairs eye images with sensor data.
    """
    
    def __init__(self,
                 image_dir: str,
                 sensor_data_path: str,
                 class_names: Tuple[str, ...] = ('anemia', 'jaundice', 'conjunctivitis', 'normal'),
                 image_size: Tuple[int, int] = (224, 224),
                 transform: Optional[Callable] = None,
                 is_training: bool = True):
        
        self.image_dir = Path(image_dir)
        self.class_names = class_names
        self.image_size = image_size
        self.transform = transform
        self.is_training = is_training
        
        # Load sensor data
        self.sensor_df = pd.read_csv(sensor_data_path)
        self._prepare_sensor_data()
        
        # Scan image directories
        self.samples = self._scan_images()
        
        print(f"Loaded {len(self.samples)} samples")
        print(f"Class distribution: {self._get_class_distribution()}")
    
    def _prepare_sensor_data(self):
        """Prepare sensor data lookup"""
        # Map labels to indices
        self.label_to_idx = {name: i for i, name in enumerate(self.class_names)}
        
        # Group sensor data by label
        self.sensor_by_label = {}
        for label in self.class_names:
            mask = self.sensor_df['label'] == label
            if mask.any():
                # Get numeric columns only
                numeric_cols = ['hemoglobin', 'R', 'G', 'B']
                available_cols = [c for c in numeric_cols if c in self.sensor_df.columns]
                self.sensor_by_label[label] = self.sensor_df.loc[mask, available_cols].values
            else:
                self.sensor_by_label[label] = None
    
    def _scan_images(self) -> List[Dict]:
        """Scan image directory for samples"""
        samples = []
        
        for class_name in self.class_names:
            class_dir = self.image_dir / class_name
            
            if not class_dir.exists():
                print(f"Warning: {class_dir} not found")
                continue
            
            for img_path in class_dir.glob('*'):
                if img_path.suffix.lower() in ['.jpg', '.jpeg', '.png', '.bmp']:
                    samples.append({
                        'image_path': str(img_path),
                        'label': class_name,
                        'label_idx': self.label_to_idx[class_name]
                    })
        
        return samples
    
    def _get_class_distribution(self) -> Dict[str, int]:
        """Get class distribution"""
        dist = {name: 0 for name in self.class_names}
        for sample in self.samples:
            dist[sample['label']] += 1
        return dist
    
    def _load_image(self, path: str) -> np.ndarray:
        """Load and preprocess image with calibration pipeline"""
        # Load with OpenCV (BGR)
        img = cv2.imread(path)
        if img is None:
            # Fallback: create blank image
            img = np.zeros((*self.image_size, 3), dtype=np.uint8)
        
        # Resize
        img = cv2.resize(img, self.image_size)
        
        # Convert BGR to RGB
        img = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
        
        # Apply calibration pipeline (SVD + Sclera + Illumination)
        try:
            from src.sensor.calibration_pipeline import ImageCalibrationPipeline
            calibrator = ImageCalibrationPipeline(
                enable_svd_correction=True,
                enable_sclera_calibration=True,
                enable_lighting_check=False  # Disable for training (no user alerts)
            )
            result = calibrator.process(img)
            img = result.image
        except Exception as e:
            # If calibration fails, continue with uncalibrated image
            pass
        
        return img
    
    def _get_sensor_sample(self, label: str) -> np.ndarray:
        """Get a random sensor reading for the given label"""
        sensor_data = self.sensor_by_label.get(label)
        
        if sensor_data is not None and len(sensor_data) > 0:
            idx = random.randint(0, len(sensor_data) - 1)
            values = sensor_data[idx].copy()
        else:
            # Generate synthetic sensor data if none available
            values = self._generate_synthetic_sensor(label)
        
        # Normalize
        normalized = self._normalize_sensor(values)
        return normalized.astype(np.float32)
    
    def _normalize_sensor(self, values: np.ndarray) -> np.ndarray:
        """Normalize sensor values"""
        # Assume format: [hemoglobin, R, G, B]
        normalized = values.copy()
        
        if len(normalized) >= 1:
            normalized[0] = normalized[0] / 20.0  # Hemoglobin: 0-20 g/dL
        if len(normalized) >= 4:
            normalized[1:4] = normalized[1:4] / 255.0  # RGB: 0-255
        
        return normalized
    
    def _generate_synthetic_sensor(self, label: str) -> np.ndarray:
        """Generate synthetic sensor data for a label"""
        if label == 'anemia':
            hb = random.gauss(9.0, 1.5)
            r, g, b = 200, 180, 180
        elif label == 'jaundice':
            hb = random.gauss(13.5, 1.5)
            r, g, b = 240, 220, 100
        elif label == 'conjunctivitis':
            hb = random.gauss(13.5, 1.5)
            r, g, b = 240, 100, 100
        else:  # normal
            hb = random.gauss(14.0, 1.2)
            r, g, b = 220, 160, 150
        
        return np.array([hb, r, g, b], dtype=np.float32)
    
    def __len__(self) -> int:
        return len(self.samples)
    
    def __getitem__(self, idx: int) -> Dict:
        sample = self.samples[idx]
        
        # Load image
        image = self._load_image(sample['image_path'])
        
        # Apply transforms
        if self.transform is not None:
            image = self.transform(image)
        else:
            # Default: normalize to [0, 1] and convert to tensor format
            image = image.astype(np.float32) / 255.0
            image = np.transpose(image, (2, 0, 1))  # HWC -> CHW
        
        # Get sensor data
        sensor = self._get_sensor_sample(sample['label'])
        
        # Pad sensor data if needed (for extended features)
        if len(sensor) < 7:
            sensor = np.pad(sensor, (0, 7 - len(sensor)), mode='constant')
        
        return {
            'image': torch.from_numpy(image) if isinstance(image, np.ndarray) else image,
            'sensor': torch.from_numpy(sensor),
            'label': torch.tensor(sample['label_idx'], dtype=torch.long),
            'path': sample['image_path']
        }


class MedicalDataModule:
    """
    Data module to create train/val/test dataloaders.
    Supports weighted sampling for class imbalance.
    """
    
    def __init__(self,
                 config=None,
                 batch_size: int = 32,
                 num_workers: int = 4,
                 use_weighted_sampling: bool = True):
        
        if config is None:
            config = get_config()
        
        self.data_config = config.data
        self.model_config = config.model
        self.batch_size = batch_size
        self.num_workers = num_workers
        self.use_weighted_sampling = use_weighted_sampling
        
        # Transforms
        self.train_transform = self._get_train_transforms()
        self.val_transform = self._get_val_transforms()
    
    def _get_train_transforms(self) -> Callable:
        """Get training augmentations"""
        try:
            import albumentations as A
            from albumentations.pytorch import ToTensorV2
            
            return A.Compose([
                A.Resize(*self.data_config.image_size),
                A.HorizontalFlip(p=0.5),
                A.VerticalFlip(p=0.2),
                A.Rotate(limit=15, p=0.5),
                A.RandomBrightnessContrast(
                    brightness_limit=0.2,
                    contrast_limit=0.2,
                    p=0.5
                ),
                A.HueSaturationValue(
                    hue_shift_limit=10,
                    sat_shift_limit=20,
                    val_shift_limit=15,
                    p=0.3
                ),
                A.GaussNoise(var_limit=(10, 50), p=0.2),
                A.Normalize(
                    mean=[0.485, 0.456, 0.406],
                    std=[0.229, 0.224, 0.225]
                ),
                ToTensorV2()
            ])
        except ImportError:
            # Fallback to simple transform
            return self._simple_transform
    
    def _get_val_transforms(self) -> Callable:
        """Get validation transforms (no augmentation)"""
        try:
            import albumentations as A
            from albumentations.pytorch import ToTensorV2
            
            return A.Compose([
                A.Resize(*self.data_config.image_size),
                A.Normalize(
                    mean=[0.485, 0.456, 0.406],
                    std=[0.229, 0.224, 0.225]
                ),
                ToTensorV2()
            ])
        except ImportError:
            return self._simple_transform
    
    def _simple_transform(self, image: np.ndarray) -> torch.Tensor:
        """Simple transform without albumentations"""
        image = cv2.resize(image, self.data_config.image_size)
        image = image.astype(np.float32) / 255.0
        
        # Normalize
        mean = np.array([0.485, 0.456, 0.406])
        std = np.array([0.229, 0.224, 0.225])
        image = (image - mean) / std
        
        # HWC -> CHW
        image = np.transpose(image, (2, 0, 1))
        return torch.from_numpy(image).float()
    
    def setup(self):
        """Create datasets"""
        sensor_path = str(self.data_config.sensor_data_path)
        
        # Training dataset
        self.train_dataset = MedicalEyeDataset(
            image_dir=str(self.data_config.train_dir),
            sensor_data_path=sensor_path,
            class_names=self.model_config.class_names,
            image_size=self.data_config.image_size,
            transform=self._apply_albumentations(self.train_transform),
            is_training=True
        )
        
        # Validation dataset
        self.val_dataset = MedicalEyeDataset(
            image_dir=str(self.data_config.val_dir),
            sensor_data_path=sensor_path,
            class_names=self.model_config.class_names,
            image_size=self.data_config.image_size,
            transform=self._apply_albumentations(self.val_transform),
            is_training=False
        )
        
        # Test dataset
        self.test_dataset = MedicalEyeDataset(
            image_dir=str(self.data_config.test_dir),
            sensor_data_path=sensor_path,
            class_names=self.model_config.class_names,
            image_size=self.data_config.image_size,
            transform=self._apply_albumentations(self.val_transform),
            is_training=False
        )
    
    def _apply_albumentations(self, transform) -> Optional[Callable]:
        """Wrapper for albumentations transforms"""
        if transform is None:
            return None
        
        try:
            import albumentations as A
            if isinstance(transform, A.Compose):
                def apply(image):
                    transformed = transform(image=image)
                    return transformed['image']
                return apply
        except ImportError:
            pass
        
        return transform
    
    def _compute_sample_weights(self) -> torch.Tensor:
        """
        Compute per-sample weights for balanced sampling.
        Samples from minority classes get higher weights.
        """
        # Get class distribution
        class_dist = self.train_dataset._get_class_distribution()
        n_samples = len(self.train_dataset)
        n_classes = len(class_dist)
        
        # Compute class weights (inverse frequency)
        class_weights = {}
        for cls_name, count in class_dist.items():
            if count > 0:
                # Weight = total_samples / (n_classes * class_count)
                class_weights[cls_name] = n_samples / (n_classes * count)
            else:
                class_weights[cls_name] = 0.0
        
        # Create per-sample weights
        sample_weights = []
        for sample in self.train_dataset.samples:
            label = sample['label']
            sample_weights.append(class_weights[label])
        
        # Print class weights for transparency
        print("\n=== CLASS BALANCING (WeightedRandomSampler) ===")
        for cls_name, weight in sorted(class_weights.items(), key=lambda x: -x[1]):
            count = class_dist[cls_name]
            print(f"  {cls_name:15s}: {count:5d} samples, weight={weight:.3f}")
        print("=" * 50)
        
        return torch.tensor(sample_weights, dtype=torch.float64)
    
    def train_dataloader(self) -> DataLoader:
        """Create training dataloader with optional weighted sampling"""
        
        if self.use_weighted_sampling:
            # Use WeightedRandomSampler for class-balanced training
            sample_weights = self._compute_sample_weights()
            from torch.utils.data import WeightedRandomSampler
            
            sampler = WeightedRandomSampler(
                weights=sample_weights,
                num_samples=len(self.train_dataset),
                replacement=True  # Allow oversampling of minority classes
            )
            
            return DataLoader(
                self.train_dataset,
                batch_size=self.batch_size,
                sampler=sampler,  # Use sampler instead of shuffle
                num_workers=self.num_workers,
                pin_memory=True,
                drop_last=True,
                persistent_workers=True if self.num_workers > 0 else False
            )
        else:
            # Standard shuffled dataloader
            return DataLoader(
                self.train_dataset,
                batch_size=self.batch_size,
                shuffle=True,
                num_workers=self.num_workers,
                pin_memory=True,
                drop_last=True
            )
    
    def val_dataloader(self) -> DataLoader:
        return DataLoader(
            self.val_dataset,
            batch_size=self.batch_size,
            shuffle=False,
            num_workers=self.num_workers,
            pin_memory=True
        )
    
    def test_dataloader(self) -> DataLoader:
        return DataLoader(
            self.test_dataset,
            batch_size=self.batch_size,
            shuffle=False,
            num_workers=self.num_workers,
            pin_memory=True
        )


def get_sample_batch():
    """Get a sample batch for testing"""
    config = get_config()
    
    # Create dummy data for testing
    batch_size = 4
    
    images = torch.randn(batch_size, 3, 224, 224)
    sensors = torch.randn(batch_size, 7)
    labels = torch.randint(0, 4, (batch_size,))
    
    return {
        'image': images,
        'sensor': sensors,
        'label': labels
    }
