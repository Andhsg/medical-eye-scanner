"""
Advanced Loss Functions for Medical Classification
Handles class imbalance and uncertainty
"""
import torch
import torch.nn as nn
import torch.nn.functional as F
from typing import Optional, Tuple, Dict


class FocalLoss(nn.Module):
    """
    Focal Loss for class imbalance.
    Reduces the relative loss for well-classified examples, 
    focusing on hard negatives.
    
    FL(p_t) = -α_t * (1 - p_t)^γ * log(p_t)
    """
    
    def __init__(self, 
                 alpha: Optional[torch.Tensor] = None,
                 gamma: float = 2.0,
                 reduction: str = 'mean'):
        super().__init__()
        self.alpha = alpha  # Class weights
        self.gamma = gamma  # Focusing parameter
        self.reduction = reduction
    
    def forward(self, 
                inputs: torch.Tensor, 
                targets: torch.Tensor) -> torch.Tensor:
        """
        Args:
            inputs: Predicted logits (B, C)
            targets: Ground truth labels (B,)
        """
        ce_loss = F.cross_entropy(inputs, targets, reduction='none')
        pt = torch.exp(-ce_loss)  # p_t
        
        focal_weight = (1 - pt) ** self.gamma
        
        if self.alpha is not None:
            alpha = self.alpha.to(inputs.device)
            alpha_t = alpha[targets]
            focal_weight = alpha_t * focal_weight
        
        focal_loss = focal_weight * ce_loss
        
        if self.reduction == 'mean':
            return focal_loss.mean()
        elif self.reduction == 'sum':
            return focal_loss.sum()
        return focal_loss


class LabelSmoothingCrossEntropy(nn.Module):
    """
    Cross Entropy with Label Smoothing.
    Prevents overconfidence and improves generalization.
    """
    
    def __init__(self, smoothing: float = 0.1, reduction: str = 'mean'):
        super().__init__()
        self.smoothing = smoothing
        self.reduction = reduction
    
    def forward(self, 
                inputs: torch.Tensor, 
                targets: torch.Tensor) -> torch.Tensor:
        """
        Args:
            inputs: Predicted logits (B, C)
            targets: Ground truth labels (B,)
        """
        n_classes = inputs.shape[-1]
        
        # Create soft labels
        with torch.no_grad():
            soft_targets = torch.zeros_like(inputs)
            soft_targets.fill_(self.smoothing / (n_classes - 1))
            soft_targets.scatter_(1, targets.unsqueeze(1), 1.0 - self.smoothing)
        
        # Cross entropy with soft labels
        log_probs = F.log_softmax(inputs, dim=-1)
        loss = -(soft_targets * log_probs).sum(dim=-1)
        
        if self.reduction == 'mean':
            return loss.mean()
        elif self.reduction == 'sum':
            return loss.sum()
        return loss


class ConfidencePenaltyLoss(nn.Module):
    """
    Penalizes overconfident predictions.
    Helps with calibration.
    """
    
    def __init__(self, penalty_weight: float = 0.1):
        super().__init__()
        self.penalty_weight = penalty_weight
    
    def forward(self, 
                inputs: torch.Tensor, 
                targets: torch.Tensor) -> torch.Tensor:
        """
        Args:
            inputs: Predicted logits (B, C)
            targets: Ground truth labels (B,)
        """
        probs = F.softmax(inputs, dim=-1)
        
        # Entropy of predictions
        entropy = -(probs * torch.log(probs + 1e-8)).sum(dim=-1)
        
        # Penalty for low entropy (high confidence)
        max_entropy = torch.log(torch.tensor(inputs.shape[-1], dtype=torch.float32))
        penalty = (max_entropy - entropy).mean()
        
        return self.penalty_weight * penalty


