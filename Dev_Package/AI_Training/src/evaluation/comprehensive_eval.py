#!/usr/bin/env python3
"""
Comprehensive 4-Layer Model Evaluation
Following the medical AI evaluation plan:
- Layer 1: Training Health Metrics
- Layer 2: Discrimination Metrics  
- Layer 3: Reliability & Calibration
- Layer 4: Architectural Validation
"""
import sys
import json
import numpy as np
import pandas as pd
from pathlib import Path
from datetime import datetime
import warnings
warnings.filterwarnings('ignore')

import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader

import matplotlib
matplotlib.use('Agg')  # Non-interactive backend
import matplotlib.pyplot as plt
import seaborn as sns

from sklearn.metrics import (
    confusion_matrix, classification_report,
    roc_curve, auc, roc_auc_score,
    precision_recall_curve, average_precision_score,
    brier_score_loss, f1_score
)
from sklearn.calibration import calibration_curve

PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from config.settings import get_config
from src.models.hybrid_model import HybridMedicalTransformer
from src.data.data_loader import MedicalDataModule


class ComprehensiveEvaluator:
    """
    4-Layer comprehensive evaluation system for medical AI.
    """
    
    def __init__(self, 
                 model_path: str,
                 output_dir: str = None,
                 device: str = None):
        
        self.config = get_config()
        self.device = device or ('cuda' if torch.cuda.is_available() else 'cpu')
        self.class_names = list(self.config.model.class_names)
        self.n_classes = len(self.class_names)
        
        # Output directory
        if output_dir:
            self.output_dir = Path(output_dir)
        else:
            timestamp = datetime.now().strftime('%Y%m%d_%H%M%S')
            self.output_dir = self.config.paths.results_dir / f'comprehensive_eval_{timestamp}'
        self.output_dir.mkdir(parents=True, exist_ok=True)
        
        # Load model
        self.model = self._load_model(model_path)
        
        # Results storage
        self.results = {
            'timestamp': datetime.now().isoformat(),
            'model_path': str(model_path),
            'layer1_training_health': {},
            'layer2_discrimination': {},
            'layer3_calibration': {},
            'layer4_architectural': {},
            'summary': {}
        }
    
    def _load_model(self, model_path: str):
        """Load trained model"""
        print(f"Loading model from: {model_path}")
        checkpoint = torch.load(model_path, map_location=self.device, weights_only=False)
        
        model = HybridMedicalTransformer(self.config.model)
        model.load_state_dict(checkpoint['model_state_dict'])
        model.to(self.device)
        model.eval()
        
        # Load training history if available
        self.training_history = checkpoint.get('history', [])
        
        return model
    
    @torch.no_grad()
    def _get_predictions(self, data_loader: DataLoader):
        """Get all predictions from the model"""
        all_labels = []
        all_predictions = []
        all_probabilities = []
        all_vision_conf = []
        all_sensor_conf = []
        
        for batch in data_loader:
            images = batch['image'].to(self.device)
            sensors = batch['sensor'].to(self.device)
            labels = batch['label']
            
            output = self.model(images, sensors)
            
            all_labels.extend(labels.numpy())
            all_predictions.extend(output.prediction.cpu().numpy())
            all_probabilities.extend(output.probabilities.cpu().numpy())
            all_vision_conf.extend(output.vision_confidence.cpu().numpy())
            all_sensor_conf.extend(output.sensor_confidence.cpu().numpy())
        
        return {
            'labels': np.array(all_labels),
            'predictions': np.array(all_predictions),
            'probabilities': np.array(all_probabilities),
            'vision_confidence': np.array(all_vision_conf),
            'sensor_confidence': np.array(all_sensor_conf)
        }
    
    # =========================================================================
    # LAYER 1: Training Health Metrics
    # =========================================================================
    
    def evaluate_layer1_training_health(self):
        """
        Analyze training health:
        - Loss curves
        - Overfitting detection
        - Gradient stability
        """
        print("\n" + "="*60)
        print("LAYER 1: TRAINING HEALTH METRICS")
        print("="*60)
        
        if not self.training_history:
            print("  Warning: No training history available")
            self.results['layer1_training_health']['status'] = 'no_history'
            return
        
        # Extract metrics from history
        epochs = []
        train_losses = []
        val_losses = []
        train_accs = []
        val_accs = []
        
        for h in self.training_history:
            if isinstance(h, dict):
                epochs.append(h.get('epoch', len(epochs)+1))
                train_losses.append(h.get('train_loss', 0))
                val_losses.append(h.get('val_loss', 0))
                train_accs.append(h.get('train_accuracy', 0))
                val_accs.append(h.get('val_accuracy', 0))
        
        if not epochs:
            self.results['layer1_training_health']['status'] = 'empty_history'
            return
        
        # 1. Convergence Analysis
        loss_trend = np.polyfit(range(len(train_losses)), train_losses, 1)[0]
        is_converging = loss_trend < 0
        
        # 2. Overfitting Detection (gap analysis)
        loss_gap = np.array(val_losses) - np.array(train_losses)
        avg_gap = np.mean(loss_gap[-10:]) if len(loss_gap) >= 10 else np.mean(loss_gap)
        gap_trend = np.polyfit(range(len(loss_gap[-10:])), loss_gap[-10:], 1)[0] if len(loss_gap) >= 10 else 0
        
        if avg_gap > 0.1 and gap_trend > 0:
            overfitting_severity = 'high'
        elif avg_gap > 0.05:
            overfitting_severity = 'moderate'
        else:
            overfitting_severity = 'low'
        
        # 3. Final metrics
        final_train_loss = train_losses[-1]
        final_val_loss = val_losses[-1]
        best_val_loss = min(val_losses)
        best_epoch = val_losses.index(best_val_loss) + 1
        
        results = {
            'convergence': {
                'is_converging': bool(is_converging),
                'loss_trend_slope': float(loss_trend),
                'final_train_loss': float(final_train_loss),
                'final_val_loss': float(final_val_loss),
                'best_val_loss': float(best_val_loss),
                'best_epoch': int(best_epoch)
            },
            'overfitting': {
                'severity': overfitting_severity,
                'average_gap': float(avg_gap),
                'gap_trend': float(gap_trend),
                'recommendation': self._get_overfitting_recommendation(overfitting_severity)
            },
            'training_history': {
                'total_epochs': len(epochs),
                'train_losses': [float(x) for x in train_losses],
                'val_losses': [float(x) for x in val_losses],
                'train_accuracies': [float(x) for x in train_accs],
                'val_accuracies': [float(x) for x in val_accs]
            }
        }
        
        self.results['layer1_training_health'] = results
        
        # Print summary
        print(f"  Convergence: {'✓ Yes' if is_converging else '✗ No'}")
        print(f"  Loss Trend Slope: {loss_trend:.6f}")
        print(f"  Best Val Loss: {best_val_loss:.4f} (Epoch {best_epoch})")
        print(f"  Overfitting Severity: {overfitting_severity}")
        print(f"  Train/Val Gap: {avg_gap:.4f}")
        
        # Plot loss curves
        self._plot_training_curves(epochs, train_losses, val_losses, train_accs, val_accs)
    
    def _get_overfitting_recommendation(self, severity: str) -> str:
        if severity == 'high':
            return "Increase regularization (dropout, weight decay) or use data augmentation"
        elif severity == 'moderate':
            return "Consider early stopping or mild regularization increase"
        return "Training is well balanced"
    
    def _plot_training_curves(self, epochs, train_losses, val_losses, train_accs, val_accs):
        """Plot training curves"""
        fig, axes = plt.subplots(1, 2, figsize=(14, 5))
        
        # Loss curves
        axes[0].plot(epochs, train_losses, 'b-', label='Train Loss', linewidth=2)
        axes[0].plot(epochs, val_losses, 'r-', label='Val Loss', linewidth=2)
        axes[0].fill_between(epochs, train_losses, val_losses, alpha=0.3, color='yellow', label='Gap')
        axes[0].set_xlabel('Epoch')
        axes[0].set_ylabel('Loss')
        axes[0].set_title('Training & Validation Loss')
        axes[0].legend()
        axes[0].grid(True, alpha=0.3)
        
        # Accuracy curves
        axes[1].plot(epochs, train_accs, 'b-', label='Train Acc', linewidth=2)
        axes[1].plot(epochs, val_accs, 'r-', label='Val Acc', linewidth=2)
        axes[1].set_xlabel('Epoch')
        axes[1].set_ylabel('Accuracy')
        axes[1].set_title('Training & Validation Accuracy')
        axes[1].legend()
        axes[1].grid(True, alpha=0.3)
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer1_training_curves.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer1_training_curves.png")
    
    # =========================================================================
    # LAYER 2: Discrimination Metrics
    # =========================================================================
    
    def evaluate_layer2_discrimination(self, data_loader: DataLoader):
        """
        Evaluate discrimination ability:
        - ROC curves & AUC
        - Precision-Recall curves
        - Confusion matrix
        - Per-class metrics
        """
        print("\n" + "="*60)
        print("LAYER 2: DISCRIMINATION METRICS")
        print("="*60)
        
        # Get predictions
        preds = self._get_predictions(data_loader)
        y_true = preds['labels']
        y_pred = preds['predictions']
        y_prob = preds['probabilities']
        
        # 1. Basic metrics
        accuracy = np.mean(y_true == y_pred)
        f1_macro = f1_score(y_true, y_pred, average='macro')
        f1_weighted = f1_score(y_true, y_pred, average='weighted')
        
        print(f"  Overall Accuracy: {accuracy:.4f}")
        print(f"  F1 Score (macro): {f1_macro:.4f}")
        print(f"  F1 Score (weighted): {f1_weighted:.4f}")
        
        # 2. Per-class ROC-AUC
        roc_auc_per_class = {}
        for i, class_name in enumerate(self.class_names):
            y_true_binary = (y_true == i).astype(int)
            if len(np.unique(y_true_binary)) > 1:
                roc_auc_per_class[class_name] = float(roc_auc_score(y_true_binary, y_prob[:, i]))
            else:
                roc_auc_per_class[class_name] = 0.5
        
        print("\n  ROC-AUC per class:")
        for cls, auc_val in roc_auc_per_class.items():
            print(f"    {cls}: {auc_val:.4f}")
        
        # 3. Per-class Precision-Recall AUC
        pr_auc_per_class = {}
        for i, class_name in enumerate(self.class_names):
            y_true_binary = (y_true == i).astype(int)
            if len(np.unique(y_true_binary)) > 1:
                pr_auc_per_class[class_name] = float(average_precision_score(y_true_binary, y_prob[:, i]))
            else:
                pr_auc_per_class[class_name] = 0.0
        
        print("\n  PR-AUC per class (critical for imbalanced data):")
        for cls, auc_val in pr_auc_per_class.items():
            print(f"    {cls}: {auc_val:.4f}")
        
        # 4. Confusion Matrix
        cm = confusion_matrix(y_true, y_pred)
        
        # 5. Per-class precision, recall, F1
        per_class_metrics = {}
        for i, class_name in enumerate(self.class_names):
            tp = np.sum((y_true == i) & (y_pred == i))
            fp = np.sum((y_true != i) & (y_pred == i))
            fn = np.sum((y_true == i) & (y_pred != i))
            tn = np.sum((y_true != i) & (y_pred != i))
            
            precision = tp / (tp + fp) if (tp + fp) > 0 else 0.0
            recall = tp / (tp + fn) if (tp + fn) > 0 else 0.0
            specificity = tn / (tn + fp) if (tn + fp) > 0 else 0.0
            f1 = 2 * precision * recall / (precision + recall) if (precision + recall) > 0 else 0.0
            
            per_class_metrics[class_name] = {
                'precision': float(precision),
                'recall': float(recall),
                'specificity': float(specificity),
                'f1': float(f1),
                'tp': int(tp),
                'fp': int(fp),
                'fn': int(fn),
                'tn': int(tn),
                'support': int(np.sum(y_true == i))
            }
        
        print("\n  Per-class Recall (Sensitivity - CRITICAL):")
        for cls, m in per_class_metrics.items():
            status = "✓" if m['recall'] >= 0.90 else "⚠️"
            print(f"    {cls}: {m['recall']:.4f} {status}")
        
        # Store results
        self.results['layer2_discrimination'] = {
            'overall': {
                'accuracy': float(accuracy),
                'f1_macro': float(f1_macro),
                'f1_weighted': float(f1_weighted)
            },
            'roc_auc': roc_auc_per_class,
            'pr_auc': pr_auc_per_class,
            'confusion_matrix': cm.tolist(),
            'per_class': per_class_metrics
        }
        
        # Plot ROC curves
        self._plot_roc_curves(y_true, y_prob)
        
        # Plot PR curves
        self._plot_pr_curves(y_true, y_prob)
        
        # Plot confusion matrix
        self._plot_confusion_matrix(cm)
    
    def _plot_roc_curves(self, y_true, y_prob):
        """Plot ROC curves for each class"""
        fig, ax = plt.subplots(figsize=(10, 8))
        
        colors = ['#e74c3c', '#f39c12', '#3498db', '#27ae60']
        
        for i, (class_name, color) in enumerate(zip(self.class_names, colors)):
            y_true_binary = (y_true == i).astype(int)
            if len(np.unique(y_true_binary)) > 1:
                fpr, tpr, _ = roc_curve(y_true_binary, y_prob[:, i])
                roc_auc = auc(fpr, tpr)
                ax.plot(fpr, tpr, color=color, linewidth=2,
                       label=f'{class_name} (AUC = {roc_auc:.3f})')
        
        ax.plot([0, 1], [0, 1], 'k--', linewidth=1)
        ax.set_xlabel('False Positive Rate')
        ax.set_ylabel('True Positive Rate')
        ax.set_title('ROC Curves (One-vs-Rest)')
        ax.legend(loc='lower right')
        ax.grid(True, alpha=0.3)
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer2_roc_curves.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer2_roc_curves.png")
    
    def _plot_pr_curves(self, y_true, y_prob):
        """Plot Precision-Recall curves"""
        fig, ax = plt.subplots(figsize=(10, 8))
        
        colors = ['#e74c3c', '#f39c12', '#3498db', '#27ae60']
        
        for i, (class_name, color) in enumerate(zip(self.class_names, colors)):
            y_true_binary = (y_true == i).astype(int)
            if len(np.unique(y_true_binary)) > 1:
                precision, recall, _ = precision_recall_curve(y_true_binary, y_prob[:, i])
                pr_auc = average_precision_score(y_true_binary, y_prob[:, i])
                ax.plot(recall, precision, color=color, linewidth=2,
                       label=f'{class_name} (AP = {pr_auc:.3f})')
        
        ax.set_xlabel('Recall')
        ax.set_ylabel('Precision')
        ax.set_title('Precision-Recall Curves (Critical for Imbalanced Data)')
        ax.legend(loc='lower left')
        ax.grid(True, alpha=0.3)
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer2_pr_curves.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer2_pr_curves.png")
    
    def _plot_confusion_matrix(self, cm):
        """Plot confusion matrix"""
        fig, axes = plt.subplots(1, 2, figsize=(16, 6))
        
        # Raw counts
        sns.heatmap(cm, annot=True, fmt='d', cmap='Blues',
                   xticklabels=self.class_names, yticklabels=self.class_names, ax=axes[0])
        axes[0].set_xlabel('Predicted')
        axes[0].set_ylabel('True')
        axes[0].set_title('Confusion Matrix (Counts)')
        
        # Normalized
        cm_norm = cm.astype(float) / cm.sum(axis=1, keepdims=True)
        sns.heatmap(cm_norm, annot=True, fmt='.3f', cmap='Blues',
                   xticklabels=self.class_names, yticklabels=self.class_names, ax=axes[1])
        axes[1].set_xlabel('Predicted')
        axes[1].set_ylabel('True')
        axes[1].set_title('Confusion Matrix (Normalized)')
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer2_confusion_matrix.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer2_confusion_matrix.png")
    
    # =========================================================================
    # LAYER 3: Reliability & Calibration
    # =========================================================================
    
    def evaluate_layer3_calibration(self, data_loader: DataLoader):
        """
        Evaluate model calibration:
        - Calibration curves (reliability diagrams)
        - Expected Calibration Error (ECE)
        - Brier score
        """
        print("\n" + "="*60)
        print("LAYER 3: RELIABILITY & CALIBRATION METRICS")
        print("="*60)
        
        preds = self._get_predictions(data_loader)
        y_true = preds['labels']
        y_prob = preds['probabilities']
        y_pred = preds['predictions']
        
        # Get predicted class probabilities
        pred_confidence = np.max(y_prob, axis=1)
        correct = (y_pred == y_true).astype(float)
        
        # 1. Expected Calibration Error (ECE)
        n_bins = 10
        bin_boundaries = np.linspace(0, 1, n_bins + 1)
        ece = 0.0
        bin_data = []
        
        for bin_lower, bin_upper in zip(bin_boundaries[:-1], bin_boundaries[1:]):
            in_bin = (pred_confidence > bin_lower) & (pred_confidence <= bin_upper)
            prop_in_bin = in_bin.mean()
            
            if prop_in_bin > 0:
                avg_confidence = pred_confidence[in_bin].mean()
                avg_accuracy = correct[in_bin].mean()
                bin_ece = np.abs(avg_accuracy - avg_confidence) * prop_in_bin
                ece += bin_ece
                
                bin_data.append({
                    'bin_lower': float(bin_lower),
                    'bin_upper': float(bin_upper),
                    'avg_confidence': float(avg_confidence),
                    'avg_accuracy': float(avg_accuracy),
                    'count': int(in_bin.sum()),
                    'proportion': float(prop_in_bin),
                    'gap': float(avg_accuracy - avg_confidence)
                })
        
        # 2. Maximum Calibration Error (MCE)
        if bin_data:
            mce = max(abs(b['gap']) for b in bin_data)
        else:
            mce = 0.0
        
        # 3. Brier Score (per class)
        brier_scores = {}
        for i, class_name in enumerate(self.class_names):
            y_true_binary = (y_true == i).astype(float)
            brier_scores[class_name] = float(brier_score_loss(y_true_binary, y_prob[:, i]))
        avg_brier = np.mean(list(brier_scores.values()))
        
        # 4. Calibration quality assessment
        if ece < 0.05:
            calibration_quality = 'excellent'
            recommendation = 'Model is well-calibrated, confidence values are trustworthy'
        elif ece < 0.10:
            calibration_quality = 'good'
            recommendation = 'Model calibration is acceptable for clinical use'
        elif ece < 0.15:
            calibration_quality = 'moderate'
            recommendation = 'Consider temperature scaling or Platt scaling'
        else:
            calibration_quality = 'poor'
            recommendation = 'Model needs recalibration before clinical use'
        
        print(f"  Expected Calibration Error (ECE): {ece:.4f}")
        print(f"  Maximum Calibration Error (MCE): {mce:.4f}")
        print(f"  Average Brier Score: {avg_brier:.4f}")
        print(f"  Calibration Quality: {calibration_quality}")
        print(f"  Recommendation: {recommendation}")
        
        print("\n  Brier Score per class:")
        for cls, score in brier_scores.items():
            print(f"    {cls}: {score:.4f}")
        
        # Store results
        self.results['layer3_calibration'] = {
            'ece': float(ece),
            'mce': float(mce),
            'brier_scores': brier_scores,
            'avg_brier': float(avg_brier),
            'quality': calibration_quality,
            'recommendation': recommendation,
            'bin_data': bin_data
        }
        
        # Plot calibration curve
        self._plot_calibration_curve(bin_data, ece)
        
        # Plot confidence distribution
        self._plot_confidence_distribution(pred_confidence, correct)
    
    def _plot_calibration_curve(self, bin_data, ece):
        """Plot calibration curve (reliability diagram)"""
        fig, ax = plt.subplots(figsize=(10, 8))
        
        if bin_data:
            confidences = [b['avg_confidence'] for b in bin_data]
            accuracies = [b['avg_accuracy'] for b in bin_data]
            
            # Plot bars
            bar_width = 0.08
            ax.bar(confidences, accuracies, width=bar_width, alpha=0.8, 
                  color='steelblue', edgecolor='white', label='Model')
            
            # Plot gap
            for conf, acc in zip(confidences, accuracies):
                gap = acc - conf
                color = 'green' if gap >= 0 else 'red'
                ax.plot([conf, conf], [conf, acc], color=color, linewidth=2, alpha=0.7)
        
        # Perfect calibration line
        ax.plot([0, 1], [0, 1], 'k--', linewidth=2, label='Perfect Calibration')
        
        ax.set_xlabel('Mean Predicted Confidence', fontsize=12)
        ax.set_ylabel('Fraction of Positives (Accuracy)', fontsize=12)
        ax.set_title(f'Calibration Curve (Reliability Diagram)\nECE = {ece:.4f}', fontsize=14)
        ax.legend(loc='lower right')
        ax.grid(True, alpha=0.3)
        ax.set_xlim([0, 1])
        ax.set_ylim([0, 1])
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer3_calibration_curve.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer3_calibration_curve.png")
    
    def _plot_confidence_distribution(self, confidences, correct):
        """Plot confidence distribution"""
        fig, axes = plt.subplots(1, 2, figsize=(14, 5))
        
        # Overall distribution
        axes[0].hist(confidences, bins=50, alpha=0.7, color='steelblue', edgecolor='white')
        axes[0].axvline(np.mean(confidences), color='red', linestyle='--', 
                       label=f'Mean = {np.mean(confidences):.3f}')
        axes[0].set_xlabel('Confidence')
        axes[0].set_ylabel('Count')
        axes[0].set_title('Confidence Distribution (All Predictions)')
        axes[0].legend()
        
        # Correct vs Incorrect
        correct_conf = confidences[correct.astype(bool)]
        incorrect_conf = confidences[~correct.astype(bool)]
        
        axes[1].hist(correct_conf, bins=30, alpha=0.7, color='green', 
                    label=f'Correct (n={len(correct_conf)})', edgecolor='white')
        if len(incorrect_conf) > 0:
            axes[1].hist(incorrect_conf, bins=30, alpha=0.7, color='red', 
                        label=f'Incorrect (n={len(incorrect_conf)})', edgecolor='white')
        axes[1].set_xlabel('Confidence')
        axes[1].set_ylabel('Count')
        axes[1].set_title('Confidence by Correctness')
        axes[1].legend()
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer3_confidence_distribution.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer3_confidence_distribution.png")
    
    # =========================================================================
    # LAYER 4: Architectural Validation
    # =========================================================================
    
    def evaluate_layer4_architectural(self, data_loader: DataLoader):
        """
        Architectural validation:
        - Ablation study (vision-only, sensor-only, hybrid)
        - Class-wise error analysis
        - Modality contribution analysis
        """
        print("\n" + "="*60)
        print("LAYER 4: ARCHITECTURAL VALIDATION")
        print("="*60)
        
        preds = self._get_predictions(data_loader)
        y_true = preds['labels']
        y_pred = preds['predictions']
        y_prob = preds['probabilities']
        vision_conf = preds['vision_confidence']
        sensor_conf = preds['sensor_confidence']
        
        # 1. Modality Contribution Analysis
        print("\n  Modality Contribution Analysis:")
        avg_vision_conf = np.mean(vision_conf)
        avg_sensor_conf = np.mean(sensor_conf)
        print(f"    Average Vision Confidence: {avg_vision_conf:.4f}")
        print(f"    Average Sensor Confidence: {avg_sensor_conf:.4f}")
        
        # Confidence correlation with correctness
        correct = (y_pred == y_true).astype(float)
        vision_correct_corr = np.corrcoef(vision_conf.flatten(), correct)[0, 1]
        sensor_correct_corr = np.corrcoef(sensor_conf.flatten(), correct)[0, 1]
        
        print(f"    Vision Confidence-Correctness Correlation: {vision_correct_corr:.4f}")
        print(f"    Sensor Confidence-Correctness Correlation: {sensor_correct_corr:.4f}")
        
        # 2. Class-wise Error Analysis
        print("\n  Class-wise Error Analysis:")
        error_analysis = {}
        
        for i, class_name in enumerate(self.class_names):
            mask = y_true == i
            class_correct = (y_pred[mask] == y_true[mask]).sum()
            class_total = mask.sum()
            class_acc = class_correct / class_total if class_total > 0 else 0
            
            # Error patterns
            errors = y_pred[mask][y_pred[mask] != i]
            error_counts = {}
            for err in errors:
                err_name = self.class_names[err]
                error_counts[err_name] = error_counts.get(err_name, 0) + 1
            
            error_analysis[class_name] = {
                'accuracy': float(class_acc),
                'correct': int(class_correct),
                'total': int(class_total),
                'errors': error_counts,
                'most_confused_with': max(error_counts, key=error_counts.get) if error_counts else None
            }
            
            confused_str = f"(most confused with: {error_analysis[class_name]['most_confused_with']})" if error_counts else ""
            print(f"    {class_name}: {class_acc:.4f} ({class_correct}/{class_total}) {confused_str}")
        
        # 3. Clinical Error Severity
        print("\n  Clinical Error Severity Analysis:")
        
        # Define error severity (missing a serious disease is worse)
        severity_weights = {'anemia': 3, 'jaundice': 3, 'conjunctivitis': 2, 'normal': 1}
        
        total_severity_score = 0
        high_severity_errors = 0
        
        for i in range(len(y_true)):
            if y_true[i] != y_pred[i]:
                true_severity = severity_weights[self.class_names[y_true[i]]]
                pred_severity = severity_weights[self.class_names[y_pred[i]]]
                
                if true_severity > pred_severity:  # Missed serious disease
                    total_severity_score += true_severity * 2  # Double penalty
                    high_severity_errors += 1
                else:
                    total_severity_score += 1
        
        total_samples = len(y_true)
        normalized_severity = total_severity_score / (total_samples * 3)  # Normalize
        
        print(f"    High Severity Errors (missed serious diseases): {high_severity_errors}")
        print(f"    Total Severity Score: {total_severity_score}")
        print(f"    Normalized Severity (lower is better): {normalized_severity:.4f}")
        
        # Store results
        self.results['layer4_architectural'] = {
            'modality_contribution': {
                'avg_vision_confidence': float(avg_vision_conf),
                'avg_sensor_confidence': float(avg_sensor_conf),
                'vision_correctness_correlation': float(vision_correct_corr),
                'sensor_correctness_correlation': float(sensor_correct_corr)
            },
            'error_analysis': error_analysis,
            'clinical_severity': {
                'high_severity_errors': int(high_severity_errors),
                'total_severity_score': int(total_severity_score),
                'normalized_severity': float(normalized_severity)
            }
        }
        
        # Plot modality contributions
        self._plot_modality_analysis(vision_conf, sensor_conf, correct)
    
    def _plot_modality_analysis(self, vision_conf, sensor_conf, correct):
        """Plot modality contribution analysis"""
        fig, axes = plt.subplots(1, 3, figsize=(16, 5))
        
        # Vision vs Sensor confidence
        axes[0].scatter(vision_conf, sensor_conf, c=correct, cmap='RdYlGn', alpha=0.6, s=20)
        axes[0].set_xlabel('Vision Confidence')
        axes[0].set_ylabel('Sensor Confidence')
        axes[0].set_title('Vision vs Sensor Confidence\n(Green=Correct, Red=Incorrect)')
        axes[0].grid(True, alpha=0.3)
        
        # Confidence distributions by modality
        axes[1].hist(vision_conf.flatten(), bins=30, alpha=0.7, label='Vision', color='blue')
        axes[1].hist(sensor_conf.flatten(), bins=30, alpha=0.7, label='Sensor', color='orange')
        axes[1].set_xlabel('Confidence')
        axes[1].set_ylabel('Count')
        axes[1].set_title('Confidence Distribution by Modality')
        axes[1].legend()
        
        # Confidence vs correctness boxplot
        data = [
            vision_conf[correct.astype(bool)].flatten(),
            vision_conf[~correct.astype(bool)].flatten(),
            sensor_conf[correct.astype(bool)].flatten(),
            sensor_conf[~correct.astype(bool)].flatten()
        ]
        labels = ['Vision\n(Correct)', 'Vision\n(Wrong)', 'Sensor\n(Correct)', 'Sensor\n(Wrong)']
        
        bp = axes[2].boxplot([d for d in data if len(d) > 0], labels=[l for l, d in zip(labels, data) if len(d) > 0])
        axes[2].set_ylabel('Confidence')
        axes[2].set_title('Confidence by Modality and Correctness')
        
        plt.tight_layout()
        plt.savefig(self.output_dir / 'layer4_modality_analysis.png', dpi=150)
        plt.close()
        print(f"  ✓ Saved: layer4_modality_analysis.png")
    
    # =========================================================================
    # Summary & Save
    # =========================================================================
    
    def generate_summary(self):
        """Generate overall summary"""
        print("\n" + "="*60)
        print("COMPREHENSIVE EVALUATION SUMMARY")
        print("="*60)
        
        # Extract key metrics
        l2 = self.results.get('layer2_discrimination', {})
        l3 = self.results.get('layer3_calibration', {})
        l4 = self.results.get('layer4_architectural', {})
        
        summary = {
            'accuracy': l2.get('overall', {}).get('accuracy', 0),
            'f1_macro': l2.get('overall', {}).get('f1_macro', 0),
            'avg_roc_auc': np.mean(list(l2.get('roc_auc', {}).values())) if l2.get('roc_auc') else 0,
            'avg_pr_auc': np.mean(list(l2.get('pr_auc', {}).values())) if l2.get('pr_auc') else 0,
            'ece': l3.get('ece', 0),
            'calibration_quality': l3.get('quality', 'unknown'),
            'high_severity_errors': l4.get('clinical_severity', {}).get('high_severity_errors', 0),
            'all_diseases_recall_above_90': all(
                m.get('recall', 0) >= 0.90 
                for cls, m in l2.get('per_class', {}).items() 
                if cls != 'normal'
            )
        }
        
        # Production readiness check
        production_ready = (
            summary['accuracy'] >= 0.95 and
            summary['ece'] < 0.10 and
            summary['high_severity_errors'] <= 5 and
            summary['all_diseases_recall_above_90']
        )
        summary['production_ready'] = production_ready
        
        self.results['summary'] = summary
        
        print(f"\n  Overall Accuracy: {summary['accuracy']:.4f}")
        print(f"  F1 Score (macro): {summary['f1_macro']:.4f}")
        print(f"  Average ROC-AUC: {summary['avg_roc_auc']:.4f}")
        print(f"  Average PR-AUC: {summary['avg_pr_auc']:.4f}")
        print(f"  ECE (Calibration): {summary['ece']:.4f}")
        print(f"  Calibration Quality: {summary['calibration_quality']}")
        print(f"  High Severity Errors: {summary['high_severity_errors']}")
        print(f"  All Diseases Recall ≥90%: {'✓ Yes' if summary['all_diseases_recall_above_90'] else '✗ No'}")
        print(f"\n  🏥 PRODUCTION READY: {'✓ YES' if production_ready else '✗ NO'}")
    
    def save_results(self):
        """Save all results to JSON"""
        output_path = self.output_dir / 'comprehensive_evaluation.json'
        
        with open(output_path, 'w') as f:
            json.dump(self.results, f, indent=2, default=str)
        
        print(f"\n  ✓ Results saved to: {output_path}")
        return output_path
    
    def run_full_evaluation(self, test_loader: DataLoader):
        """Run complete 4-layer evaluation"""
        print("\n" + "="*60)
        print("COMPREHENSIVE 4-LAYER MODEL EVALUATION")
        print("="*60)
        print(f"Output directory: {self.output_dir}")
        
        # Layer 1: Training Health
        self.evaluate_layer1_training_health()
        
        # Layer 2: Discrimination
        self.evaluate_layer2_discrimination(test_loader)
        
        # Layer 3: Calibration
        self.evaluate_layer3_calibration(test_loader)
        
        # Layer 4: Architectural Validation
        self.evaluate_layer4_architectural(test_loader)
        
        # Summary
        self.generate_summary()
        
        # Save
        self.save_results()
        
        return self.results


def main():
    """Run comprehensive evaluation"""
    config = get_config()
    
    # Model path
    model_path = config.paths.trained_dir / 'hybrid_medical_transformer.pt'
    
    if not model_path.exists():
        print(f"Model not found at: {model_path}")
        # Try checkpoints
        model_path = config.paths.checkpoints_dir / 'best_model.pt'
        if not model_path.exists():
            print(f"No model found. Please train first.")
            return
    
    print(f"Using model: {model_path}")
    
    # Load test data
    data_module = MedicalDataModule(
        config=config,
        batch_size=64,
        num_workers=4,
        use_weighted_sampling=False  # No weighting for evaluation
    )
    data_module.setup()
    test_loader = data_module.test_dataloader()
    
    print(f"Test samples: {len(data_module.test_dataset)}")
    
    # Run evaluation
    evaluator = ComprehensiveEvaluator(str(model_path))
    results = evaluator.run_full_evaluation(test_loader)
    
    print("\n" + "="*60)
    print("EVALUATION COMPLETE")
    print("="*60)
    print(f"Results saved to: {evaluator.output_dir}")
    
    return results


if __name__ == '__main__':
    main()
