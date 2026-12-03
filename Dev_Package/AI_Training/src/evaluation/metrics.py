"""
Comprehensive Evaluation Metrics for Medical AI
Implements 4-layer evaluation: Training Health, Discrimination, Reliability, Clinical
"""
import numpy as np
from typing import Dict, List, Tuple, Optional
from dataclasses import dataclass, field
from sklearn.metrics import (
    accuracy_score, precision_score, recall_score, f1_score,
    roc_auc_score, average_precision_score,
    confusion_matrix, classification_report,
    precision_recall_curve, roc_curve
)
from sklearn.calibration import calibration_curve
import warnings


@dataclass
class TrainingHealthMetrics:
    """Layer 1: Training Health Analysis"""
    train_losses: List[float] = field(default_factory=list)
    val_losses: List[float] = field(default_factory=list)
    gradient_norms: List[float] = field(default_factory=list)
    learning_rates: List[float] = field(default_factory=list)
    
    def analyze(self) -> Dict:
        """Comprehensive training health analysis"""
        if len(self.train_losses) < 2:
            return {'status': 'insufficient_data'}
        
        return {
            'convergence': self._analyze_convergence(),
            'overfitting': self._detect_overfitting(),
            'stability': self._assess_stability(),
            'learning_rate': self._analyze_lr_schedule()
        }
    
    def _analyze_convergence(self) -> Dict:
        """Check if training is converging"""
        losses = np.array(self.train_losses)
        
        # Check if loss is decreasing
        trend = np.polyfit(range(len(losses)), losses, 1)[0]
        is_converging = trend < 0
        
        # Check plateau
        recent = losses[-10:] if len(losses) >= 10 else losses
        is_plateau = np.std(recent) < 0.01
        
        return {
            'is_converging': is_converging,
            'trend_slope': float(trend),
            'is_plateau': is_plateau,
            'final_loss': float(losses[-1])
        }
    
    def _detect_overfitting(self) -> Dict:
        """Detect overfitting from train/val gap"""
        if not self.val_losses:
            return {'status': 'no_validation_data'}
        
        train = np.array(self.train_losses)
        val = np.array(self.val_losses)
        
        # Gap analysis
        gap = val - train
        latest_gap = gap[-1]
        avg_gap = np.mean(gap[-10:]) if len(gap) >= 10 else np.mean(gap)
        
        # Trend of gap
        if len(gap) >= 5:
            gap_trend = np.polyfit(range(len(gap[-10:])), gap[-10:], 1)[0]
        else:
            gap_trend = 0
        
        # Classification
        if latest_gap > 0.1 and gap_trend > 0:
            severity = 'high'
            recommendation = 'Increase regularization or reduce model complexity'
        elif latest_gap > 0.05:
            severity = 'moderate'
            recommendation = 'Consider early stopping or more data augmentation'
        else:
            severity = 'low'
            recommendation = 'Training appears balanced'
        
        return {
            'severity': severity,
            'latest_gap': float(latest_gap),
            'average_gap': float(avg_gap),
            'gap_trend': float(gap_trend),
            'recommendation': recommendation
        }
    
    def _assess_stability(self) -> Dict:
        """Assess training stability from gradient norms"""
        if not self.gradient_norms:
            return {'status': 'no_gradient_data'}
        
        norms = np.array(self.gradient_norms)
        
        return {
            'mean_norm': float(np.mean(norms)),
            'std_norm': float(np.std(norms)),
            'max_norm': float(np.max(norms)),
            'is_stable': np.std(norms) < np.mean(norms) * 0.5,
            'has_exploding_gradients': np.max(norms) > np.mean(norms) * 10
        }
    
    def _analyze_lr_schedule(self) -> Dict:
        """Analyze learning rate schedule effectiveness"""
        if not self.learning_rates:
            return {'status': 'no_lr_data'}
        
        lrs = np.array(self.learning_rates)
        
        return {
            'initial_lr': float(lrs[0]),
            'final_lr': float(lrs[-1]),
            'lr_reduction': float(1 - lrs[-1] / lrs[0]),
            'schedule_type': 'decay' if lrs[-1] < lrs[0] else 'constant'
        }


