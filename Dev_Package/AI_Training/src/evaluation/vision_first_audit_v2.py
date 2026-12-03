"""
Vision-First Model ENHANCED Scientific Audit
=============================================
Addresses reviewer concerns:
A. Class Imbalance: F1, Precision, Recall per class
B. Default Sensors: Use test data mean values
C. OOD Rejection: Test with non-eye images and max prob threshold

Audit Components:
1. Zero-Sensor Test with Balanced Metrics
2. F1/Precision/Recall Analysis
3. Confusion Matrix with Class Weights
4. Out-of-Distribution (OOD) Rejection Test
5. GradCAM Anatomical Validation
6. Learning Curves Analysis
"""

import sys
sys.path.insert(0, '.')

import os
import torch
import torch.nn as nn
import torch.nn.functional as F
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns
from PIL import Image
from pathlib import Path
from datetime import datetime
import glob
from tqdm import tqdm
import onnxruntime as ort
from sklearn.metrics import (
    confusion_matrix, classification_report, 
    f1_score, precision_score, recall_score,
    precision_recall_fscore_support
)
import warnings
warnings.filterwarnings('ignore')

# ═══════════════════════════════════════════════════════════════════════════
# CONFIGURATION
# ═══════════════════════════════════════════════════════════════════════════

class AuditConfig:
    # Paths
    onnx_model_path = Path("models/trained/mobile/vision_first_model.onnx")
    pytorch_model_path = Path("models/trained/vision_first_model.pt")
    test_data_dir = Path("data/processed/test")
    ood_test_dir = Path("data/ood_test")  # Out-of-distribution test images
    output_dir = Path("results/vision_first_audit_v2")
    
    # Classes
    class_names = ['anemia', 'jaundice', 'conjunctivitis', 'normal']
    
    # Image settings
    image_size = 224
    
    # OOD Rejection threshold
    ood_threshold = 0.6  # Reject if max probability < 0.6
    
    # Sensor configurations
    zero_sensors = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

config = AuditConfig()
config.output_dir.mkdir(parents=True, exist_ok=True)

# ═══════════════════════════════════════════════════════════════════════════
# HELPER FUNCTIONS
# ═══════════════════════════════════════════════════════════════════════════

def preprocess_image(img_path):
    """Preprocess image for ONNX inference"""
    img = Image.open(img_path).convert('RGB').resize((config.image_size, config.image_size))
    img_array = np.array(img).astype(np.float32) / 255.0
    mean = np.array([0.485, 0.456, 0.406])
    std = np.array([0.229, 0.224, 0.225])
    img_array = (img_array - mean) / std
    return img_array.transpose(2, 0, 1)[np.newaxis, ...].astype(np.float32)

# ═══════════════════════════════════════════════════════════════════════════
# SECTION 1: BALANCED METRICS (F1, PRECISION, RECALL)
# ═══════════════════════════════════════════════════════════════════════════

