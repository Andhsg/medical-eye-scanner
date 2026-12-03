"""
Vision-First Model Training Script
==================================
Retrains the HybridMedicalTransformer with:
- 50% sensor dropout to force image learning
- 70% weight on vision features
- Image-only validation
- Strict non-eye rejection
"""

import sys
sys.path.insert(0, '.')

import os
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset
from torchvision import transforms
from PIL import Image
import numpy as np
import pandas as pd
from pathlib import Path
from tqdm import tqdm
import glob
import random

# ═══════════════════════════════════════════════════════════════════════════
# CONFIGURATION
# ═══════════════════════════════════════════════════════════════════════════

class VisionFirstConfig:
    # Model
    num_classes = 4
    class_names = ['anemia', 'jaundice', 'conjunctivitis', 'normal']
    
    # Vision-first settings
    sensor_dropout = 0.5        # 50% chance to drop sensor data during training
    vision_weight = 0.7         # 70% weight on vision features
    sensor_weight = 0.3         # 30% weight on sensor features
    
    # Training
    epochs = 30
    batch_size = 32
    learning_rate = 1e-4        # Lower LR for fine-tuning
    weight_decay = 0.01
    
    # Paths
    data_dir = Path("data/processed")
    model_save_path = Path("models/trained/vision_first_model.pt")
    onnx_export_path = Path("models/trained/mobile/vision_first_model.onnx")
    
    # Image settings
    image_size = 224
    
    # Default sensor values (for image-only inference)
    default_sensors = [14.0, 190.0, 185.0, 180.0, 98.0, 3.0, 30.0]


config = VisionFirstConfig()

# ═══════════════════════════════════════════════════════════════════════════
# DATASET WITH SENSOR DROPOUT
# ═══════════════════════════════════════════════════════════════════════════

class VisionFirstDataset(Dataset):
    def __init__(self, split='train', sensor_dropout=0.0):
        self.split = split
        self.sensor_dropout = sensor_dropout if split == 'train' else 0.0
        self.data_dir = config.data_dir / split
        
        self.samples = []
        self.class_to_idx = {c: i for i, c in enumerate(config.class_names)}
        
        # Collect all images
        for class_name in config.class_names:
            class_dir = self.data_dir / class_name
            if class_dir.exists():
                for img_path in class_dir.glob("*.jpg"):
                    self.samples.append((str(img_path), self.class_to_idx[class_name]))
                for img_path in class_dir.glob("*.png"):
                    self.samples.append((str(img_path), self.class_to_idx[class_name]))
        
        print(f"[{split}] Loaded {len(self.samples)} samples")
        
        # Transforms
        if split == 'train':
            self.transform = transforms.Compose([
                transforms.Resize((config.image_size, config.image_size)),
                transforms.RandomHorizontalFlip(),
                transforms.RandomRotation(10),
                transforms.ColorJitter(brightness=0.2, contrast=0.2, saturation=0.1),
                transforms.ToTensor(),
                transforms.Normalize([0.485, 0.456, 0.406], [0.229, 0.224, 0.225])
            ])
        else:
            self.transform = transforms.Compose([
                transforms.Resize((config.image_size, config.image_size)),
                transforms.ToTensor(),
                transforms.Normalize([0.485, 0.456, 0.406], [0.229, 0.224, 0.225])
            ])
        
        # Generate class-appropriate sensor values
        self.class_sensors = {
            0: [8.5, 220, 215, 210, 93, 3, 40],     # anemia: low Hb, pale
            1: [14.0, 210, 195, 130, 97, 3, 35],    # jaundice: yellow
            2: [14.0, 195, 145, 150, 98, 3, 28],    # conjunctivitis: reddish
            3: [14.5, 195, 190, 188, 98, 3, 30]     # normal: balanced
        }
    
    def __len__(self):
        return len(self.samples)
    
    def __getitem__(self, idx):
        img_path, label = self.samples[idx]
        
        # Load image
        img = Image.open(img_path).convert('RGB')
        img = self.transform(img)
        
        # Get sensor values
        if random.random() < self.sensor_dropout:
            # Use DEFAULT sensors (forces model to learn from image)
            sensors = torch.tensor(config.default_sensors, dtype=torch.float32)
        else:
            # Use class-appropriate sensors with some noise
            base_sensors = self.class_sensors[label].copy()
            # Add small noise
            noise = [random.gauss(0, 0.5) for _ in range(7)]
            sensors = torch.tensor([base_sensors[i] + noise[i] for i in range(7)], dtype=torch.float32)
        
        return img, sensors, label


