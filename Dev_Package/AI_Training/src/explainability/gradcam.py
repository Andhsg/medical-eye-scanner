#!/usr/bin/env python3
"""
Explainability Module for Medical Eye Diagnosis
Implements GradCAM, Saliency Maps, and Feature Attribution
"""
import torch
import torch.nn as nn
import torch.nn.functional as F
import numpy as np
from typing import Dict, List, Optional, Tuple
from pathlib import Path
import cv2

import sys
PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))


# Helper to access output dict or object uniformly
def _get_output_attr(output, key):
    """Get attribute from output (works with both dict and object)"""
    if isinstance(output, dict):
        return output[key]
    return getattr(output, key)


class GradCAM:
    """
    Gradient-weighted Class Activation Mapping (GradCAM)
    Generates visual explanations for model predictions.
    """
    
    def __init__(self, model: nn.Module, target_layer: str = None):
        """
        Args:
            model: The trained model
            target_layer: Name of the layer to visualize (default: last conv layer)
        """
        self.model = model
        self.model.eval()
        
        # Find target layer
        if target_layer:
            self.target_layer = self._get_layer(target_layer)
        else:
            # Auto-detect last conv layer in vision encoder
            self.target_layer = self._find_last_conv_layer()
        
        # Storage for activations and gradients
        self.activations = None
        self.gradients = None
        
        # Register hooks
        self._register_hooks()
    
    def _get_layer(self, name: str) -> nn.Module:
        """Get layer by name"""
        parts = name.split('.')
        module = self.model
        for part in parts:
            module = getattr(module, part)
        return module
    
    def _find_last_conv_layer(self) -> nn.Module:
        """Find the last convolutional layer in vision encoder"""
        last_conv = None
        
        # Try to access vision encoder
        if hasattr(self.model, 'vision_encoder'):
            encoder = self.model.vision_encoder
            if hasattr(encoder, 'backbone'):
                # Search in backbone
                for name, module in encoder.backbone.named_modules():
                    if isinstance(module, nn.Conv2d):
                        last_conv = module
        
        if last_conv is None:
            # Fallback: search entire model
            for name, module in self.model.named_modules():
                if isinstance(module, nn.Conv2d):
                    last_conv = module
        
        return last_conv
    
    def _register_hooks(self):
        """Register forward and backward hooks"""
        
        def forward_hook(module, input, output):
            self.activations = output.detach()
        
        def backward_hook(module, grad_in, grad_out):
            self.gradients = grad_out[0].detach()
        
        self.target_layer.register_forward_hook(forward_hook)
        self.target_layer.register_full_backward_hook(backward_hook)
    
    def generate(self, 
                 image: torch.Tensor, 
                 sensor_data: torch.Tensor,
                 target_class: int = None) -> np.ndarray:
        """
        Generate GradCAM heatmap.
        
        Args:
            image: Input image tensor (1, C, H, W)
            sensor_data: Input sensor data (1, D)
            target_class: Class to explain (default: predicted class)
            
        Returns:
            Heatmap as numpy array (H, W)
        """
        self.model.eval()
        
        # Ensure gradients are enabled
        image.requires_grad_(True)
        
        # Forward pass
        output = self.model(image, sensor_data)
        logits = _get_output_attr(output, 'logits')
        
        # Get target class
        if target_class is None:
            target_class = logits.argmax(dim=1).item()
        
        # Backward pass for target class
        self.model.zero_grad()
        one_hot = torch.zeros_like(logits)
        one_hot[0, target_class] = 1
        logits.backward(gradient=one_hot, retain_graph=True)
        
        # Get gradients and activations
        gradients = self.gradients
        activations = self.activations
        
        # Global average pooling of gradients
        weights = gradients.mean(dim=(2, 3), keepdim=True)
        
        # Weighted combination of activations
        cam = (weights * activations).sum(dim=1, keepdim=True)
        
        # ReLU and normalize
        cam = F.relu(cam)
        cam = cam.squeeze().cpu().numpy()
        
        # Normalize to [0, 1]
        cam = (cam - cam.min()) / (cam.max() - cam.min() + 1e-8)
        
        return cam
    
    def generate_overlay(self,
                        image: torch.Tensor,
                        sensor_data: torch.Tensor,
                        target_class: int = None,
                        alpha: float = 0.5) -> np.ndarray:
        """
        Generate GradCAM overlay on original image.
        
        Returns:
            Overlay image as numpy array (H, W, 3)
        """
        # Get heatmap
        heatmap = self.generate(image, sensor_data, target_class)
        
        # Get original image (detach to avoid grad issues)
        img = image[0].detach().permute(1, 2, 0).cpu().numpy()
        
        # Denormalize if needed
        mean = np.array([0.485, 0.456, 0.406])
        std = np.array([0.229, 0.224, 0.225])
        img = (img * std + mean) * 255
        img = np.clip(img, 0, 255).astype(np.uint8)
        
        # Resize heatmap to match image
        heatmap_resized = cv2.resize(heatmap, (img.shape[1], img.shape[0]))
        
        # Apply colormap
        heatmap_colored = cv2.applyColorMap(
            (heatmap_resized * 255).astype(np.uint8), 
            cv2.COLORMAP_JET
        )
        heatmap_colored = cv2.cvtColor(heatmap_colored, cv2.COLOR_BGR2RGB)
        
        # Blend
        overlay = cv2.addWeighted(img, 1 - alpha, heatmap_colored, alpha, 0)
        
        return overlay, heatmap_resized


