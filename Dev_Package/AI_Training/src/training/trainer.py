"""
Advanced Medical Model Trainer
Implements best practices for training medical AI models
"""
import torch
import torch.nn as nn
from torch.cuda.amp import GradScaler, autocast
from torch.utils.data import DataLoader, Dataset
import numpy as np
from typing import Dict, List, Optional, Tuple, Callable
from dataclasses import dataclass, field
from pathlib import Path
import time
import json
import sys

sys.path.insert(0, str(Path(__file__).parent.parent.parent))

from config.settings import get_config, TrainingConfig
from src.training.losses import MultiTaskMedicalLoss


@dataclass
class TrainingMetrics:
    """Container for training metrics"""
    epoch: int = 0
    train_loss: float = 0.0
    val_loss: float = 0.0
    train_accuracy: float = 0.0
    val_accuracy: float = 0.0
    learning_rate: float = 0.0
    epoch_time: float = 0.0
    
    # Per-class metrics (CRITICAL for medical AI)
    class_accuracy: Dict[str, float] = field(default_factory=dict)
    class_precision: Dict[str, float] = field(default_factory=dict)
    class_recall: Dict[str, float] = field(default_factory=dict)


class EarlyStopping:
    """
    Early stopping with patience and minimum delta.
    """
    
    def __init__(self, 
                 patience: int = 20,
                 min_delta: float = 1e-4,
                 mode: str = 'min'):
        self.patience = patience
        self.min_delta = min_delta
        self.mode = mode
        self.counter = 0
        self.best_score = None
        self.should_stop = False
    
    def __call__(self, score: float) -> bool:
        if self.best_score is None:
            self.best_score = score
            return False
        
        if self.mode == 'min':
            improved = score < self.best_score - self.min_delta
        else:
            improved = score > self.best_score + self.min_delta
        
        if improved:
            self.best_score = score
            self.counter = 0
        else:
            self.counter += 1
            if self.counter >= self.patience:
                self.should_stop = True
        
        return self.should_stop


class CheckpointManager:
    """Manages model checkpoints"""
    
    def __init__(self, 
                 save_dir: Path,
                 max_checkpoints: int = 5):
        self.save_dir = Path(save_dir)
        self.save_dir.mkdir(parents=True, exist_ok=True)
        self.max_checkpoints = max_checkpoints
        self.checkpoints: List[Path] = []
    
    def save(self, 
             model: nn.Module,
             optimizer: torch.optim.Optimizer,
             epoch: int,
             metrics: TrainingMetrics,
             is_best: bool = False) -> Path:
        """Save a checkpoint"""
        
        checkpoint = {
            'epoch': epoch,
            'model_state_dict': model.state_dict(),
            'optimizer_state_dict': optimizer.state_dict(),
            'metrics': {
                'train_loss': metrics.train_loss,
                'val_loss': metrics.val_loss,
                'train_accuracy': metrics.train_accuracy,
                'val_accuracy': metrics.val_accuracy
            }
        }
        
        # Save regular checkpoint
        path = self.save_dir / f"checkpoint_epoch_{epoch:03d}.pt"
        torch.save(checkpoint, path)
        self.checkpoints.append(path)
        
        # Remove old checkpoints
        while len(self.checkpoints) > self.max_checkpoints:
            old_path = self.checkpoints.pop(0)
            if old_path.exists():
                old_path.unlink()
        
        # Save best model
        if is_best:
            best_path = self.save_dir / "best_model.pt"
            torch.save(checkpoint, best_path)
        
        return path
    
    def load(self, path: Path) -> Dict:
        """Load a checkpoint"""
        return torch.load(path)