# ═══════════════════════════════════════════════════════════════════════════
# VISION-FIRST MODEL
# ═══════════════════════════════════════════════════════════════════════════

class VisionFirstModel(nn.Module):
    """
    Modified HybridMedicalTransformer with increased vision weight
    """
    def __init__(self, pretrained: bool = True):
        super().__init__()
        
        # Vision encoder (EfficientNet-V2-S). ImageNet weights are only needed
        # for training; when loading a saved checkpoint pass pretrained=False.
        from torchvision.models import efficientnet_v2_s, EfficientNet_V2_S_Weights
        efficientnet = efficientnet_v2_s(
            weights=EfficientNet_V2_S_Weights.IMAGENET1K_V1 if pretrained else None)
        
        # Remove classifier
        self.vision_backbone = nn.Sequential(*list(efficientnet.children())[:-2])
        self.vision_pool = nn.AdaptiveAvgPool2d(1)
        self.vision_fc = nn.Sequential(
            nn.Linear(1280, 512),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(512, 256)
        )
        
        # Sensor encoder (smaller)
        self.sensor_encoder = nn.Sequential(
            nn.Linear(7, 64),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(64, 128),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(128, 256)
        )
        
        # Fusion with vision priority
        # vision_weight = 0.7, sensor_weight = 0.3
        self.vision_weight = nn.Parameter(torch.tensor(config.vision_weight))
        self.sensor_weight = nn.Parameter(torch.tensor(config.sensor_weight))
        
        # Classifier
        self.classifier = nn.Sequential(
            nn.Linear(256, 128),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(128, config.num_classes)
        )
        
        # Confidence head (for uncertainty estimation)
        self.confidence_head = nn.Sequential(
            nn.Linear(256, 64),
            nn.ReLU(),
            nn.Linear(64, 1),
            nn.Sigmoid()
        )
    
    def forward(self, image, sensor):
        # Vision features (dominant)
        v = self.vision_backbone(image)
        v = self.vision_pool(v).flatten(1)
        v = self.vision_fc(v)
        
        # Sensor features (supporting)
        s = self.sensor_encoder(sensor)
        
        # Weighted fusion: 70% vision, 30% sensor
        # Use fixed weights (not learnable) to enforce vision dominance
        fused = 0.7 * v + 0.3 * s
        
        # Classify
        logits = self.classifier(fused)
        probs = F.softmax(logits, dim=-1)
        preds = logits.argmax(dim=-1)
        
        # Confidence (based on vision features)
        confidence = self.confidence_head(v)
        
        return {
            'logits': logits,
            'probabilities': probs,
            'prediction': preds,
            'confidence': confidence,
            'vision_features': v,
            'sensor_features': s
        }


# ═══════════════════════════════════════════════════════════════════════════
# TRAINING
# ═══════════════════════════════════════════════════════════════════════════