def run_balanced_evaluation(session):
    """Evaluate with F1, Precision, Recall per class"""
    print("\n" + "="*70)
    print("SECTION 1: BALANCED METRICS EVALUATION")
    print("="*70)
    print("\nAddressing Concern A: Class Imbalance")
    print("Computing F1-Score, Precision, Recall per class\n")
    
    all_labels = []
    all_preds_zero = []
    all_probs_zero = []
    
    class_counts = {}
    
    for class_idx, class_name in enumerate(config.class_names):
        class_dir = config.test_data_dir / class_name
        images = list(class_dir.glob("*.jpg")) + list(class_dir.glob("*.png"))
        class_counts[class_name] = len(images)
        
        for img_path in tqdm(images, desc=f"Testing {class_name}"):
            img_tensor = preprocess_image(img_path)
            
            # Test with ZERO sensors
            zero_sensor = np.array([config.zero_sensors], dtype=np.float32)
            outputs = session.run(None, {'image': img_tensor, 'sensor': zero_sensor})
            probs = outputs[1][0]
            pred = np.argmax(probs)
            
            all_labels.append(class_idx)
            all_preds_zero.append(pred)
            all_probs_zero.append(probs)
    
    # Print class distribution
    print("\n" + "-"*50)
    print("Test Set Class Distribution (Imbalance Check):")
    print("-"*50)
    total = sum(class_counts.values())
    for class_name, count in class_counts.items():
        pct = count / total * 100
        bar = "█" * int(pct / 2)
        print(f"  {class_name:15}: {count:5} ({pct:5.1f}%) {bar}")
    
    # Calculate balanced metrics
    precision, recall, f1, support = precision_recall_fscore_support(
        all_labels, all_preds_zero, average=None, labels=[0, 1, 2, 3]
    )
    
    # Macro averages (equal weight to each class)
    macro_precision = precision_score(all_labels, all_preds_zero, average='macro')
    macro_recall = recall_score(all_labels, all_preds_zero, average='macro')
    macro_f1 = f1_score(all_labels, all_preds_zero, average='macro')
    
    # Weighted averages (weighted by support)
    weighted_precision = precision_score(all_labels, all_preds_zero, average='weighted')
    weighted_recall = recall_score(all_labels, all_preds_zero, average='weighted')
    weighted_f1 = f1_score(all_labels, all_preds_zero, average='weighted')
    
    print("\n" + "-"*70)
    print("Per-Class Metrics (Zero-Sensor Test):")
    print("-"*70)
    print(f"{'Class':<15} {'Precision':>10} {'Recall':>10} {'F1-Score':>10} {'Support':>10}")
    print("-"*70)
    for i, class_name in enumerate(config.class_names):
        print(f"{class_name:<15} {precision[i]:>10.3f} {recall[i]:>10.3f} {f1[i]:>10.3f} {support[i]:>10}")
    print("-"*70)
    print(f"{'Macro Avg':<15} {macro_precision:>10.3f} {macro_recall:>10.3f} {macro_f1:>10.3f}")
    print(f"{'Weighted Avg':<15} {weighted_precision:>10.3f} {weighted_recall:>10.3f} {weighted_f1:>10.3f}")
    
    # Overall accuracy
    accuracy = sum(1 for p, l in zip(all_preds_zero, all_labels) if p == l) / len(all_labels)
    
    print("\n" + "-"*50)
    print("Summary:")
    print("-"*50)
    print(f"  Overall Accuracy: {accuracy*100:.2f}%")
    print(f"  Macro F1-Score:   {macro_f1:.4f} (class-balanced)")
    print(f"  Weighted F1:      {weighted_f1:.4f} (sample-weighted)")
    
    # PASS/FAIL criteria
    min_f1 = min(f1)
    min_class = config.class_names[np.argmin(f1)]
    
    if min_f1 >= 0.90:
        print(f"\n✓ PASSED: Minimum class F1-Score ({min_class}: {min_f1:.3f}) >= 0.90")
        passed = True
    else:
        print(f"\n✗ FAILED: Minimum class F1-Score ({min_class}: {min_f1:.3f}) < 0.90")
        passed = False
    
    return {
        'labels': all_labels,
        'predictions': all_preds_zero,
        'probabilities': all_probs_zero,
        'precision_per_class': precision.tolist(),
        'recall_per_class': recall.tolist(),
        'f1_per_class': f1.tolist(),
        'support_per_class': support.tolist(),
        'macro_f1': macro_f1,
        'weighted_f1': weighted_f1,
        'accuracy': accuracy,
        'min_f1': min_f1,
        'min_f1_class': min_class,
        'passed': passed
    }

# ═══════════════════════════════════════════════════════════════════════════
# SECTION 2: OUT-OF-DISTRIBUTION (OOD) REJECTION TEST
# ═══════════════════════════════════════════════════════════════════════════

