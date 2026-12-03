#!/usr/bin/env python3
"""
Medical AI Fairness Monitor
Detects bias and monitors fairness across demographic groups.
"""
import torch
import torch.nn as nn
import numpy as np
from typing import Dict, List, Optional, Tuple
from pathlib import Path
import json
from datetime import datetime
import sys

PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))


class FairnessMetrics:
    """
    Compute fairness metrics for medical AI.
    Based on established fairness criteria in healthcare AI.
    """
    
    @staticmethod
    def demographic_parity(y_pred: np.ndarray, 
                          groups: np.ndarray, 
                          positive_class: int = None) -> Dict:
        """
        Demographic parity: prediction rates should be equal across groups.
        
        Args:
            y_pred: Predictions
            groups: Group memberships (e.g., age groups, skin tones)
            positive_class: Which class is considered positive
        
        Returns:
            Dict with parity metrics
        """
        unique_groups = np.unique(groups)
        positive_rates = {}
        
        for group in unique_groups:
            mask = groups == group
            if positive_class is not None:
                rate = np.mean(y_pred[mask] == positive_class)
            else:
                rate = np.mean(y_pred[mask] > 0)  # Any positive prediction
            positive_rates[str(group)] = float(rate)
        
        # Calculate disparity
        rates = list(positive_rates.values())
        max_disparity = max(rates) - min(rates) if rates else 0
        
        return {
            'positive_rates': positive_rates,
            'max_disparity': float(max_disparity),
            'fair': max_disparity < 0.1  # 10% threshold
        }
    
    @staticmethod
    def equalized_odds(y_true: np.ndarray, 
                       y_pred: np.ndarray, 
                       groups: np.ndarray) -> Dict:
        """
        Equalized odds: TPR and FPR should be equal across groups.
        CRITICAL for medical AI - ensures equal quality of care.
        """
        unique_groups = np.unique(groups)
        tpr_by_group = {}
        fpr_by_group = {}
        
        for group in unique_groups:
            mask = groups == group
            y_t = y_true[mask]
            y_p = y_pred[mask]
            
            # True Positive Rate (Sensitivity)
            positives = y_t > 0
            if positives.sum() > 0:
                tpr = np.mean(y_p[positives] == y_t[positives])
            else:
                tpr = 0.0
            
            # False Positive Rate
            negatives = y_t == 0
            if negatives.sum() > 0:
                fpr = np.mean(y_p[negatives] != y_t[negatives])
            else:
                fpr = 0.0
            
            tpr_by_group[str(group)] = float(tpr)
            fpr_by_group[str(group)] = float(fpr)
        
        # Calculate disparities
        tpr_vals = list(tpr_by_group.values())
        fpr_vals = list(fpr_by_group.values())
        
        tpr_disparity = max(tpr_vals) - min(tpr_vals) if tpr_vals else 0
        fpr_disparity = max(fpr_vals) - min(fpr_vals) if fpr_vals else 0
        
        return {
            'tpr_by_group': tpr_by_group,
            'fpr_by_group': fpr_by_group,
            'tpr_disparity': float(tpr_disparity),
            'fpr_disparity': float(fpr_disparity),
            'fair': tpr_disparity < 0.1 and fpr_disparity < 0.1
        }
    
    @staticmethod
    def predictive_parity(y_true: np.ndarray,
                         y_pred: np.ndarray,
                         groups: np.ndarray) -> Dict:
        """
        Predictive parity: precision should be equal across groups.
        """
        unique_groups = np.unique(groups)
        precision_by_group = {}
        
        for group in unique_groups:
            mask = groups == group
            y_t = y_true[mask]
            y_p = y_pred[mask]
            
            # Precision per class
            precisions = []
            for cls in np.unique(y_t):
                predicted_cls = y_p == cls
                if predicted_cls.sum() > 0:
                    precision = np.mean(y_t[predicted_cls] == cls)
                    precisions.append(precision)
            
            avg_precision = np.mean(precisions) if precisions else 0.0
            precision_by_group[str(group)] = float(avg_precision)
        
        vals = list(precision_by_group.values())
        disparity = max(vals) - min(vals) if vals else 0
        
        return {
            'precision_by_group': precision_by_group,
            'disparity': float(disparity),
            'fair': disparity < 0.1
        }