class AdvancedMedicalTrainer:
    """
    Advanced trainer for medical AI models.
    Features:
    - Mixed precision training
    - Gradient clipping
    - Learning rate scheduling
    - Early stopping
    - Multi-task loss
    - Detailed logging
    """
    
    def __init__(self,
                 model: nn.Module,
                 config: Optional[TrainingConfig] = None,
                 device: Optional[str] = None):
        
        if config is None:
            config = get_config().training
        
        self.config = config
        self.device = device or ('cuda' if torch.cuda.is_available() else 'cpu')
        self.model = model.to(self.device)
        
        # Optimizer with parameter groups
        self.optimizer = self._create_optimizer()
        
        # Scheduler
        self.scheduler = self._create_scheduler()
        
        # Loss function
        self.criterion = MultiTaskMedicalLoss(
            class_weights=config.class_weights,
            focal_gamma=config.focal_gamma,
            label_smoothing=config.label_smoothing,
            confidence_penalty=0.01,
            loss_weights=(1.0, 0.3, 0.1)
        )
        
        # Mixed precision
        self.scaler = GradScaler() if config.mixed_precision and self.device == 'cuda' else None
        
        # Early stopping
        self.early_stopping = EarlyStopping(
            patience=config.early_stopping_patience,
            min_delta=config.early_stopping_min_delta
        )
        
        # Checkpoint manager
        paths = get_config().paths
        self.checkpoint_manager = CheckpointManager(
            save_dir=paths.checkpoints_dir
        )
        
        # Training history
        self.history: List[TrainingMetrics] = []
        self.best_val_loss = float('inf')
    
    def _create_optimizer(self) -> torch.optim.Optimizer:
        """Create optimizer with parameter groups"""
        
        # Separate parameters by module
        vision_params = []
        sensor_params = []
        fusion_params = []
        other_params = []
        
        for name, param in self.model.named_parameters():
            if not param.requires_grad:
                continue
            
            if 'vision' in name.lower():
                vision_params.append(param)
            elif 'sensor' in name.lower():
                sensor_params.append(param)
            elif 'fusion' in name.lower() or 'attention' in name.lower():
                fusion_params.append(param)
            else:
                other_params.append(param)
        
        # Different learning rates
        param_groups = [
            {'params': vision_params, 'lr': self.config.learning_rate * 0.1},
            {'params': sensor_params, 'lr': self.config.learning_rate},
            {'params': fusion_params, 'lr': self.config.learning_rate},
            {'params': other_params, 'lr': self.config.learning_rate * 2.0}
        ]
        
        return torch.optim.AdamW(
            param_groups,
            lr=self.config.learning_rate,
            weight_decay=self.config.weight_decay,
            betas=(0.9, 0.999)
        )
    
    def _create_scheduler(self):
        """Create learning rate scheduler"""
        
        if self.config.scheduler_type == 'cosine_warmup':
            from torch.optim.lr_scheduler import CosineAnnealingWarmRestarts
            return CosineAnnealingWarmRestarts(
                self.optimizer,
                T_0=10,
                T_mult=2,
                eta_min=1e-6
            )
        elif self.config.scheduler_type == 'one_cycle':
            from torch.optim.lr_scheduler import OneCycleLR
            # Needs total_steps, set later
            return None
        else:
            from torch.optim.lr_scheduler import ReduceLROnPlateau
            return ReduceLROnPlateau(
                self.optimizer,
                mode='min',
                factor=0.5,
                patience=5,
                min_lr=1e-6
            )
    
    def train_epoch(self, train_loader: DataLoader, epoch: int) -> Dict:
        """Train for one epoch"""
        
        self.model.train()
        total_loss = 0.0
        correct = 0
        total = 0
        loss_components = {'focal': 0, 'smooth': 0, 'conf': 0}
        
        for batch_idx, batch in enumerate(train_loader):
            # Get data
            if isinstance(batch, dict):
                images = batch['image'].to(self.device)
                sensors = batch['sensor'].to(self.device)
                labels = batch['label'].to(self.device)
            else:
                # Handle tuple format
                (images, sensors), labels = batch
                images = images.to(self.device)
                sensors = sensors.to(self.device)
                labels = labels.to(self.device)
            
            # Zero gradients
            self.optimizer.zero_grad(set_to_none=True)
            
            # Forward pass with mixed precision
            with autocast(enabled=self.scaler is not None):
                output = self.model(images, sensors)
                loss_dict = self.criterion(
                    output.logits,
                    labels,
                    output.uncertainty,
                    output.vision_confidence,
                    output.sensor_confidence
                )
                loss = loss_dict['total_loss']
            
            # Backward pass
            if self.scaler is not None:
                self.scaler.scale(loss).backward()
                
                # Gradient clipping
                if self.config.gradient_clip > 0:
                    self.scaler.unscale_(self.optimizer)
                    torch.nn.utils.clip_grad_norm_(
                        self.model.parameters(),
                        self.config.gradient_clip
                    )
                
                self.scaler.step(self.optimizer)
                self.scaler.update()
            else:
                loss.backward()
                
                if self.config.gradient_clip > 0:
                    torch.nn.utils.clip_grad_norm_(
                        self.model.parameters(),
                        self.config.gradient_clip
                    )
                
                self.optimizer.step()
            
            # Update scheduler (for per-step schedulers)
            if self.scheduler is not None and hasattr(self.scheduler, 'step'):
                if not isinstance(self.scheduler, torch.optim.lr_scheduler.ReduceLROnPlateau):
                    self.scheduler.step()
            
            # Track metrics
            total_loss += loss.item()
            predictions = output.prediction
            correct += (predictions == labels).sum().item()
            total += labels.size(0)
            
            # Track loss components
            loss_components['focal'] += loss_dict['focal_loss'].item()
            loss_components['smooth'] += loss_dict['smooth_loss'].item()
            loss_components['conf'] += loss_dict['confidence_penalty'].item()
            
            # Log progress
            if (batch_idx + 1) % self.config.log_interval == 0:
                print(f"  Batch {batch_idx + 1}/{len(train_loader)}: "
                      f"Loss={loss.item():.4f}, Acc={correct/total:.4f}")
        
        n_batches = len(train_loader)
        return {
            'loss': total_loss / n_batches,
            'accuracy': correct / total,
            'focal_loss': loss_components['focal'] / n_batches,
            'smooth_loss': loss_components['smooth'] / n_batches,
            'conf_penalty': loss_components['conf'] / n_batches
        }
    
    @torch.no_grad()
    def validate(self, val_loader: DataLoader) -> Dict:
        """Validate the model with per-class metrics"""
        
        self.model.eval()
        total_loss = 0.0
        correct = 0
        total = 0
        
        all_predictions = []
        all_labels = []
        all_probabilities = []
        
        for batch in val_loader:
            if isinstance(batch, dict):
                images = batch['image'].to(self.device)
                sensors = batch['sensor'].to(self.device)
                labels = batch['label'].to(self.device)
            else:
                (images, sensors), labels = batch
                images = images.to(self.device)
                sensors = sensors.to(self.device)
                labels = labels.to(self.device)
            
            output = self.model(images, sensors)
            loss_dict = self.criterion(output.logits, labels)
            
            total_loss += loss_dict['total_loss'].item()
            correct += (output.prediction == labels).sum().item()
            total += labels.size(0)
            
            all_predictions.extend(output.prediction.cpu().numpy())
            all_labels.extend(labels.cpu().numpy())
            all_probabilities.extend(output.probabilities.cpu().numpy())
        
        # Convert to numpy arrays
        all_predictions = np.array(all_predictions)
        all_labels = np.array(all_labels)
        all_probabilities = np.array(all_probabilities)
        
        # Compute per-class metrics (CRITICAL FOR MEDICAL AI)
        class_names = get_config().model.class_names
        per_class_metrics = self._compute_per_class_metrics(
            all_labels, all_predictions, class_names
        )
        
        return {
            'loss': total_loss / len(val_loader),
            'accuracy': correct / total,
            'predictions': all_predictions,
            'labels': all_labels,
            'probabilities': all_probabilities,
            'per_class': per_class_metrics
        }
    
    def _compute_per_class_metrics(self, y_true: np.ndarray, y_pred: np.ndarray, 
                                   class_names: tuple) -> Dict:
        """
        Compute per-class precision, recall, and F1.
        RECALL IS CRITICAL FOR MEDICAL AI - we cannot miss diseases!
        """
        metrics = {}
        
        for i, class_name in enumerate(class_names):
            # True positives, false positives, false negatives
            tp = np.sum((y_true == i) & (y_pred == i))
            fp = np.sum((y_true != i) & (y_pred == i))
            fn = np.sum((y_true == i) & (y_pred != i))
            
            # Precision = TP / (TP + FP)
            precision = tp / (tp + fp) if (tp + fp) > 0 else 0.0
            
            # Recall = TP / (TP + FN) - CRITICAL FOR DISEASE DETECTION
            recall = tp / (tp + fn) if (tp + fn) > 0 else 0.0
            
            # F1 = 2 * (precision * recall) / (precision + recall)
            f1 = 2 * precision * recall / (precision + recall) if (precision + recall) > 0 else 0.0
            
            # Support = actual samples of this class
            support = int(np.sum(y_true == i))
            
            metrics[class_name] = {
                'precision': float(precision),
                'recall': float(recall),
                'f1': float(f1),
                'support': support,
                'tp': int(tp),
                'fp': int(fp),
                'fn': int(fn)
            }
        
        return metrics
    
    def train(self,
              train_loader: DataLoader,
              val_loader: DataLoader,
              num_epochs: Optional[int] = None) -> List[TrainingMetrics]:
        """
        Full training loop.
        
        Returns:
            List of TrainingMetrics for each epoch
        """
        num_epochs = num_epochs or self.config.epochs
        
        print(f"Starting training for {num_epochs} epochs")
        print(f"Device: {self.device}")
        print(f"Mixed Precision: {self.scaler is not None}")
        print("-" * 50)
        
        for epoch in range(num_epochs):
            epoch_start = time.time()
            
            # Train
            print(f"\nEpoch {epoch + 1}/{num_epochs}")
            train_metrics = self.train_epoch(train_loader, epoch)
            
            # Validate
            val_metrics = self.validate(val_loader)
            
            epoch_time = time.time() - epoch_start
            
            # Get current learning rate
            current_lr = self.optimizer.param_groups[0]['lr']
            
            # Create metrics object
            metrics = TrainingMetrics(
                epoch=epoch + 1,
                train_loss=train_metrics['loss'],
                val_loss=val_metrics['loss'],
                train_accuracy=train_metrics['accuracy'],
                val_accuracy=val_metrics['accuracy'],
                learning_rate=current_lr,
                epoch_time=epoch_time,
                class_recall=val_metrics.get('per_class', {})
            )
            
            self.history.append(metrics)
            
            # Print summary
            print(f"  Train Loss: {metrics.train_loss:.4f}, Train Acc: {metrics.train_accuracy:.4f}")
            print(f"  Val Loss: {metrics.val_loss:.4f}, Val Acc: {metrics.val_accuracy:.4f}")
            
            # Print per-class RECALL (CRITICAL for medical AI)
            per_class = val_metrics.get('per_class', {})
            if per_class:
                recall_str = " | ".join([
                    f"{cls[:3]}:{m['recall']:.2f}" for cls, m in per_class.items()
                ])
                print(f"  Per-Class Recall: {recall_str}")
                
                # Warn if any disease has recall < 90%
                for cls, m in per_class.items():
                    if cls != 'normal' and m['recall'] < 0.90:
                        print(f"  ⚠️  WARNING: {cls} recall = {m['recall']:.2f} (target: >0.90)")
            
            print(f"  LR: {current_lr:.6f}, Time: {epoch_time:.1f}s")
            
            # Update scheduler (for epoch-based schedulers)
            if isinstance(self.scheduler, torch.optim.lr_scheduler.ReduceLROnPlateau):
                self.scheduler.step(metrics.val_loss)
            
            # Check for best model
            is_best = metrics.val_loss < self.best_val_loss
            if is_best:
                self.best_val_loss = metrics.val_loss
                print(f"  ★ New best model!")
            
            # Save checkpoint
            self.checkpoint_manager.save(
                self.model, self.optimizer, epoch, metrics, is_best
            )
            
            # Early stopping
            if self.early_stopping(metrics.val_loss):
                print(f"\nEarly stopping triggered at epoch {epoch + 1}")
                break
        
        print("\nTraining complete!")
        print(f"Best validation loss: {self.best_val_loss:.4f}")
        
        return self.history
    
    def save_model(self, path: str):
        """Save the trained model"""
        torch.save({
            'model_state_dict': self.model.state_dict(),
            'config': self.config,
            'best_val_loss': self.best_val_loss,
            'history': [vars(m) for m in self.history]
        }, path)
        print(f"Model saved to {path}")
    
    def load_model(self, path: str):
        """Load a trained model"""
        checkpoint = torch.load(path, map_location=self.device)
        self.model.load_state_dict(checkpoint['model_state_dict'])
        self.best_val_loss = checkpoint.get('best_val_loss', float('inf'))
        print(f"Model loaded from {path}")
