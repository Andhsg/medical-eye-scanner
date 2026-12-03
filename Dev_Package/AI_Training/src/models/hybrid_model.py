"""
Hybrid Medical Transformer
Complete multi-modal model combining vision and sensor data with conflict resolution
"""
import torch
import torch.nn as nn
import torch.nn.functional as F
from typing import Dict, Optional, Tuple, List
from dataclasses import dataclass
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent.parent))

from src.models.encoders import VisionEncoder, SensorEncoder, CrossModalAttention, ConcatenationFusion
from config.settings import get_config, ModelConfig


@dataclass
class HybridModelOutput:
    """Output container for the hybrid model"""
    logits: torch.Tensor
    probabilities: torch.Tensor
    prediction: torch.Tensor
    vision_features: torch.Tensor
    sensor_features: torch.Tensor
    fused_features: torch.Tensor
    vision_confidence: torch.Tensor
    sensor_confidence: torch.Tensor
    uncertainty: Optional[torch.Tensor] = None
    attention_weights: Optional[Dict] = None
    conflict_info: Optional[Dict] = None


class UncertaintyHead(nn.Module):
    """
    Uncertainty estimation using Monte Carlo Dropout.
    Estimates epistemic uncertainty of predictions.
    """
    
    def __init__(self, input_dim: int, num_classes: int, dropout_rate: float = 0.3):
        super().__init__()
        
        self.dropout = nn.Dropout(dropout_rate)
        self.fc = nn.Linear(input_dim, num_classes)
    
    def forward(self, x: torch.Tensor, n_samples: int = 1) -> Tuple[torch.Tensor, torch.Tensor]:
        """
        Forward pass with optional MC sampling.
        
        Args:
            x: Input features
            n_samples: Number of MC samples (>1 enables uncertainty estimation)
            
        Returns:
            mean_logits: Mean prediction
            uncertainty: Prediction uncertainty
        """
        if n_samples > 1 and self.training:
            # MC Dropout sampling
            samples = []
            for _ in range(n_samples):
                dropped = self.dropout(x)
                samples.append(self.fc(dropped))
            
            samples = torch.stack(samples, dim=0)
            mean_logits = samples.mean(dim=0)
            uncertainty = samples.std(dim=0).mean(dim=-1, keepdim=True)
        else:
            dropped = self.dropout(x)
            mean_logits = self.fc(dropped)
            uncertainty = torch.zeros(x.shape[0], 1, device=x.device)
        
        return mean_logits, uncertainty


class ConflictResolver(nn.Module):
    """
    Resolves conflicts between vision and sensor predictions.
    Implements multi-level conflict resolution strategy.
    """
    
    def __init__(self, feature_dim: int = 512):
        super().__init__()
        
        self.conflict_levels = {
            'minor': (0.0, 0.3),
            'moderate': (0.3, 0.6),
            'severe': (0.6, 0.8),
            'critical': (0.8, 1.0)
        }
        
        # Conflict detection network
        self.conflict_detector = nn.Sequential(
            nn.Linear(feature_dim * 2 + 2, 128),  # features + confidences
            nn.ReLU(inplace=True),
            nn.Linear(128, 64),
            nn.ReLU(inplace=True),
            nn.Linear(64, 1),
            nn.Sigmoid()
        )
        
        # Adaptive weighting network
        self.weight_generator = nn.Sequential(
            nn.Linear(feature_dim * 2 + 2, 64),
            nn.ReLU(inplace=True),
            nn.Linear(64, 2),
            nn.Softmax(dim=-1)
        )
    
    def forward(self,
                vision_features: torch.Tensor,
                sensor_features: torch.Tensor,
                vision_conf: torch.Tensor,
                sensor_conf: torch.Tensor) -> Dict:
        """
        Resolve conflicts between modalities.
        
        Returns:
            Dict with resolved features and conflict information
        """
        # Concatenate all information
        combined = torch.cat([
            vision_features, 
            sensor_features,
            vision_conf,
            sensor_conf
        ], dim=-1)
        
        # Detect conflict level
        conflict_score = self.conflict_detector(combined)
        
        # Generate adaptive weights
        weights = self.weight_generator(combined)
        vision_weight = weights[:, 0:1]
        sensor_weight = weights[:, 1:2]
        
        # Weighted combination of features
        resolved_features = (
            vision_weight * vision_features + 
            sensor_weight * sensor_features
        )
        
        # Determine conflict level
        conflict_level = self._get_conflict_level(conflict_score)
        
        return {
            'resolved_features': resolved_features,
            'conflict_score': conflict_score,
            'conflict_level': conflict_level,
            'vision_weight': vision_weight,
            'sensor_weight': sensor_weight,
            'requires_review': (conflict_score > 0.8).any().item()
        }
    
    def _get_conflict_level(self, score: torch.Tensor) -> str:
        """Determine conflict level from score"""
        mean_score = score.mean().item()
        for level, (low, high) in self.conflict_levels.items():
            if low <= mean_score < high:
                return level
        return 'critical'