class DiscriminationMetrics:
    """Layer 2: Discrimination Power Analysis"""
    
    def __init__(self, 
                 y_true: np.ndarray,
                 y_pred: np.ndarray,
                 y_prob: np.ndarray,
                 class_names: List[str]):
        self.y_true = y_true
        self.y_pred = y_pred
        self.y_prob = y_prob
        self.class_names = class_names
        self.n_classes = len(class_names)
    
    def compute_all(self) -> Dict:
        """Compute all discrimination metrics"""
        return {
            'basic': self._compute_basic_metrics(),
            'roc': self._compute_roc_metrics(),
            'pr': self._compute_pr_metrics(),
            'confusion': self._compute_confusion_metrics(),
            'per_class': self._compute_per_class_metrics()
        }
    
    def _compute_basic_metrics(self) -> Dict:
        """Basic classification metrics"""
        return {
            'accuracy': float(accuracy_score(self.y_true, self.y_pred)),
            'precision_macro': float(precision_score(self.y_true, self.y_pred, average='macro', zero_division=0)),
            'recall_macro': float(recall_score(self.y_true, self.y_pred, average='macro', zero_division=0)),
            'f1_macro': float(f1_score(self.y_true, self.y_pred, average='macro', zero_division=0)),
            'f1_weighted': float(f1_score(self.y_true, self.y_pred, average='weighted', zero_division=0))
        }
    
    def _compute_roc_metrics(self) -> Dict:
        """ROC-AUC metrics"""
        roc_auc = {}
        
        for i, class_name in enumerate(self.class_names):
            y_true_binary = (self.y_true == i).astype(int)
            
            if len(np.unique(y_true_binary)) > 1:
                try:
                    auc = roc_auc_score(y_true_binary, self.y_prob[:, i])
                    roc_auc[class_name] = float(auc)
                except Exception:
                    roc_auc[class_name] = 0.5
            else:
                roc_auc[class_name] = 0.5
        
        # Compute weighted average
        class_counts = np.bincount(self.y_true, minlength=self.n_classes)
        weights = class_counts / class_counts.sum()
        weighted_auc = sum(roc_auc[c] * w for c, w in zip(self.class_names, weights))
        
        return {
            'per_class': roc_auc,
            'weighted_average': float(weighted_auc),
            'macro_average': float(np.mean(list(roc_auc.values())))
        }
    
    def _compute_pr_metrics(self) -> Dict:
        """Precision-Recall AUC (better for imbalanced data)"""
        pr_auc = {}
        
        for i, class_name in enumerate(self.class_names):
            y_true_binary = (self.y_true == i).astype(int)
            
            if len(np.unique(y_true_binary)) > 1:
                try:
                    auc = average_precision_score(y_true_binary, self.y_prob[:, i])
                    pr_auc[class_name] = float(auc)
                except Exception:
                    pr_auc[class_name] = 0.0
            else:
                pr_auc[class_name] = 0.0
        
        return {
            'per_class': pr_auc,
            'average': float(np.mean(list(pr_auc.values())))
        }
    
    def _compute_confusion_metrics(self) -> Dict:
        """Confusion matrix analysis"""
        cm = confusion_matrix(self.y_true, self.y_pred)
        
        # Normalize
        cm_normalized = cm.astype(float) / cm.sum(axis=1, keepdims=True)
        cm_normalized = np.nan_to_num(cm_normalized)
        
        return {
            'matrix': cm.tolist(),
            'normalized': cm_normalized.tolist(),
            'class_names': self.class_names
        }
    
    def _compute_per_class_metrics(self) -> Dict:
        """Per-class precision, recall, F1"""
        result = {}
        
        precision = precision_score(self.y_true, self.y_pred, average=None, zero_division=0)
        recall = recall_score(self.y_true, self.y_pred, average=None, zero_division=0)
        f1 = f1_score(self.y_true, self.y_pred, average=None, zero_division=0)
        
        for i, class_name in enumerate(self.class_names):
            result[class_name] = {
                'precision': float(precision[i]),
                'recall': float(recall[i]),
                'f1': float(f1[i]),
                'support': int(np.sum(self.y_true == i))
            }
        
        return result