class SaliencyMap:
    """
    Vanilla gradient saliency maps.
    Shows which pixels most affect the prediction.
    """
    
    def __init__(self, model: nn.Module):
        self.model = model
        self.model.eval()
    
    def generate(self,
                 image: torch.Tensor,
                 sensor_data: torch.Tensor,
                 target_class: int = None) -> np.ndarray:
        """
        Generate saliency map.
        
        Returns:
            Saliency map as numpy array (H, W)
        """
        # Create a leaf tensor that requires grad
        image_leaf = image.detach().clone()
        image_leaf.requires_grad_(True)
        image_leaf.retain_grad()
        
        output = self.model(image_leaf, sensor_data)
        logits = _get_output_attr(output, 'logits')
        
        if target_class is None:
            target_class = logits.argmax(dim=1).item()
        
        self.model.zero_grad()
        logits[0, target_class].backward()
        
        # Get gradient magnitude
        if image_leaf.grad is not None:
            saliency = image_leaf.grad.abs()
            saliency = saliency.max(dim=1)[0]  # Max over channels
            saliency = saliency.squeeze().cpu().numpy()
            
            # Robust Normalization (Percentile Clipping)
            # Clip top 1% to prevent hotspots from darkening the rest
            v_min = np.percentile(saliency, 1)
            v_max = np.percentile(saliency, 99)
            saliency = np.clip(saliency, v_min, v_max)
            
            # Normalize 0-1
            saliency = (saliency - v_min) / (v_max - v_min + 1e-8)
            
            # Gamma correction to boost dark details
            saliency = np.power(saliency, 0.6)
        else:
            # Fallback: return uniform saliency
            saliency = np.ones((image.shape[2], image.shape[3])) * 0.5
        
        return saliency


