"""
Vision Encoder Module
Uses EfficientNetV2 backbone with medical imaging optimizations
"""
import torch
import torch.nn as nn
import torch.nn.functional as F
from typing import Optional, Tuple
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent.parent))
from config.settings import get_config


class VisionEncoder(nn.Module):
    """
    Vision encoder for eye image analysis.
    Uses EfficientNetV2 or MobileNetV2 backbone with custom head.
    """
    
    def __init__(self,
                 backbone: str = "efficientnet_v2_s",
                 pretrained: bool = True,
                 output_dim: int = 256,
                 dropout_rate: float = 0.3,
                 freeze_backbone: bool = False):
        super().__init__()
        
        self.backbone_name = backbone
        self.output_dim = output_dim
        
        # Load backbone
        if "efficientnet" in backbone.lower():
            self.backbone, backbone_dim = self._create_efficientnet(backbone, pretrained)
        elif "mobilenet" in backbone.lower():
            self.backbone, backbone_dim = self._create_mobilenet(pretrained)
        elif "resnet" in backbone.lower():
            self.backbone, backbone_dim = self._create_resnet(backbone, pretrained)
        else:
            raise ValueError(f"Unknown backbone: {backbone}")
        
        # Freeze backbone if specified
        if freeze_backbone:
            for param in self.backbone.parameters():
                param.requires_grad = False
        
        # Global pooling
        self.global_pool = nn.AdaptiveAvgPool2d(1)
        
        # Projection head
        self.projection = nn.Sequential(
            nn.Linear(backbone_dim, 512),
            nn.BatchNorm1d(512),
            nn.ReLU(inplace=True),
            nn.Dropout(dropout_rate),
            nn.Linear(512, output_dim),
            nn.BatchNorm1d(output_dim),
            nn.ReLU(inplace=True)
        )
        
        # Confidence estimation branch
        self.confidence_head = nn.Sequential(
            nn.Linear(output_dim, 64),
            nn.ReLU(inplace=True),
            nn.Linear(64, 1),
            nn.Sigmoid()
        )
    
    def _create_efficientnet(self, variant: str, pretrained: bool) -> Tuple[nn.Module, int]:
        """Create EfficientNetV2 backbone"""
        try:
            from torchvision.models import (
                efficientnet_v2_s, efficientnet_v2_m, efficientnet_v2_l,
                EfficientNet_V2_S_Weights, EfficientNet_V2_M_Weights, EfficientNet_V2_L_Weights
            )
            
            if "v2_s" in variant.lower():
                weights = EfficientNet_V2_S_Weights.DEFAULT if pretrained else None
                model = efficientnet_v2_s(weights=weights)
                dim = 1280
            elif "v2_m" in variant.lower():
                weights = EfficientNet_V2_M_Weights.DEFAULT if pretrained else None
                model = efficientnet_v2_m(weights=weights)
                dim = 1280
            elif "v2_l" in variant.lower():
                weights = EfficientNet_V2_L_Weights.DEFAULT if pretrained else None
                model = efficientnet_v2_l(weights=weights)
                dim = 1280
            else:
                # Fallback to MobileNetV2
                return self._create_mobilenet(pretrained)
            
            # Remove classifier
            model.classifier = nn.Identity()
            return model, dim
            
        except ImportError:
            print("EfficientNetV2 not available, falling back to MobileNetV2")
            return self._create_mobilenet(pretrained)
    
    def _create_mobilenet(self, pretrained: bool) -> Tuple[nn.Module, int]:
        """Create MobileNetV2 backbone"""
        from torchvision.models import mobilenet_v2, MobileNet_V2_Weights
        
        weights = MobileNet_V2_Weights.DEFAULT if pretrained else None
        model = mobilenet_v2(weights=weights)
        
        # Remove classifier
        model.classifier = nn.Identity()
        return model, 1280
    
    def _create_resnet(self, variant: str, pretrained: bool) -> Tuple[nn.Module, int]:
        """Create ResNet backbone"""
        from torchvision.models import resnet50, resnet34, ResNet50_Weights, ResNet34_Weights
        
        if "50" in variant:
            weights = ResNet50_Weights.DEFAULT if pretrained else None
            model = resnet50(weights=weights)
            dim = 2048
        else:
            weights = ResNet34_Weights.DEFAULT if pretrained else None
            model = resnet34(weights=weights)
            dim = 512
        
        # Remove FC layer
        model.fc = nn.Identity()
        return model, dim
    
    def forward(self, x: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        """
        Forward pass.
        
        Args:
            x: Input images (B, 3, H, W)
            
        Returns:
            features: Encoded features (B, output_dim)
            confidence: Confidence score (B, 1)
        """
        # Extract backbone features
        if "efficientnet" in self.backbone_name.lower():
            features = self.backbone(x)
        else:
            features = self.backbone(x)
        
        # Handle spatial dimensions if present
        if features.dim() == 4:
            features = self.global_pool(features)
            features = features.flatten(1)
        
        # Project to output dimension
        features = self.projection(features)
        
        # Estimate confidence
        confidence = self.confidence_head(features)
        
        return features, confidence
    
    def get_attention_maps(self, x: torch.Tensor) -> torch.Tensor:
        """
        Get attention maps for interpretability.
        Uses gradient-based attention (GradCAM-style).
        """
        # This would need hooks for proper GradCAM
        # Placeholder for now
        return None


class SensorEncoder(nn.Module):
    """
    Encoder for physiological sensor data.
    Multi-layer MLP with temporal attention for sequence inputs.
    """
    
    def __init__(self,
                 input_dim: int = 7,
                 hidden_dims: Tuple[int, ...] = (64, 128, 256),
                 output_dim: int = 256,
                 dropout_rate: float = 0.2,
                 use_attention: bool = True):
        super().__init__()
        
        self.input_dim = input_dim
        self.output_dim = output_dim
        self.use_attention = use_attention
        
        # Build MLP layers
        layers = []
        in_dim = input_dim
        
        for hidden_dim in hidden_dims:
            layers.extend([
                nn.Linear(in_dim, hidden_dim),
                nn.BatchNorm1d(hidden_dim),
                nn.ReLU(inplace=True),
                nn.Dropout(dropout_rate * 0.5)
            ])
            in_dim = hidden_dim
        
        self.mlp = nn.Sequential(*layers)
        
        # Output projection
        self.output_projection = nn.Sequential(
            nn.Linear(hidden_dims[-1], output_dim),
            nn.BatchNorm1d(output_dim),
            nn.ReLU(inplace=True)
        )
        
        # Self-attention layer (optional)
        if use_attention:
            self.attention = nn.MultiheadAttention(
                embed_dim=output_dim,
                num_heads=4,
                dropout=dropout_rate,
                batch_first=True
            )
            self.attention_norm = nn.LayerNorm(output_dim)
        
        # Confidence estimation
        self.confidence_head = nn.Sequential(
            nn.Linear(output_dim, 32),
            nn.ReLU(inplace=True),
            nn.Linear(32, 1),
            nn.Sigmoid()
        )
    
    def forward(self, x: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        """
        Forward pass.
        
        Args:
            x: Sensor data (B, input_dim) or (B, T, input_dim) for sequences
            
        Returns:
            features: Encoded features (B, output_dim)
            confidence: Confidence score (B, 1)
        """
        is_sequence = x.dim() == 3
        
        if is_sequence:
            B, T, D = x.shape
            # Process each timestep
            x = x.reshape(B * T, D)
        
        # MLP encoding
        hidden = self.mlp(x)
        features = self.output_projection(hidden)
        
        if is_sequence:
            features = features.reshape(B, T, -1)
            
            # Apply self-attention
            if self.use_attention:
                attended, _ = self.attention(features, features, features)
                features = self.attention_norm(attended + features)
            
            # Pool across time
            features = features.mean(dim=1)
        
        # Confidence estimation
        confidence = self.confidence_head(features)
        
        return features, confidence


class CrossModalAttention(nn.Module):
    """
    Cross-modal attention for fusing vision and sensor features.
    Allows each modality to attend to the other.
    """
    
    def __init__(self,
                 vision_dim: int = 256,
                 sensor_dim: int = 256,
                 hidden_dim: int = 512,
                 num_heads: int = 8,
                 dropout: float = 0.1):
        super().__init__()
        
        self.hidden_dim = hidden_dim
        
        # Project both modalities to same dimension
        self.vision_proj = nn.Linear(vision_dim, hidden_dim)
        self.sensor_proj = nn.Linear(sensor_dim, hidden_dim)
        
        # Cross-attention: vision attends to sensor
        self.vision_to_sensor_attn = nn.MultiheadAttention(
            embed_dim=hidden_dim,
            num_heads=num_heads,
            dropout=dropout,
            batch_first=True
        )
        
        # Cross-attention: sensor attends to vision
        self.sensor_to_vision_attn = nn.MultiheadAttention(
            embed_dim=hidden_dim,
            num_heads=num_heads,
            dropout=dropout,
            batch_first=True
        )
        
        # Layer norms
        self.norm1 = nn.LayerNorm(hidden_dim)
        self.norm2 = nn.LayerNorm(hidden_dim)
        
        # Gated fusion
        self.gate = nn.Sequential(
            nn.Linear(hidden_dim * 2, hidden_dim),
            nn.Sigmoid()
        )
        
        # Output projection
        self.output_proj = nn.Sequential(
            nn.Linear(hidden_dim, hidden_dim),
            nn.ReLU(inplace=True),
            nn.Dropout(dropout),
            nn.Linear(hidden_dim, hidden_dim)
        )
    
    def forward(self, 
                vision_features: torch.Tensor,
                sensor_features: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        """
        Fuse vision and sensor features using cross-attention.
        
        Args:
            vision_features: (B, vision_dim)
            sensor_features: (B, sensor_dim)
            
        Returns:
            fused_features: (B, hidden_dim)
            attention_weights: Dict of attention weights
        """
        # Project to hidden dimension
        v = self.vision_proj(vision_features).unsqueeze(1)  # (B, 1, hidden)
        s = self.sensor_proj(sensor_features).unsqueeze(1)  # (B, 1, hidden)
        
        # Cross-attention
        # Vision attends to sensor
        v_attended, v_attn_weights = self.vision_to_sensor_attn(
            query=v, key=s, value=s
        )
        v_attended = self.norm1(v + v_attended)
        
        # Sensor attends to vision
        s_attended, s_attn_weights = self.sensor_to_vision_attn(
            query=s, key=v, value=v
        )
        s_attended = self.norm2(s + s_attended)
        
        # Remove sequence dimension
        v_attended = v_attended.squeeze(1)
        s_attended = s_attended.squeeze(1)
        
        # Gated fusion
        concat = torch.cat([v_attended, s_attended], dim=-1)
        gate = self.gate(concat)
        
        fused = gate * v_attended + (1 - gate) * s_attended
        
        # Output projection
        output = self.output_proj(fused)
        
        attention_weights = {
            'vision_to_sensor': v_attn_weights,
            'sensor_to_vision': s_attn_weights,
            'gate': gate
        }
        
        return output, attention_weights


class ConcatenationFusion(nn.Module):
    """Simple concatenation-based fusion (baseline)"""
    
    def __init__(self,
                 vision_dim: int = 256,
                 sensor_dim: int = 256,
                 hidden_dim: int = 512,
                 dropout: float = 0.3):
        super().__init__()
        
        self.fusion = nn.Sequential(
            nn.Linear(vision_dim + sensor_dim, hidden_dim),
            nn.BatchNorm1d(hidden_dim),
            nn.ReLU(inplace=True),
            nn.Dropout(dropout),
            nn.Linear(hidden_dim, hidden_dim),
            nn.BatchNorm1d(hidden_dim),
            nn.ReLU(inplace=True)
        )
    
    def forward(self, 
                vision_features: torch.Tensor,
                sensor_features: torch.Tensor) -> Tuple[torch.Tensor, None]:
        concat = torch.cat([vision_features, sensor_features], dim=-1)
        fused = self.fusion(concat)
        return fused, None