class ReliabilityMetrics:
    """Layer 3: Prediction Reliability (Calibration)"""
    
    def __init__(self, 
                 y_true: np.ndarray,
                 y_prob: np.ndarray,
                 n_bins: int = 10):
        self.y_true = y_true
        self.y_prob = y_prob
        self.n_bins = n_bins
    
    def compute_all(self) -> Dict:
        """Compute all reliability metrics"""
        return {
            'calibration': self._compute_calibration(),
            'brier': self._compute_brier_score(),
            'ece': self._compute_expected_calibration_error(),
            'quality_assessment': self._assess_calibration_quality()
        }
    
    def _compute_calibration(self) -> Dict:
        """Compute calibration curves"""
        n_classes = self.y_prob.shape[1]
        calibration_data = {}
        
        for i in range(n_classes):
            y_true_binary = (self.y_true == i).astype(int)
            
            try:
                prob_true, prob_pred = calibration_curve(
                    y_true_binary,
                    self.y_prob[:, i],
                    n_bins=self.n_bins,
                    strategy='uniform'
                )
                
                calibration_data[i] = {
                    'prob_true': prob_true.tolist(),
                    'prob_pred': prob_pred.tolist(),
                    'gap': float(np.mean(np.abs(prob_true - prob_pred)))
                }
            except Exception:
                calibration_data[i] = {'error': 'insufficient_data'}
        
        return calibration_data
    
    def _compute_brier_score(self) -> Dict:
        """Compute Brier score (lower is better)"""
        n_classes = self.y_prob.shape[1]
        brier_scores = {}
        
        for i in range(n_classes):
            y_true_binary = (self.y_true == i).astype(float)
            brier = np.mean((self.y_prob[:, i] - y_true_binary) ** 2)
            brier_scores[i] = float(brier)
        
        return {
            'per_class': brier_scores,
            'average': float(np.mean(list(brier_scores.values())))
        }
    
    def _compute_expected_calibration_error(self) -> float:
        """Compute ECE across all predictions"""
        # Get predicted class probabilities
        pred_probs = np.max(self.y_prob, axis=1)
        pred_classes = np.argmax(self.y_prob, axis=1)
        correct = (pred_classes == self.y_true).astype(float)
        
        # Bin predictions
        bin_boundaries = np.linspace(0, 1, self.n_bins + 1)
        ece = 0.0
        
        for bin_lower, bin_upper in zip(bin_boundaries[:-1], bin_boundaries[1:]):
            in_bin = (pred_probs > bin_lower) & (pred_probs <= bin_upper)
            prop_in_bin = in_bin.mean()
            
            if prop_in_bin > 0:
                avg_confidence = pred_probs[in_bin].mean()
                avg_accuracy = correct[in_bin].mean()
                ece += np.abs(avg_accuracy - avg_confidence) * prop_in_bin
        
        return float(ece)
    
    def _assess_calibration_quality(self) -> Dict:
        """Overall calibration quality assessment"""
        ece = self._compute_expected_calibration_error()
        brier = self._compute_brier_score()['average']
        
        if ece < 0.05 and brier < 0.2:
            quality = 'excellent'
            recommendation = 'Model is well-calibrated'
        elif ece < 0.10 and brier < 0.3:
            quality = 'good'
            recommendation = 'Minor calibration improvements possible'
        elif ece < 0.15:
            quality = 'moderate'
            recommendation = 'Consider temperature scaling or Platt scaling'
        else:
            quality = 'poor'
            recommendation = 'Model needs recalibration (isotonic regression or Platt scaling)'
        
        return {
            'quality': quality,
            'ece': ece,
            'brier': brier,
            'recommendation': recommendation
        }


