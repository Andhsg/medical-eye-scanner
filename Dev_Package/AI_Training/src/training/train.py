#!/usr/bin/env python3
"""
Main Training Script for Medical Eye Diagnosis System
Uses HybridMedicalTransformer with advanced training techniques
"""
import sys
import argparse
from pathlib import Path
import torch
import json
from datetime import datetime

# Add project root to path
PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from config.settings import get_config, Config
from src.models.hybrid_model import HybridMedicalTransformer
from src.training.trainer import AdvancedMedicalTrainer
from src.data.data_loader import MedicalDataModule
from src.evaluation.metrics import ComprehensiveEvaluator


def parse_args():
    parser = argparse.ArgumentParser(
        description='Train the Medical Eye Diagnosis Model'
    )
    parser.add_argument(
        '--config', 
        type=str, 
        default=str(PROJECT_ROOT / 'config' / 'config.yaml'),
        help='Path to configuration file'
    )
    parser.add_argument(
        '--epochs',
        type=int,
        default=None,
        help='Override number of epochs'
    )
    parser.add_argument(
        '--batch-size',
        type=int,
        default=None,
        help='Override batch size'
    )
    parser.add_argument(
        '--lr',
        type=float,
        default=None,
        help='Override learning rate'
    )
    parser.add_argument(
        '--device',
        type=str,
        default=None,
        help='Device to use (cuda/cpu)'
    )
    parser.add_argument(
        '--resume',
        type=str,
        default=None,
        help='Path to checkpoint to resume from'
    )
    parser.add_argument(
        '--experiment-name',
        type=str,
        default=None,
        help='Experiment name for logging'
    )
    parser.add_argument(
        '--test-mode',
        action='store_true',
        help='Run in test mode with minimal epochs'
    )
    
    return parser.parse_args()