class ClinicalLoss(nn.Module):
    """
    Clinical-aware loss that penalizes medically dangerous misclassifications more.
    False negatives for serious conditions weighted higher.
    """
    
    def __init__(self, 
                 class_names: Tuple[str, ...] = ('anemia', 'jaundice', 'conjunctivitis', 'normal'),
                 false_negative_weight: float = 5.0,
                 false_positive_weight: float = 2.0):
        super().__init__()
        
        self.class_names = class_names
        self.fn_weight = false_negative_weight
        self.fp_weight = false_positive_weight
        
        # Disease priority (higher = more critical to detect)
        self.disease_priority = {
            'anemia': 3,
            'jaundice': 3,
            'conjunctivitis': 2,
            'normal': 1
        }
    
    def forward(self, 
                inputs: torch.Tensor, 
                targets: torch.Tensor) -> torch.Tensor:
        """
        Args:
            inputs: Predicted logits (B, C)
            targets: Ground truth labels (B,)
        """
        probs = F.softmax(inputs, dim=-1)
        predictions = torch.argmax(probs, dim=-1)
        
        # Base cross entropy
        base_loss = F.cross_entropy(inputs, targets, reduction='none')
        
        # Calculate clinical weights
        batch_size = inputs.shape[0]
        clinical_weights = torch.ones(batch_size, device=inputs.device)
        
        for i in range(batch_size):
            true_class = targets[i].item()
            pred_class = predictions[i].item()
            
            if true_class != pred_class:
                true_priority = self.disease_priority[self.class_names[true_class]]
                pred_priority = self.disease_priority[self.class_names[pred_class]]
                
                if true_priority > pred_priority:
                    # False negative (missed a serious condition)
                    clinical_weights[i] = self.fn_weight * true_priority
                else:
                    # False positive
                    clinical_weights[i] = self.fp_weight
        
        weighted_loss = base_loss * clinical_weights
        return weighted_loss.mean()


class MultiTaskMedicalLoss(nn.Module):
    """
    Combined loss for multi-task medical classification.
    Combines classification, calibration, and clinical losses.
    """
    
    def __init__(self,
                 class_weights: Optional[Tuple[float, ...]] = None,
                 focal_gamma: float = 2.0,
                 label_smoothing: float = 0.1,
                 confidence_penalty: float = 0.01,
                 loss_weights: Tuple[float, ...] = (1.0, 0.3, 0.1)):
        super().__init__()
        
        # Convert class weights to tensor
        if class_weights is not None:
            self.class_weights = torch.tensor(class_weights, dtype=torch.float32)
        else:
            self.class_weights = None
        
        # Loss components
        self.focal_loss = FocalLoss(
            alpha=self.class_weights,
            gamma=focal_gamma
        )
        self.label_smoothing = LabelSmoothingCrossEntropy(
            smoothing=label_smoothing
        )
        self.confidence_penalty = ConfidencePenaltyLoss(
            penalty_weight=confidence_penalty
        )
        
        # Loss weights
        self.loss_weights = loss_weights
    
    def forward(self,
                logits: torch.Tensor,
                targets: torch.Tensor,
                uncertainty: Optional[torch.Tensor] = None,
                vision_conf: Optional[torch.Tensor] = None,
                sensor_conf: Optional[torch.Tensor] = None) -> Dict[str, torch.Tensor]:
        """
        Compute multi-task loss.
        
        Returns:
            Dict with individual losses and total loss
        """
        # Ensure class weights are on correct device
        if self.class_weights is not None:
            self.focal_loss.alpha = self.class_weights.to(logits.device)
        
        # Main classification loss (focal)
        focal = self.focal_loss(logits, targets)
        
        # Label smoothing loss
        smooth = self.label_smoothing(logits, targets)
        
        # Confidence penalty
        conf_penalty = self.confidence_penalty(logits, targets)
        
        # Uncertainty regularization (if available)
        if uncertainty is not None:
            # Encourage higher uncertainty for wrong predictions
            probs = F.softmax(logits, dim=-1)
            pred_confidence = probs.gather(1, targets.unsqueeze(1)).squeeze()
            uncertainty_loss = F.mse_loss(uncertainty.squeeze(), 1 - pred_confidence)
        else:
            uncertainty_loss = torch.tensor(0.0, device=logits.device)
        
        # Combine losses
        total_loss = (
            self.loss_weights[0] * focal +
            self.loss_weights[1] * smooth +
            self.loss_weights[2] * conf_penalty +
            0.1 * uncertainty_loss
        )
        
        return {
            'total_loss': total_loss,
            'focal_loss': focal,
            'smooth_loss': smooth,
            'confidence_penalty': conf_penalty,
            'uncertainty_loss': uncertainty_loss
        }