class ClinicalMetrics:
    """Layer 4: Clinical Performance Metrics"""
    
    def __init__(self,
                 y_true: np.ndarray,
                 y_pred: np.ndarray,
                 class_names: List[str] = ('anemia', 'jaundice', 'conjunctivitis', 'normal'),
                 false_negative_weight: float = 5.0,
                 false_positive_weight: float = 2.0):
        
        self.y_true = y_true
        self.y_pred = y_pred
        self.class_names = class_names
        self.fn_weight = false_negative_weight
        self.fp_weight = false_positive_weight
        
        # Disease severity weights
        self.disease_weights = {
            'anemia': 3.0,
            'jaundice': 3.0,
            'conjunctivitis': 2.0,
            'normal': 1.0
        }
    
    def compute_all(self) -> Dict:
        """Compute all clinical metrics"""
        return {
            'sensitivity': self._compute_clinical_sensitivity(),
            'specificity': self._compute_clinical_specificity(),
            'clinical_confusion': self._compute_clinical_confusion(),
            'utility_score': self._compute_clinical_utility(),
            'error_analysis': self._analyze_clinical_errors()
        }
    
    def _compute_clinical_sensitivity(self) -> Dict:
        """
        Clinical sensitivity: Ability to detect each disease.
        Critical for medical applications.
        """
        sensitivity = {}
        
        for i, class_name in enumerate(self.class_names):
            true_positives = np.sum((self.y_true == i) & (self.y_pred == i))
            false_negatives = np.sum((self.y_true == i) & (self.y_pred != i))
            
            if true_positives + false_negatives > 0:
                sens = true_positives / (true_positives + false_negatives)
            else:
                sens = 0.0
            
            sensitivity[class_name] = {
                'value': float(sens),
                'meets_threshold': sens >= 0.90 if class_name != 'normal' else True,
                'clinical_importance': self.disease_weights.get(class_name, 1.0)
            }
        
        return sensitivity
    
    def _compute_clinical_specificity(self) -> Dict:
        """Clinical specificity: Ability to correctly identify negative cases"""
        specificity = {}
        
        for i, class_name in enumerate(self.class_names):
            true_negatives = np.sum((self.y_true != i) & (self.y_pred != i))
            false_positives = np.sum((self.y_true != i) & (self.y_pred == i))
            
            if true_negatives + false_positives > 0:
                spec = true_negatives / (true_negatives + false_positives)
            else:
                spec = 0.0
            
            specificity[class_name] = float(spec)
        
        return specificity
    
    def _compute_clinical_confusion(self) -> Dict:
        """Confusion matrix with clinical weights"""
        cm = confusion_matrix(self.y_true, self.y_pred)
        n_classes = len(self.class_names)
        
        # Clinical penalty matrix
        penalty_matrix = np.ones((n_classes, n_classes))
        
        for i, true_class in enumerate(self.class_names):
            for j, pred_class in enumerate(self.class_names):
                if i != j:
                    true_weight = self.disease_weights.get(true_class, 1.0)
                    
                    if true_weight > self.disease_weights.get(pred_class, 1.0):
                        # Missed serious condition (false negative for serious disease)
                        penalty_matrix[i, j] = self.fn_weight * true_weight
                    else:
                        penalty_matrix[i, j] = self.fp_weight
        
        # Weighted confusion matrix
        weighted_cm = cm * penalty_matrix
        
        return {
            'raw': cm.tolist(),
            'penalties': penalty_matrix.tolist(),
            'weighted': weighted_cm.tolist(),
            'total_penalty': float(np.sum(weighted_cm) - np.trace(weighted_cm))
        }
    
    def _compute_clinical_utility(self) -> Dict:
        """
        Clinical utility score considering benefits and harms.
        Positive score = net benefit, negative = net harm.
        """
        cm = confusion_matrix(self.y_true, self.y_pred)
        
        # Utility matrix: +10 for correct diagnosis, penalties for errors
        utility_matrix = np.array([
            [10, -8, -5, -3],   # Anemia: high importance
            [-8, 10, -4, -2],   # Jaundice: high importance
            [-3, -2, 10, -1],   # Conjunctivitis: moderate
            [-1, -1, -1, 10]    # Normal: baseline
        ])
        
        total_utility = np.sum(cm * utility_matrix)
        max_utility = np.sum(np.diag(cm)) * 10
        
        normalized = total_utility / max_utility if max_utility > 0 else 0
        
        return {
            'raw_score': float(total_utility),
            'normalized': float(normalized),
            'interpretation': 'beneficial' if normalized > 0.7 else 'acceptable' if normalized > 0.5 else 'needs_improvement'
        }
    
    def _analyze_clinical_errors(self) -> Dict:
        """Analyze patterns in clinical errors"""
        errors = []
        
        for i, (true, pred) in enumerate(zip(self.y_true, self.y_pred)):
            if true != pred:
                errors.append({
                    'true_class': self.class_names[true],
                    'predicted_class': self.class_names[pred],
                    'severity': self.disease_weights.get(self.class_names[true], 1.0)
                })
        
        # Count error patterns
        error_patterns = {}
        for e in errors:
            pattern = f"{e['true_class']} → {e['predicted_class']}"
            error_patterns[pattern] = error_patterns.get(pattern, 0) + 1
        
        # Find most dangerous errors
        dangerous_errors = [e for e in errors if e['severity'] >= 3.0]
        
        return {
            'total_errors': len(errors),
            'error_rate': len(errors) / len(self.y_true),
            'error_patterns': error_patterns,
            'dangerous_error_count': len(dangerous_errors),
            'dangerous_error_rate': len(dangerous_errors) / len(self.y_true) if self.y_true.size > 0 else 0
        }