class HybridMedicalTransformer(nn.Module):
    """
    Complete hybrid model for medical eye diagnosis.
    Combines vision (images) and sensor (physiological) data.
    """
    
    def __init__(self, config: Optional[ModelConfig] = None):
        super().__init__()
        
        if config is None:
            config = get_config().model
        
        self.config = config
        self.num_classes = config.num_classes
        
        # Vision encoder
        self.vision_encoder = VisionEncoder(
            backbone=config.vision_backbone,
            pretrained=config.vision_pretrained,
            output_dim=config.vision_output_dim,
            dropout_rate=config.dropout_rate,
            freeze_backbone=config.vision_freeze_layers > 0
        )
        
        # Sensor encoder
        self.sensor_encoder = SensorEncoder(
            input_dim=config.sensor_input_dim,
            hidden_dims=config.sensor_hidden_dims,
            output_dim=config.vision_output_dim,  # Match vision dim
            dropout_rate=config.dropout_rate,
            use_attention=True
        )
        
        # Fusion module
        if config.fusion_type == "cross_attention":
            self.fusion = CrossModalAttention(
                vision_dim=config.vision_output_dim,
                sensor_dim=config.vision_output_dim,
                hidden_dim=config.fusion_dim,
                num_heads=config.num_attention_heads,
                dropout=config.dropout_rate
            )
        else:
            self.fusion = ConcatenationFusion(
                vision_dim=config.vision_output_dim,
                sensor_dim=config.vision_output_dim,
                hidden_dim=config.fusion_dim,
                dropout=config.dropout_rate
            )
        
        # Conflict resolver
        self.conflict_resolver = ConflictResolver(
            feature_dim=config.vision_output_dim
        )
        
        # Classification head
        if config.use_uncertainty:
            self.classifier = UncertaintyHead(
                input_dim=config.fusion_dim,
                num_classes=config.num_classes,
                dropout_rate=config.dropout_rate
            )
        else:
            self.classifier = nn.Sequential(
                nn.Dropout(config.dropout_rate),
                nn.Linear(config.fusion_dim, config.num_classes)
            )
        
        # Auxiliary heads for multi-task learning
        self.severity_head = nn.Sequential(
            nn.Linear(config.fusion_dim, 64),
            nn.ReLU(inplace=True),
            nn.Linear(64, 1),
            nn.Sigmoid()  # 0-1 severity score
        )
        
        self._use_uncertainty = config.use_uncertainty
    
    def forward(self,
                images: torch.Tensor,
                sensor_data: torch.Tensor,
                return_attention: bool = False) -> HybridModelOutput:
        """
        Forward pass through the hybrid model.
        
        Args:
            images: Batch of eye images (B, 3, H, W)
            sensor_data: Batch of sensor readings (B, D)
            return_attention: Whether to return attention weights
            
        Returns:
            HybridModelOutput with predictions and features
        """
        # Encode vision
        vision_features, vision_conf = self.vision_encoder(images)
        
        # Encode sensors
        sensor_features, sensor_conf = self.sensor_encoder(sensor_data)
        
        # Check for significant disagreement
        conf_diff = torch.abs(vision_conf - sensor_conf)
        
        if (conf_diff > 0.3).any():
            # Resolve conflicts
            conflict_info = self.conflict_resolver(
                vision_features, sensor_features,
                vision_conf, sensor_conf
            )
            # Use resolved features for fusion
            vision_for_fusion = conflict_info['resolved_features']
            sensor_for_fusion = sensor_features * conflict_info['sensor_weight']
        else:
            conflict_info = None
            vision_for_fusion = vision_features
            sensor_for_fusion = sensor_features
        
        # Fuse modalities
        fused_features, attention_weights = self.fusion(
            vision_for_fusion, sensor_for_fusion
        )
        
        # Classify
        if self._use_uncertainty:
            logits, uncertainty = self.classifier(fused_features)
        else:
            logits = self.classifier(fused_features)
            uncertainty = None
        
        # Compute probabilities
        probabilities = F.softmax(logits, dim=-1)
        prediction = torch.argmax(probabilities, dim=-1)
        
        return HybridModelOutput(
            logits=logits,
            probabilities=probabilities,
            prediction=prediction,
            vision_features=vision_features,
            sensor_features=sensor_features,
            fused_features=fused_features,
            vision_confidence=vision_conf,
            sensor_confidence=sensor_conf,
            uncertainty=uncertainty,
            attention_weights=attention_weights if return_attention else None,
            conflict_info=conflict_info
        )
    
    def predict(self, 
                images: torch.Tensor, 
                sensor_data: torch.Tensor) -> Dict:
        """
        Make prediction with confidence and uncertainty.
        
        Returns:
            Dict with prediction, confidence, and explanations
        """
        self.eval()
        with torch.no_grad():
            output = self.forward(images, sensor_data, return_attention=True)
        
        # Get class names
        class_names = self.config.class_names
        
        # Build prediction result
        batch_size = images.shape[0]
        results = []
        
        for i in range(batch_size):
            pred_idx = output.prediction[i].item()
            prob = output.probabilities[i, pred_idx].item()
            
            result = {
                'prediction': class_names[pred_idx],
                'prediction_idx': pred_idx,
                'probability': prob,
                'all_probabilities': {
                    name: output.probabilities[i, j].item()
                    for j, name in enumerate(class_names)
                },
                'vision_confidence': output.vision_confidence[i].item(),
                'sensor_confidence': output.sensor_confidence[i].item(),
                'uncertainty': output.uncertainty[i].item() if output.uncertainty is not None else None,
                'has_conflict': output.conflict_info is not None
            }
            
            if output.conflict_info:
                result['conflict_level'] = output.conflict_info['conflict_level']
                result['requires_review'] = output.conflict_info['requires_review']
            
            results.append(result)
        
        return results if batch_size > 1 else results[0]
    
    def get_feature_dim(self) -> int:
        """Get the dimension of fused features"""
        return self.config.fusion_dim