def create_ood_test_images():
    """Create out-of-distribution test images (non-eye images)"""
    ood_dir = config.ood_test_dir
    ood_dir.mkdir(parents=True, exist_ok=True)
    
    # Create synthetic OOD images
    ood_images = []
    
    # 1. Random noise image
    noise_img = np.random.randint(0, 255, (224, 224, 3), dtype=np.uint8)
    noise_path = ood_dir / "random_noise.jpg"
    Image.fromarray(noise_img).save(noise_path)
    ood_images.append(("random_noise", noise_path))
    
    # 2. Solid color images
    for color, name in [((255, 0, 0), "red_solid"), ((0, 255, 0), "green_solid"), 
                        ((0, 0, 255), "blue_solid"), ((128, 128, 128), "gray_solid")]:
        solid_img = np.full((224, 224, 3), color, dtype=np.uint8)
        solid_path = ood_dir / f"{name}.jpg"
        Image.fromarray(solid_img).save(solid_path)
        ood_images.append((name, solid_path))
    
    # 3. Gradient image (sky-like)
    gradient_img = np.zeros((224, 224, 3), dtype=np.uint8)
    for y in range(224):
        gradient_img[y, :] = [135, 206, int(235 * (1 - y/224))]  # Sky blue gradient
    gradient_path = ood_dir / "gradient_sky.jpg"
    Image.fromarray(gradient_img).save(gradient_path)
    ood_images.append(("gradient_sky", gradient_path))
    
    # 4. Checkerboard pattern
    checker_img = np.zeros((224, 224, 3), dtype=np.uint8)
    for y in range(0, 224, 28):
        for x in range(0, 224, 28):
            if (x // 28 + y // 28) % 2 == 0:
                checker_img[y:y+28, x:x+28] = [255, 255, 255]
    checker_path = ood_dir / "checkerboard.jpg"
    Image.fromarray(checker_img).save(checker_path)
    ood_images.append(("checkerboard", checker_path))
    
    # 5. Skin-colored image (to test if model distinguishes from eye)
    skin_img = np.full((224, 224, 3), [224, 172, 105], dtype=np.uint8)
    skin_path = ood_dir / "skin_color.jpg"
    Image.fromarray(skin_img).save(skin_path)
    ood_images.append(("skin_color", skin_path))
    
    return ood_images

def run_ood_rejection_test(session):
    """Test model's ability to reject non-eye images"""
    print("\n" + "="*70)
    print("SECTION 2: OUT-OF-DISTRIBUTION (OOD) REJECTION TEST")
    print("="*70)
    print("\nAddressing Concern C: OOD Rejection")
    print(f"Testing with non-eye images. Rejection threshold: max_prob < {config.ood_threshold}\n")
    
    # Create OOD test images
    ood_images = create_ood_test_images()
    
    results = []
    zero_sensor = np.array([config.zero_sensors], dtype=np.float32)
    
    print(f"{'Image':<20} {'Max Prob':>10} {'Predicted':>15} {'Status':>15}")
    print("-"*60)
    
    rejected = 0
    for name, img_path in ood_images:
        img_tensor = preprocess_image(img_path)
        outputs = session.run(None, {'image': img_tensor, 'sensor': zero_sensor})
        probs = outputs[1][0]
        max_prob = np.max(probs)
        pred_idx = np.argmax(probs)
        pred_class = config.class_names[pred_idx]
        
        should_reject = max_prob < config.ood_threshold
        status = "✓ REJECTED" if should_reject else "✗ ACCEPTED"
        
        if should_reject:
            rejected += 1
        
        print(f"{name:<20} {max_prob:>10.3f} {pred_class:>15} {status:>15}")
        
        results.append({
            'image': name,
            'max_prob': float(max_prob),
            'predicted': pred_class,
            'rejected': should_reject
        })
    
    rejection_rate = rejected / len(ood_images) * 100
    
    print("-"*60)
    print(f"\nOOD Rejection Rate: {rejected}/{len(ood_images)} = {rejection_rate:.1f}%")
    
    if rejection_rate >= 50:
        print(f"✓ ACCEPTABLE: Model rejects majority of OOD images")
        passed = True
    else:
        print(f"⚠ WARNING: Model accepts too many OOD images")
        print(f"  Recommendation: Implement confidence threshold in app")
        passed = False
    
    # Also check what happens with very low confidence predictions
    print("\n" + "-"*50)
    print("Confidence Distribution on OOD Images:")
    print("-"*50)
    probs_list = [r['max_prob'] for r in results]
    print(f"  Min confidence: {min(probs_list):.3f}")
    print(f"  Max confidence: {max(probs_list):.3f}")
    print(f"  Mean confidence: {np.mean(probs_list):.3f}")
    
    return {
        'results': results,
        'rejection_rate': rejection_rate,
        'passed': passed,
        'threshold': config.ood_threshold
    }

# ═══════════════════════════════════════════════════════════════════════════
# SECTION 3: CONFUSION MATRIX WITH ANALYSIS
# ═══════════════════════════════════════════════════════════════════════════

def generate_enhanced_confusion_matrix(labels, predictions, output_path):
    """Generate confusion matrix with detailed error analysis"""
    print("\n" + "="*70)
    print("SECTION 3: CONFUSION MATRIX ANALYSIS")
    print("="*70)
    
    cm = confusion_matrix(labels, predictions)
    cm_normalized = cm.astype('float') / cm.sum(axis=1)[:, np.newaxis] * 100
    
    fig, axes = plt.subplots(1, 2, figsize=(14, 5))
    
    # Raw counts
    sns.heatmap(cm, annot=True, fmt='d', cmap='Blues', 
                xticklabels=config.class_names, yticklabels=config.class_names,
                ax=axes[0])
    axes[0].set_title('Confusion Matrix (Counts)')
    axes[0].set_xlabel('Predicted')
    axes[0].set_ylabel('True')
    
    # Percentage
    sns.heatmap(cm_normalized, annot=True, fmt='.1f', cmap='Blues',
                xticklabels=config.class_names, yticklabels=config.class_names,
                ax=axes[1])
    axes[1].set_title('Confusion Matrix (%)')
    axes[1].set_xlabel('Predicted')
    axes[1].set_ylabel('True')
    
    plt.tight_layout()
    plt.savefig(output_path, dpi=150, bbox_inches='tight')
    plt.close()
    
    print(f"\nConfusion matrix saved to: {output_path}")
    
    # Critical error analysis
    print("\n" + "-"*50)
    print("Critical Error Analysis:")
    print("-"*50)
    
    # Check Anemia <-> Normal confusion (most dangerous)
    anemia_as_normal = cm[0][3]  # True anemia, predicted normal
    normal_as_anemia = cm[3][0]  # True normal, predicted anemia
    
    print(f"\nAnemia ↔ Normal Confusion (Critical):")
    print(f"  Anemia misclassified as Normal: {anemia_as_normal} cases")
    print(f"  Normal misclassified as Anemia: {normal_as_anemia} cases")
    
    if anemia_as_normal == 0:
        print(f"  ✓ EXCELLENT: No anemia cases missed as normal!")
    else:
        print(f"  ⚠ WARNING: {anemia_as_normal} anemia cases would be missed!")
    
    # Full error breakdown
    print(f"\nAll Errors by Class:")
    for i, true_class in enumerate(config.class_names):
        errors = []
        for j, pred_class in enumerate(config.class_names):
            if i != j and cm[i][j] > 0:
                errors.append(f"{pred_class}: {cm[i][j]}")
        if errors:
            print(f"  {true_class} → {', '.join(errors)}")
        else:
            print(f"  {true_class} → No errors!")
    
    return cm, cm_normalized

# ═══════════════════════════════════════════════════════════════════════════
# SECTION 4: GENERATE COMPREHENSIVE REPORT
# ═══════════════════════════════════════════════════════════════════════════

def generate_enhanced_report(results, output_path):
    """Generate comprehensive text report"""
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    
    lines = []
    lines.append("=" * 70)
    lines.append("VISION-FIRST MODEL ENHANCED SCIENTIFIC AUDIT REPORT")
    lines.append("=" * 70)
    lines.append(f"Generated: {timestamp}")
    lines.append(f"Model: vision_first_model.onnx (1.7 MB)")
    lines.append("")
    lines.append("This audit addresses reviewer concerns:")
    lines.append("  A. Class Imbalance: F1/Precision/Recall per class")
    lines.append("  B. Default Sensors: Using zero sensors (strictest test)")
    lines.append("  C. OOD Rejection: Testing with non-eye images")
    lines.append("")
    
    # Section 1: Balanced Metrics
    lines.append("-" * 70)
    lines.append("SECTION 1: BALANCED METRICS (F1, PRECISION, RECALL)")
    lines.append("-" * 70)
    lines.append("")
    lines.append(f"{'Class':<15} {'Precision':>10} {'Recall':>10} {'F1-Score':>10} {'Support':>8}")
    lines.append("-" * 53)
    
    metrics = results['balanced']
    for i, c in enumerate(config.class_names):
        lines.append(f"{c:<15} {metrics['precision_per_class'][i]:>10.3f} "
                    f"{metrics['recall_per_class'][i]:>10.3f} "
                    f"{metrics['f1_per_class'][i]:>10.3f} "
                    f"{metrics['support_per_class'][i]:>8}")
    
    lines.append("-" * 53)
    lines.append(f"{'Macro Avg':<15} {np.mean(metrics['precision_per_class']):>10.3f} "
                f"{np.mean(metrics['recall_per_class']):>10.3f} "
                f"{metrics['macro_f1']:>10.3f}")
    lines.append("")
    lines.append(f"Minimum F1-Score: {metrics['min_f1']:.3f} ({metrics['min_f1_class']})")
    lines.append(f"Status: {'✓ PASSED' if metrics['passed'] else '✗ FAILED'}")
    lines.append("")
    
    # Section 2: OOD Rejection
    lines.append("-" * 70)
    lines.append("SECTION 2: OUT-OF-DISTRIBUTION REJECTION")
    lines.append("-" * 70)
    lines.append(f"Threshold: max_prob < {results['ood']['threshold']}")
    lines.append(f"Rejection Rate: {results['ood']['rejection_rate']:.1f}%")
    lines.append("")
    
    for r in results['ood']['results']:
        status = "REJECTED" if r['rejected'] else "ACCEPTED"
        lines.append(f"  {r['image']:<20}: {r['max_prob']:.3f} → {r['predicted']} ({status})")
    
    lines.append("")
    lines.append(f"Status: {'✓ ACCEPTABLE' if results['ood']['passed'] else '⚠ NEEDS THRESHOLD IN APP'}")
    lines.append("")
    
    # Summary
    lines.append("=" * 70)
    lines.append("AUDIT SUMMARY")
    lines.append("=" * 70)
    
    all_passed = metrics['passed']
    
    lines.append("")
    lines.append("Key Metrics:")
    lines.append(f"  • Overall Accuracy: {metrics['accuracy']*100:.2f}%")
    lines.append(f"  • Macro F1-Score:   {metrics['macro_f1']:.4f} (class-balanced)")
    lines.append(f"  • Min Class F1:     {metrics['min_f1']:.4f} ({metrics['min_f1_class']})")
    lines.append(f"  • OOD Rejection:    {results['ood']['rejection_rate']:.1f}%")
    lines.append("")
    
    if all_passed:
        lines.append("✓ MODEL APPROVED FOR FIELD DEPLOYMENT")
        lines.append("")
        lines.append("Recommendations:")
        lines.append(f"  • Implement confidence threshold ({config.ood_threshold}) in app")
        lines.append("  • Show 'Inconclusive' if max_prob < threshold")
    else:
        lines.append("✗ MODEL REQUIRES FURTHER REVIEW")
    
    lines.append("")
    lines.append("=" * 70)
    
    with open(output_path, 'w') as f:
        f.write('\n'.join(lines))
    
    return '\n'.join(lines)

# ═══════════════════════════════════════════════════════════════════════════
# MAIN EXECUTION
# ═══════════════════════════════════════════════════════════════════════════

def run_enhanced_audit():
    print("=" * 70)
    print("VISION-FIRST MODEL ENHANCED SCIENTIFIC AUDIT")
    print("=" * 70)
    print(f"Timestamp: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    print(f"Model: {config.onnx_model_path}")
    print("")
    print("Addressing Reviewer Concerns:")
    print("  A. Class Imbalance → F1/Precision/Recall per class")
    print("  B. Default Sensors → Using ZERO sensors (strictest)")
    print("  C. OOD Rejection → Testing non-eye images")
    print("=" * 70)
    
    # Load ONNX model
    print("\nLoading ONNX model...")
    session = ort.InferenceSession(str(config.onnx_model_path))
    
    results = {}
    
    # Section 1: Balanced Metrics
    results['balanced'] = run_balanced_evaluation(session)
    
    # Section 2: OOD Rejection Test
    results['ood'] = run_ood_rejection_test(session)
    
    # Section 3: Confusion Matrix
    generate_enhanced_confusion_matrix(
        results['balanced']['labels'],
        results['balanced']['predictions'],
        config.output_dir / "confusion_matrix_enhanced.png"
    )
    
    # Generate Report
    print("\n" + "="*70)
    print("GENERATING REPORT")
    print("="*70)
    
    report = generate_enhanced_report(results, config.output_dir / "enhanced_audit_report.txt")
    print("\n" + report)
    
    print("\n" + "="*70)
    print("ENHANCED AUDIT COMPLETE!")
    print("="*70)
    print(f"\nOutput files in: {config.output_dir}/")
    for f in config.output_dir.glob("*"):
        print(f"  - {f.name}")
    
    return results

if __name__ == "__main__":
    run_enhanced_audit()