class BiasDetector:
    """
    Detect potential biases in model predictions.
    """
    
    def __init__(self, class_names: List[str]):
        self.class_names = class_names
    
    def detect_class_bias(self, 
                         y_true: np.ndarray,
                         y_pred: np.ndarray,
                         y_prob: np.ndarray = None) -> Dict:
        """
        Detect if model has bias toward certain classes.
        """
        n_classes = len(self.class_names)
        
        # Prediction distribution vs true distribution
        true_dist = np.bincount(y_true, minlength=n_classes) / len(y_true)
        pred_dist = np.bincount(y_pred, minlength=n_classes) / len(y_pred)
        
        # Calculate drift
        drift = np.abs(true_dist - pred_dist)
        
        # Per-class accuracy
        class_accuracy = {}
        for i, name in enumerate(self.class_names):
            mask = y_true == i
            if mask.sum() > 0:
                acc = np.mean(y_pred[mask] == i)
                class_accuracy[name] = float(acc)
            else:
                class_accuracy[name] = 0.0
        
        # Identify underperforming classes
        avg_acc = np.mean(list(class_accuracy.values()))
        underperforming = [
            name for name, acc in class_accuracy.items() 
            if acc < avg_acc - 0.1
        ]
        
        return {
            'true_distribution': {
                self.class_names[i]: float(true_dist[i]) 
                for i in range(n_classes)
            },
            'predicted_distribution': {
                self.class_names[i]: float(pred_dist[i]) 
                for i in range(n_classes)
            },
            'distribution_drift': {
                self.class_names[i]: float(drift[i]) 
                for i in range(n_classes)
            },
            'class_accuracy': class_accuracy,
            'underperforming_classes': underperforming,
            'bias_detected': len(underperforming) > 0
        }
    
    def detect_confidence_bias(self,
                               y_true: np.ndarray,
                               y_pred: np.ndarray,
                               y_prob: np.ndarray) -> Dict:
        """
        Detect if model confidence varies systematically.
        """
        confidences = np.max(y_prob, axis=1)
        correct = y_pred == y_true
        
        # Average confidence for correct vs incorrect
        correct_conf = confidences[correct].mean() if correct.sum() > 0 else 0
        incorrect_conf = confidences[~correct].mean() if (~correct).sum() > 0 else 0
        
        # Per-class confidence
        class_confidence = {}
        for i, name in enumerate(self.class_names):
            mask = y_true == i
            if mask.sum() > 0:
                class_confidence[name] = float(confidences[mask].mean())
        
        # Detect overconfidence
        overconfident_errors = np.sum((~correct) & (confidences > 0.9))
        
        return {
            'mean_confidence_correct': float(correct_conf),
            'mean_confidence_incorrect': float(incorrect_conf),
            'confidence_gap': float(correct_conf - incorrect_conf),
            'class_confidence': class_confidence,
            'overconfident_errors': int(overconfident_errors),
            'overconfident_error_rate': float(overconfident_errors / max(1, (~correct).sum()))
        }