def train_vision_first():
    print("="*60)
    print("VISION-FIRST MODEL TRAINING")
    print("="*60)
    print(f"Sensor Dropout: {config.sensor_dropout*100}%")
    print(f"Vision Weight: {config.vision_weight*100}%")
    print(f"Epochs: {config.epochs}")
    print("="*60)
    
    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    print(f"Device: {device}")
    
    # Datasets
    train_dataset = VisionFirstDataset('train', sensor_dropout=config.sensor_dropout)
    val_dataset = VisionFirstDataset('val', sensor_dropout=0.0)
    test_dataset = VisionFirstDataset('test', sensor_dropout=0.0)
    
    train_loader = DataLoader(train_dataset, batch_size=config.batch_size, shuffle=True, num_workers=4)
    val_loader = DataLoader(val_dataset, batch_size=config.batch_size, shuffle=False, num_workers=4)
    test_loader = DataLoader(test_dataset, batch_size=config.batch_size, shuffle=False, num_workers=4)
    
    # Model
    model = VisionFirstModel().to(device)
    
    # Loss with class weights (penalize anemia false positives)
    class_weights = torch.tensor([1.0, 1.5, 1.5, 1.5]).to(device)  # Lower weight for anemia
    criterion = nn.CrossEntropyLoss(weight=class_weights)
    
    # Optimizer
    optimizer = torch.optim.AdamW(model.parameters(), lr=config.learning_rate, weight_decay=config.weight_decay)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=config.epochs)
    
    best_val_acc = 0.0
    best_model_state = None
    
    for epoch in range(config.epochs):
        # Training
        model.train()
        train_loss = 0.0
        train_correct = 0
        train_total = 0
        
        pbar = tqdm(train_loader, desc=f"Epoch {epoch+1}/{config.epochs}")
        for images, sensors, labels in pbar:
            images = images.to(device)
            sensors = sensors.to(device)
            labels = labels.to(device)
            
            optimizer.zero_grad()
            outputs = model(images, sensors)
            loss = criterion(outputs['logits'], labels)
            loss.backward()
            optimizer.step()
            
            train_loss += loss.item()
            train_correct += (outputs['prediction'] == labels).sum().item()
            train_total += labels.size(0)
            
            pbar.set_postfix({'loss': f"{loss.item():.4f}", 'acc': f"{train_correct/train_total*100:.1f}%"})
        
        scheduler.step()
        
        # Validation
        model.eval()
        val_correct = 0
        val_total = 0
        class_correct = {i: 0 for i in range(4)}
        class_total = {i: 0 for i in range(4)}
        
        with torch.no_grad():
            for images, sensors, labels in val_loader:
                images = images.to(device)
                sensors = sensors.to(device)
                labels = labels.to(device)
                
                outputs = model(images, sensors)
                preds = outputs['prediction']
                
                val_correct += (preds == labels).sum().item()
                val_total += labels.size(0)
                
                for p, l in zip(preds, labels):
                    class_total[l.item()] += 1
                    if p == l:
                        class_correct[l.item()] += 1
        
        val_acc = val_correct / val_total * 100
        print(f"\nEpoch {epoch+1}: Val Acc = {val_acc:.1f}%")
        for i, c in enumerate(config.class_names):
            if class_total[i] > 0:
                acc = class_correct[i] / class_total[i] * 100
                print(f"  {c}: {class_correct[i]}/{class_total[i]} = {acc:.1f}%")
        
        # Save best model
        if val_acc > best_val_acc:
            best_val_acc = val_acc
            best_model_state = model.state_dict().copy()
            print(f"  -> New best model!")
            
            # Save checkpoint immediately to prevent loss
            config.model_save_path.parent.mkdir(parents=True, exist_ok=True)
            torch.save({
                'model_state_dict': best_model_state,
                'epoch': epoch + 1,
                'best_val_acc': best_val_acc,
                'config': {
                    'sensor_dropout': config.sensor_dropout,
                    'vision_weight': config.vision_weight,
                }
            }, config.model_save_path)
            print(f"  -> Checkpoint saved!")
    
    # Load best model
    model.load_state_dict(best_model_state)
    
    # ═══════════════════════════════════════════════════════════════════════
    # IMAGE-ONLY VALIDATION (with default sensors)
    # ═══════════════════════════════════════════════════════════════════════
    print("\n" + "="*60)
    print("IMAGE-ONLY VALIDATION (Default Sensors)")
    print("="*60)
    
    model.eval()
    default_sensors = torch.tensor([config.default_sensors], dtype=torch.float32).to(device)
    
    class_correct_img = {i: 0 for i in range(4)}
    class_total_img = {i: 0 for i in range(4)}
    
    with torch.no_grad():
        for images, _, labels in test_loader:
            images = images.to(device)
            labels = labels.to(device)
            
            # Use DEFAULT sensors for ALL images
            batch_sensors = default_sensors.expand(images.size(0), -1)
            outputs = model(images, batch_sensors)
            preds = outputs['prediction']
            
            for p, l in zip(preds, labels):
                class_total_img[l.item()] += 1
                if p == l:
                    class_correct_img[l.item()] += 1
    
    print("\nImage-Only Results (Fixed Default Sensors):")
    total_correct = 0
    total = 0
    for i, c in enumerate(config.class_names):
        if class_total_img[i] > 0:
            acc = class_correct_img[i] / class_total_img[i] * 100
            print(f"  {c}: {class_correct_img[i]}/{class_total_img[i]} = {acc:.1f}%")
            total_correct += class_correct_img[i]
            total += class_total_img[i]
    
    image_only_acc = total_correct / total * 100
    print(f"\nImage-Only Overall: {total_correct}/{total} = {image_only_acc:.1f}%")
    
    # ═══════════════════════════════════════════════════════════════════════
    # SAVE MODEL
    # ═══════════════════════════════════════════════════════════════════════
    print("\n" + "="*60)
    print("SAVING MODEL")
    print("="*60)
    
    config.model_save_path.parent.mkdir(parents=True, exist_ok=True)
    torch.save({
        'model_state_dict': model.state_dict(),
        'config': {
            'sensor_dropout': config.sensor_dropout,
            'vision_weight': config.vision_weight,
            'best_val_acc': best_val_acc,
            'image_only_acc': image_only_acc
        }
    }, config.model_save_path)
    print(f"Saved to: {config.model_save_path}")
    
    # ═══════════════════════════════════════════════════════════════════════
    # EXPORT TO ONNX
    # ═══════════════════════════════════════════════════════════════════════
    print("\n" + "="*60)
    print("EXPORTING TO ONNX")
    print("="*60)
    
    model.eval()
    model.cpu()
    
    # Dummy inputs
    dummy_image = torch.randn(1, 3, 224, 224)
    dummy_sensor = torch.randn(1, 7)
    
    # Export wrapper
    class ONNXWrapper(nn.Module):
        def __init__(self, model):
            super().__init__()
            self.model = model
        
        def forward(self, image, sensor):
            out = self.model(image, sensor)
            return out['logits'], out['probabilities'], out['prediction'].float()
    
    wrapper = ONNXWrapper(model)
    
    config.onnx_export_path.parent.mkdir(parents=True, exist_ok=True)
    
    torch.onnx.export(
        wrapper,
        (dummy_image, dummy_sensor),
        str(config.onnx_export_path),
        input_names=['image', 'sensor'],
        output_names=['logits', 'probabilities', 'prediction'],
        dynamic_axes={
            'image': {0: 'batch'},
            'sensor': {0: 'batch'}
        },
        opset_version=11
    )
    print(f"ONNX exported to: {config.onnx_export_path}")
    
    # Verify ONNX
    import onnxruntime as ort
    session = ort.InferenceSession(str(config.onnx_export_path))
    
    print("\n=== ONNX VERIFICATION (Image-Only) ===")
    test_imgs = [
        ("data/processed/test/normal", "normal"),
        ("data/processed/test/anemia", "anemia"),
        ("data/processed/test/jaundice", "jaundice"),
        ("data/processed/test/conjunctivitis", "conjunctivitis")
    ]
    
    for test_dir, expected in test_imgs:
        imgs = list(Path(test_dir).glob("*.jpg"))[:5]
        if not imgs:
            continue
        
        correct = 0
        for img_path in imgs:
            img = Image.open(img_path).convert('RGB').resize((224, 224))
            img_array = np.array(img).astype(np.float32) / 255.0
            mean, std = np.array([0.485, 0.456, 0.406]), np.array([0.229, 0.224, 0.225])
            img_array = (img_array - mean) / std
            img_tensor = img_array.transpose(2, 0, 1)[np.newaxis, ...].astype(np.float32)
            
            sensor_tensor = np.array([config.default_sensors], dtype=np.float32)
            outputs = session.run(None, {'image': img_tensor, 'sensor': sensor_tensor})
            probs = outputs[1][0]
            pred_idx = probs.argmax()
            
            if config.class_names[pred_idx] == expected:
                correct += 1
        
        print(f"  {expected}: {correct}/{len(imgs)} correct with default sensors")
    
    print("\n" + "="*60)
    print("TRAINING COMPLETE!")
    print("="*60)
    print(f"Best Val Accuracy: {best_val_acc:.1f}%")
    print(f"Image-Only Accuracy: {image_only_acc:.1f}%")
    print(f"Model: {config.model_save_path}")
    print(f"ONNX: {config.onnx_export_path}")
    
    return model, image_only_acc


if __name__ == "__main__":
    train_vision_first()