class FeatureAttribution:
    """
    Analyzes contribution of each modality and feature.
    """
    
    def __init__(self, model: nn.Module, class_names: List[str]):
        self.model = model
        self.model.eval()
        self.class_names = class_names
    
    @torch.no_grad()
    def analyze_modality_contribution(self,
                                      image: torch.Tensor,
                                      sensor_data: torch.Tensor) -> Dict:
        """
        Analyze how each modality contributes to the prediction.
        """
        # Full model prediction
        output = self.model(image, sensor_data)
        probs = _get_output_attr(output, 'probabilities')
        preds = _get_output_attr(output, 'prediction')
        full_probs = probs[0].cpu().numpy()
        pred_class = preds.item() if hasattr(preds, 'item') else int(preds)
        
        # Vision-only (zero out sensor)
        zero_sensor = torch.zeros_like(sensor_data)
        output_vision = self.model(image, zero_sensor)
        vision_probs = _get_output_attr(output_vision, 'probabilities')[0].cpu().numpy()
        
        # Sensor-only (zero out image)
        zero_image = torch.zeros_like(image)
        output_sensor = self.model(zero_image, sensor_data)
        sensor_probs = _get_output_attr(output_sensor, 'probabilities')[0].cpu().numpy()
        
        # Calculate contributions
        vision_contribution = vision_probs[pred_class]
        sensor_contribution = sensor_probs[pred_class]
        full_confidence = full_probs[pred_class]
        
        # Synergy effect
        synergy = full_confidence - (vision_contribution + sensor_contribution) / 2
        
        return {
            'prediction': self.class_names[pred_class],
            'confidence': float(full_confidence),
            'vision_contribution': float(vision_contribution),
            'sensor_contribution': float(sensor_contribution),
            'synergy_effect': float(synergy),
            'dominant_modality': 'vision' if vision_contribution > sensor_contribution else 'sensor',
            'all_probabilities': {
                name: float(full_probs[i]) for i, name in enumerate(self.class_names)
            }
        }
    
    @torch.no_grad()
    def analyze_sensor_features(self,
                               image: torch.Tensor,
                               sensor_data: torch.Tensor,
                               feature_names: List[str] = None) -> Dict:
        """
        Analyze contribution of each sensor feature.
        """
        if feature_names is None:
            feature_names = ['hemoglobin', 'R', 'G', 'B', 'feature5', 'feature6', 'feature7']
        
        # Baseline prediction
        output = self.model(image, sensor_data)
        probs = _get_output_attr(output, 'probabilities')
        preds = _get_output_attr(output, 'prediction')
        pred_idx = preds.item() if hasattr(preds, 'item') else int(preds)
        baseline_prob = probs[0, pred_idx].item()
        
        # Test each feature by zeroing it
        feature_importance = {}
        
        for i, name in enumerate(feature_names[:sensor_data.shape[1]]):
            modified_sensor = sensor_data.clone()
            modified_sensor[0, i] = 0  # Zero out feature
            
            output_mod = self.model(image, modified_sensor)
            probs_mod = _get_output_attr(output_mod, 'probabilities')
            mod_prob = probs_mod[0, pred_idx].item()
            
            # Importance = drop in confidence when removed
            importance = baseline_prob - mod_prob
            feature_importance[name] = float(importance)
        
        # Normalize
        total = sum(abs(v) for v in feature_importance.values())
        if total > 0:
            feature_importance = {k: v/total for k, v in feature_importance.items()}
        
        return {
            'feature_importance': feature_importance,
            'most_important': max(feature_importance, key=feature_importance.get)
        }