class MedicalFairnessMonitor:
    """
    Complete fairness monitoring system for medical AI.
    """
    
    def __init__(self, 
                 class_names: List[str],
                 output_dir: str = None):
        self.class_names = class_names
        self.metrics = FairnessMetrics()
        self.bias_detector = BiasDetector(class_names)
        
        if output_dir:
            self.output_dir = Path(output_dir)
        else:
            from config.settings import get_config
            config = get_config()
            self.output_dir = config.paths.results_dir / 'fairness'
        self.output_dir.mkdir(parents=True, exist_ok=True)
    
    def analyze(self,
               y_true: np.ndarray,
               y_pred: np.ndarray,
               y_prob: np.ndarray = None,
               demographic_groups: Dict[str, np.ndarray] = None) -> Dict:
        """
        Run complete fairness analysis.
        
        Args:
            y_true: True labels
            y_pred: Predicted labels
            y_prob: Prediction probabilities (optional)
            demographic_groups: Dict mapping attribute names to group arrays
                e.g., {'age_group': array([0,1,1,0,...]), 'skin_tone': array(['light','dark',...])}
        
        Returns:
            Complete fairness report
        """
        print("\n" + "="*60)
        print("MEDICAL AI FAIRNESS ANALYSIS")
        print("="*60)
        
        results = {
            'timestamp': datetime.now().isoformat(),
            'n_samples': len(y_true),
            'class_bias': {},
            'confidence_bias': {},
            'demographic_fairness': {},
            'summary': {}
        }
        
        # 1. Class bias detection
        print("\n[1/3] Detecting Class Bias...")
        results['class_bias'] = self.bias_detector.detect_class_bias(
            y_true, y_pred, y_prob
        )
        
        if results['class_bias']['bias_detected']:
            print(f"  ⚠️  BIAS DETECTED in classes: {results['class_bias']['underperforming_classes']}")
        else:
            print("  ✓ No significant class bias detected")
        
        # 2. Confidence bias
        if y_prob is not None:
            print("\n[2/3] Analyzing Confidence Bias...")
            results['confidence_bias'] = self.bias_detector.detect_confidence_bias(
                y_true, y_pred, y_prob
            )
            print(f"  Confidence gap (correct vs incorrect): {results['confidence_bias']['confidence_gap']:.3f}")
            print(f"  Overconfident errors: {results['confidence_bias']['overconfident_errors']}")
        
        # 3. Demographic fairness (if groups provided)
        if demographic_groups:
            print("\n[3/3] Analyzing Demographic Fairness...")
            
            for attr_name, groups in demographic_groups.items():
                print(f"\n  Attribute: {attr_name}")
                
                # Demographic parity
                dp = self.metrics.demographic_parity(y_pred, groups)
                
                # Equalized odds
                eo = self.metrics.equalized_odds(y_true, y_pred, groups)
                
                # Predictive parity
                pp = self.metrics.predictive_parity(y_true, y_pred, groups)
                
                results['demographic_fairness'][attr_name] = {
                    'demographic_parity': dp,
                    'equalized_odds': eo,
                    'predictive_parity': pp
                }
                
                # Print summary
                if eo['fair'] and dp['fair'] and pp['fair']:
                    print(f"    ✓ FAIR across all metrics")
                else:
                    if not eo['fair']:
                        print(f"    ⚠️  Equalized odds violation (TPR disparity: {eo['tpr_disparity']:.3f})")
                    if not dp['fair']:
                        print(f"    ⚠️  Demographic parity violation (disparity: {dp['max_disparity']:.3f})")
                    if not pp['fair']:
                        print(f"    ⚠️  Predictive parity violation (disparity: {pp['disparity']:.3f})")
        else:
            print("\n[3/3] Skipping demographic analysis (no groups provided)")
        
        # Generate summary
        results['summary'] = self._generate_summary(results)
        
        print("\n" + "="*60)
        print("FAIRNESS SUMMARY")
        print("="*60)
        print(f"  Overall Fair: {'✓ YES' if results['summary']['overall_fair'] else '✗ NO'}")
        print(f"  Issues Found: {len(results['summary']['issues'])}")
        for issue in results['summary']['issues']:
            print(f"    - {issue}")
        
        # Save results
        self._save_results(results)
        
        return results
    
    def _generate_summary(self, results: Dict) -> Dict:
        """Generate fairness summary"""
        issues = []
        
        # Class bias issues
        if results['class_bias'].get('bias_detected'):
            issues.append(f"Class bias in: {results['class_bias']['underperforming_classes']}")
        
        # Confidence bias issues
        if results['confidence_bias'].get('overconfident_errors', 0) > 10:
            issues.append(f"High overconfident errors: {results['confidence_bias']['overconfident_errors']}")
        
        # Demographic issues
        for attr, fairness in results.get('demographic_fairness', {}).items():
            if not fairness.get('equalized_odds', {}).get('fair', True):
                issues.append(f"Equalized odds violation for {attr}")
            if not fairness.get('demographic_parity', {}).get('fair', True):
                issues.append(f"Demographic parity violation for {attr}")
        
        return {
            'overall_fair': len(issues) == 0,
            'issues': issues,
            'recommendations': self._generate_recommendations(issues)
        }
    
    def _generate_recommendations(self, issues: List[str]) -> List[str]:
        """Generate recommendations based on issues"""
        recommendations = []
        
        for issue in issues:
            if 'Class bias' in issue:
                recommendations.append(
                    "Consider rebalancing training data or adjusting class weights"
                )
            if 'overconfident' in issue.lower():
                recommendations.append(
                    "Apply temperature scaling or recalibration"
                )
            if 'Equalized odds' in issue:
                recommendations.append(
                    "Collect more diverse data or apply bias mitigation techniques"
                )
        
        return list(set(recommendations))  # Remove duplicates
    
    def _save_results(self, results: Dict):
        """Save fairness report"""
        timestamp = datetime.now().strftime('%Y%m%d_%H%M%S')
        output_path = self.output_dir / f'fairness_report_{timestamp}.json'
        
        with open(output_path, 'w') as f:
            json.dump(results, f, indent=2, default=str)
        
        print(f"\n  Results saved to: {output_path}")


def main():
    """Demo fairness analysis"""
    from config.settings import get_config
    
    config = get_config()
    
    # Create monitor
    monitor = MedicalFairnessMonitor(list(config.model.class_names))
    
    # Generate synthetic test data
    np.random.seed(42)
    n_samples = 1000
    
    y_true = np.random.randint(0, 4, n_samples)
    y_pred = y_true.copy()
    # Introduce some errors
    error_mask = np.random.random(n_samples) < 0.05
    y_pred[error_mask] = np.random.randint(0, 4, error_mask.sum())
    
    # Probabilities
    y_prob = np.random.dirichlet(np.ones(4), n_samples)
    y_prob[np.arange(n_samples), y_pred] += 0.5
    y_prob = y_prob / y_prob.sum(axis=1, keepdims=True)
    
    # Synthetic demographic groups
    demographic_groups = {
        'age_group': np.random.choice(['young', 'middle', 'elderly'], n_samples),
        'skin_tone': np.random.choice(['light', 'medium', 'dark'], n_samples)
    }
    
    # Run analysis
    results = monitor.analyze(
        y_true=y_true,
        y_pred=y_pred,
        y_prob=y_prob,
        demographic_groups=demographic_groups
    )
    
    print("\nFairness analysis complete!")


if __name__ == '__main__':
    main()