def main():
    args = parse_args()
    
    # Load configuration
    config = get_config()
    
    # Override config with command line arguments
    if args.epochs:
        config.training.epochs = args.epochs
    if args.batch_size:
        config.training.batch_size = args.batch_size  
    if args.lr:
        config.training.learning_rate = args.lr
    
    if args.test_mode:
        config.training.epochs = 3
        config.training.batch_size = 8
        print("Running in TEST MODE")
    
    # Determine device
    if args.device:
        device = args.device
    else:
        device = 'cuda' if torch.cuda.is_available() else 'cpu'
    
    print("=" * 60)
    print("MEDICAL EYE DIAGNOSIS - TRAINING")
    print("=" * 60)
    print(f"Device: {device}")
    print(f"Epochs: {config.training.epochs}")
    print(f"Batch Size: {config.training.batch_size}")
    print(f"Learning Rate: {config.training.learning_rate}")
    print(f"Vision Backbone: {config.model.vision_backbone}")
    print(f"Fusion Type: {config.model.fusion_type}")
    print("=" * 60)
    
    # Create experiment directory
    exp_name = args.experiment_name or datetime.now().strftime('%Y%m%d_%H%M%S')
    exp_dir = config.paths.results_dir / exp_name
    exp_dir.mkdir(parents=True, exist_ok=True)
    print(f"Experiment directory: {exp_dir}")
    
    # Save configuration
    with open(exp_dir / 'config.json', 'w') as f:
        json.dump(config.to_dict(), f, indent=2, default=str)
    
    # Setup data
    print("\n[1/5] Loading Data...")
    data_module = MedicalDataModule(
        config=config,
        batch_size=config.training.batch_size,
        num_workers=4
    )
    
    try:
        data_module.setup()
        train_loader = data_module.train_dataloader()
        val_loader = data_module.val_dataloader()
        print(f"  Train samples: {len(data_module.train_dataset)}")
        print(f"  Val samples: {len(data_module.val_dataset)}")
    except Exception as e:
        print(f"  Warning: Could not load real data: {e}")
        print("  Using synthetic data for demonstration...")
        train_loader = create_synthetic_loader(config.training.batch_size, 100)
        val_loader = create_synthetic_loader(config.training.batch_size, 20)
    
    # Create model
    print("\n[2/5] Building Model...")
    model = HybridMedicalTransformer(config.model)
    
    # Count parameters
    total_params = sum(p.numel() for p in model.parameters())
    trainable_params = sum(p.numel() for p in model.parameters() if p.requires_grad)
    print(f"  Total parameters: {total_params:,}")
    print(f"  Trainable parameters: {trainable_params:,}")
    
    # Resume from checkpoint if specified
    if args.resume:
        print(f"\n  Resuming from: {args.resume}")
        checkpoint = torch.load(args.resume, map_location=device)
        model.load_state_dict(checkpoint['model_state_dict'])
    
    # Create trainer
    print("\n[3/5] Setting up Trainer...")
    trainer = AdvancedMedicalTrainer(
        model=model,
        config=config.training,
        device=device
    )
    
    # Train
    print("\n[4/5] Training...")
    print("-" * 60)
    
    try:
        history = trainer.train(
            train_loader=train_loader,
            val_loader=val_loader,
            num_epochs=config.training.epochs
        )
    except KeyboardInterrupt:
        print("\nTraining interrupted by user")
        history = trainer.history
    
    # Save final model
    print("\n[5/5] Saving Model...")
    model_path = exp_dir / 'final_model.pt'
    trainer.save_model(str(model_path))
    
    # Also save in models/trained for easy access
    trained_path = config.paths.trained_dir / 'hybrid_medical_transformer.pt'
    trainer.save_model(str(trained_path))
    
    # Evaluate
    print("\n" + "=" * 60)
    print("FINAL EVALUATION")
    print("=" * 60)
    
    val_results = trainer.validate(val_loader)
    
    # Comprehensive evaluation
    evaluator = ComprehensiveEvaluator(
        y_true=val_results['labels'],
        y_pred=val_results['predictions'],
        y_prob=val_results['probabilities'],
        class_names=config.model.class_names
    )
    
    eval_results = evaluator.evaluate_all()
    
    print(f"\nSummary:")
    print(f"  Accuracy: {eval_results['summary']['overall_accuracy']:.4f}")
    print(f"  F1 Score: {eval_results['summary']['f1_score']:.4f}")
    print(f"  ROC-AUC: {eval_results['summary']['roc_auc']:.4f}")
    print(f"  Calibration: {eval_results['summary']['calibration_quality']}")
    print(f"  Clinical Utility: {eval_results['summary']['clinical_utility']:.4f}")
    print(f"  Production Ready: {'Yes' if eval_results['summary']['production_ready'] else 'No'}")
    
    # Save evaluation results
    with open(exp_dir / 'evaluation_results.json', 'w') as f:
        # Convert numpy types to native Python types
        json.dump(eval_results, f, indent=2, default=lambda x: float(x) if hasattr(x, 'item') else str(x))
    
    # Save training history
    history_data = [vars(m) for m in history]
    with open(exp_dir / 'training_history.json', 'w') as f:
        json.dump(history_data, f, indent=2, default=str)
    
    print("\n" + "=" * 60)
    print("TRAINING COMPLETE")
    print("=" * 60)
    print(f"Model saved to: {model_path}")
    print(f"Results saved to: {exp_dir}")
    
    return eval_results


def create_synthetic_loader(batch_size: int, num_batches: int):
    """Create synthetic data loader for testing"""
    from torch.utils.data import DataLoader, TensorDataset
    
    n_samples = batch_size * num_batches
    
    images = torch.randn(n_samples, 3, 224, 224)
    sensors = torch.randn(n_samples, 7)
    labels = torch.randint(0, 4, (n_samples,))
    
    dataset = TensorDataset(images, sensors, labels)
    
    class SyntheticLoader:
        def __init__(self, dataset, batch_size):
            self.loader = DataLoader(dataset, batch_size=batch_size, shuffle=True)
        
        def __iter__(self):
            for images, sensors, labels in self.loader:
                yield {'image': images, 'sensor': sensors, 'label': labels}
        
        def __len__(self):
            return len(self.loader)
    
    return SyntheticLoader(dataset, batch_size)


if __name__ == '__main__':
    main()