class ComprehensiveEvaluator:
    """
    Combines all evaluation layers into comprehensive analysis.
    """
    
    def __init__(self,
                 y_true: np.ndarray,
                 y_pred: np.ndarray,
                 y_prob: np.ndarray,
                 class_names: List[str] = ('anemia', 'jaundice', 'conjunctivitis', 'normal'),
                 training_history: Optional[Dict] = None):
        
        self.y_true = y_true
        self.y_pred = y_pred
        self.y_prob = y_prob
        self.class_names = class_names
        self.training_history = training_history or {}
    
    def evaluate_all(self) -> Dict:
        """Run all evaluation layers"""
        
        results = {
            'summary': {},
            'layer1_training_health': None,
            'layer2_discrimination': None,
            'layer3_reliability': None,
            'layer4_clinical': None
        }
        
        # Layer 1: Training Health (if history available)
        if self.training_history:
            health_metrics = TrainingHealthMetrics(
                train_losses=self.training_history.get('train_loss', []),
                val_losses=self.training_history.get('val_loss', []),
                gradient_norms=self.training_history.get('gradient_norms', []),
                learning_rates=self.training_history.get('learning_rates', [])
            )
            results['layer1_training_health'] = health_metrics.analyze()
        
        # Layer 2: Discrimination
        discrimination = DiscriminationMetrics(
            self.y_true, self.y_pred, self.y_prob, list(self.class_names)
        )
        results['layer2_discrimination'] = discrimination.compute_all()
        
        # Layer 3: Reliability
        reliability = ReliabilityMetrics(self.y_true, self.y_prob)
        results['layer3_reliability'] = reliability.compute_all()
        
        # Layer 4: Clinical
        clinical = ClinicalMetrics(
            self.y_true, self.y_pred, list(self.class_names)
        )
        results['layer4_clinical'] = clinical.compute_all()
        
        # Summary
        results['summary'] = self._generate_summary(results)
        
        return results
    
    def _generate_summary(self, results: Dict) -> Dict:
        """Generate executive summary"""
        disc = results['layer2_discrimination']['basic']
        rel = results['layer3_reliability']['quality_assessment']
        clin = results['layer4_clinical']
        
        return {
            'overall_accuracy': disc['accuracy'],
            'f1_score': disc['f1_macro'],
            'roc_auc': results['layer2_discrimination']['roc']['macro_average'],
            'calibration_quality': rel['quality'],
            'clinical_utility': clin['utility_score']['normalized'],
            'dangerous_error_rate': clin['error_analysis']['dangerous_error_rate'],
            'production_ready': (
                disc['accuracy'] >= 0.85 and
                rel['ece'] < 0.15 and
                clin['error_analysis']['dangerous_error_rate'] < 0.05
            )
        }