class MedicalExplainer:
    """
    Complete explainability system for medical diagnosis.
    Combines GradCAM, Saliency, and Feature Attribution.
    """
    
    def __init__(self, model: nn.Module, class_names: List[str]):
        self.model = model
        self.class_names = class_names
        
        self.gradcam = GradCAM(model)
        self.saliency = SaliencyMap(model)
        self.attribution = FeatureAttribution(model, class_names)
    
    def explain(self,
               image: torch.Tensor,
               sensor_data: torch.Tensor,
               save_path: str = None) -> Dict:
        """
        Generate complete explanation for a prediction.
        
        Returns:
            Dict with explanation components
        """
        import matplotlib.pyplot as plt
        
        # Get prediction
        with torch.no_grad():
            output = self.model(image, sensor_data)
            # Handle both dict and object outputs (VisionFirstModel returns dict)
            if isinstance(output, dict):
                pred_class = output['prediction'].item() if hasattr(output['prediction'], 'item') else int(output['prediction'])
                confidence = output['probabilities'][0, pred_class].item() if len(output['probabilities'].shape) > 1 else output['probabilities'][pred_class].item()
            else:
                pred_class = output.prediction.item()
                confidence = output.probabilities[0, pred_class].item()
        
        # Generate explanations
        gradcam_overlay, gradcam_heatmap = self.gradcam.generate_overlay(
            image, sensor_data, pred_class
        )
        
        saliency_map = self.saliency.generate(
            image.clone().requires_grad_(True), 
            sensor_data, 
            pred_class
        )
        
        modality_analysis = self.attribution.analyze_modality_contribution(
            image, sensor_data
        )
        
        sensor_analysis = self.attribution.analyze_sensor_features(
            image, sensor_data
        )
        
        # Create visualization
        if save_path:
            fig, axes = plt.subplots(2, 2, figsize=(12, 10))
            
            # Original image with overlay
            axes[0, 0].imshow(gradcam_overlay)
            axes[0, 0].set_title(f'GradCAM: {self.class_names[pred_class]} ({confidence:.2%})')
            axes[0, 0].axis('off')
            
            # Heatmap alone
            im = axes[0, 1].imshow(gradcam_heatmap, cmap='jet')
            axes[0, 1].set_title('Attention Heatmap')
            axes[0, 1].axis('off')
            plt.colorbar(im, ax=axes[0, 1], fraction=0.046)
            
            # Saliency map
            axes[1, 0].imshow(saliency_map, cmap='hot')
            axes[1, 0].set_title('Saliency Map')
            axes[1, 0].axis('off')
            
            # Modality contribution bar chart
            contributions = [
                modality_analysis['vision_contribution'],
                modality_analysis['sensor_contribution'],
                modality_analysis['synergy_effect']
            ]
            bars = axes[1, 1].bar(['Vision', 'Sensor', 'Synergy'], contributions,
                                  color=['blue', 'orange', 'green'])
            axes[1, 1].set_title('Modality Contributions')
            axes[1, 1].set_ylabel('Contribution')
            axes[1, 1].set_ylim([0, 1])
            
            plt.tight_layout()
            plt.savefig(save_path, dpi=150, bbox_inches='tight')
            plt.close()
        
        return {
            'prediction': self.class_names[pred_class],
            'confidence': confidence,
            'gradcam_heatmap': gradcam_heatmap,
            'saliency_map': saliency_map,
            'modality_analysis': modality_analysis,
            'sensor_analysis': sensor_analysis,
            'explanation_text': self._generate_explanation_text(
                pred_class, confidence, modality_analysis, sensor_analysis
            )
        }
    
    def _generate_explanation_text(self, 
                                   pred_class: int,
                                   confidence: float,
                                   modality: Dict,
                                   sensor: Dict) -> str:
        """Generate human-readable explanation"""
        disease = self.class_names[pred_class]
        
        text = f"Diagnosis: {disease.upper()} (Confidence: {confidence:.1%})\n\n"
        
        text += f"The model primarily used {modality['dominant_modality']} features "
        text += f"({modality['vision_contribution']:.1%} vision, "
        text += f"{modality['sensor_contribution']:.1%} sensor).\n\n"
        
        if sensor['most_important']:
            text += f"Most important sensor reading: {sensor['most_important']}\n"
        
        if modality['synergy_effect'] > 0.1:
            text += "Strong synergy between vision and sensor data detected.\n"
        
        return text


def main():
    """Demo the explainability system"""
    import matplotlib
    matplotlib.use('Agg')
    
    from config.settings import get_config
    from src.models.hybrid_model import HybridMedicalTransformer
    
    config = get_config()
    
    # Load model
    model_path = config.paths.trained_dir / 'hybrid_medical_transformer.pt'
    checkpoint = torch.load(model_path, map_location='cuda', weights_only=False)
    
    model = HybridMedicalTransformer(config.model).cuda()
    model.load_state_dict(checkpoint['model_state_dict'])
    model.eval()
    
    print("Model loaded")
    
    # Create explainer
    explainer = MedicalExplainer(model, list(config.model.class_names))
    
    # Test with random input
    image = torch.randn(1, 3, 224, 224).cuda()
    sensor = torch.randn(1, 7).cuda()
    
    result = explainer.explain(
        image, sensor,
        save_path=str(config.paths.results_dir / 'explanation_demo.png')
    )
    
    print("\nExplanation:")
    print(result['explanation_text'])
    
    print(f"\nVisualization saved to: {config.paths.results_dir / 'explanation_demo.png'}")


if __name__ == '__main__':
    main()
