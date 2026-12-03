#!/usr/bin/env python3
"""
Deployment Optimization Module
Implements quantization, ONNX export, and model optimization for production.
"""
import torch
import torch.nn as nn
import numpy as np
from pathlib import Path
from typing import Dict, Optional, Tuple
import json
import time
import sys

PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))


class DynamicQuantizer:
    """
    Dynamic INT8 quantization for faster CPU inference.
    """
    
    def __init__(self, model: nn.Module):
        self.original_model = model
        self.quantized_model = None
    
    def quantize(self) -> nn.Module:
        """Apply dynamic quantization"""
        self.quantized_model = torch.quantization.quantize_dynamic(
            self.original_model.cpu(),
            {nn.Linear, nn.Conv2d},
            dtype=torch.qint8
        )
        return self.quantized_model
    
    def benchmark(self, 
                  sample_image: torch.Tensor,
                  sample_sensor: torch.Tensor,
                  num_iterations: int = 100) -> Dict:
        """Benchmark original vs quantized model"""
        
        # Move to CPU for fair comparison
        original_cpu = self.original_model.cpu()
        original_cpu.eval()
        
        sample_image = sample_image.cpu()
        sample_sensor = sample_sensor.cpu()
        
        # Benchmark original
        torch.cuda.synchronize() if torch.cuda.is_available() else None
        start = time.perf_counter()
        with torch.no_grad():
            for _ in range(num_iterations):
                _ = original_cpu(sample_image, sample_sensor)
        original_time = (time.perf_counter() - start) / num_iterations * 1000
        
        # Quantize if not already done
        if self.quantized_model is None:
            self.quantize()
        
        # Benchmark quantized
        start = time.perf_counter()
        with torch.no_grad():
            for _ in range(num_iterations):
                _ = self.quantized_model(sample_image, sample_sensor)
        quantized_time = (time.perf_counter() - start) / num_iterations * 1000
        
        speedup = original_time / quantized_time
        
        return {
            'original_ms': original_time,
            'quantized_ms': quantized_time,
            'speedup': speedup,
            'iterations': num_iterations
        }
    
    def save(self, path: str):
        """Save quantized model"""
        if self.quantized_model is not None:
            torch.save({
                'model_state_dict': self.quantized_model.state_dict(),
                'quantization_type': 'dynamic_int8'
            }, path)
            print(f"Quantized model saved to: {path}")


class ONNXExporter:
    """
    Export model to ONNX format for cross-platform deployment.
    """
    
    def __init__(self, model: nn.Module, model_config):
        self.model = model
        self.model_config = model_config
    
    def export(self, 
               output_path: str,
               image_size: Tuple[int, int] = (224, 224),
               sensor_dim: int = 7,
               opset_version: int = 14) -> str:
        """Export model to ONNX format"""
        
        self.model.eval()
        self.model.cpu()
        
        # Create dummy inputs
        dummy_image = torch.randn(1, 3, *image_size)
        dummy_sensor = torch.randn(1, sensor_dim)
        
        # Export
        try:
            torch.onnx.export(
                self.model,
                (dummy_image, dummy_sensor),
                output_path,
                input_names=['image', 'sensor_data'],
                output_names=['logits', 'probabilities', 'prediction'],
                dynamic_axes={
                    'image': {0: 'batch_size'},
                    'sensor_data': {0: 'batch_size'},
                    'logits': {0: 'batch_size'},
                    'probabilities': {0: 'batch_size'},
                    'prediction': {0: 'batch_size'}
                },
                opset_version=opset_version,
                do_constant_folding=True
            )
            print(f"ONNX model exported to: {output_path}")
            return output_path
        except Exception as e:
            print(f"ONNX export failed: {e}")
            # Try simplified export
            return self._export_simplified(output_path, image_size, sensor_dim, opset_version)
    
    def _export_simplified(self, output_path, image_size, sensor_dim, opset_version):
        """Simplified ONNX export wrapper"""
        
        class SimplifiedModel(nn.Module):
            def __init__(self, model):
                super().__init__()
                self.model = model
            
            def forward(self, image, sensor):
                output = self.model(image, sensor)
                return output.logits, output.probabilities
        
        simplified = SimplifiedModel(self.model)
        simplified.eval()
        
        dummy_image = torch.randn(1, 3, *image_size)
        dummy_sensor = torch.randn(1, sensor_dim)
        
        torch.onnx.export(
            simplified,
            (dummy_image, dummy_sensor),
            output_path,
            input_names=['image', 'sensor_data'],
            output_names=['logits', 'probabilities'],
            opset_version=opset_version
        )
        print(f"Simplified ONNX model exported to: {output_path}")
        return output_path
    
    def verify_onnx(self, onnx_path: str) -> bool:
        """Verify ONNX model"""
        try:
            import onnx
            model = onnx.load(onnx_path)
            onnx.checker.check_model(model)
            print("ONNX model verification: PASSED")
            return True
        except ImportError:
            print("onnx package not installed, skipping verification")
            return True
        except Exception as e:
            print(f"ONNX verification failed: {e}")
            return False


class TorchScriptExporter:
    """
    Export model to TorchScript for C++ deployment.
    """
    
    def __init__(self, model: nn.Module):
        self.model = model
    
    def export_traced(self,
                     output_path: str,
                     image_size: Tuple[int, int] = (224, 224),
                     sensor_dim: int = 7) -> str:
        """Export using tracing"""
        
        self.model.eval()
        self.model.cpu()
        
        dummy_image = torch.randn(1, 3, *image_size)
        dummy_sensor = torch.randn(1, sensor_dim)
        
        with torch.no_grad():
            traced = torch.jit.trace(self.model, (dummy_image, dummy_sensor))
        
        traced.save(output_path)
        print(f"TorchScript (traced) model saved to: {output_path}")
        return output_path
    
    def export_scripted(self, output_path: str) -> str:
        """Export using scripting (more flexible)"""
        
        self.model.eval()
        self.model.cpu()
        
        try:
            scripted = torch.jit.script(self.model)
            scripted.save(output_path)
            print(f"TorchScript (scripted) model saved to: {output_path}")
            return output_path
        except Exception as e:
            print(f"Scripting failed: {e}")
            print("Falling back to tracing...")
            return self.export_traced(output_path.replace('.pt', '_traced.pt'))


class ModelOptimizer:
    """
    Complete model optimization pipeline.
    """
    
    def __init__(self, model: nn.Module, config):
        self.model = model
        self.config = config
        self.output_dir = config.paths.trained_dir / 'optimized'
        self.output_dir.mkdir(parents=True, exist_ok=True)
    
    def optimize_all(self,
                    sample_image: torch.Tensor = None,
                    sample_sensor: torch.Tensor = None) -> Dict:
        """Run full optimization pipeline"""
        
        results = {
            'original_size_mb': self._get_model_size(self.model),
            'exports': {},
            'benchmarks': {}
        }
        
        # Default samples
        if sample_image is None:
            sample_image = torch.randn(1, 3, 224, 224)
        if sample_sensor is None:
            sample_sensor = torch.randn(1, 7)
        
        # 1. Dynamic Quantization
        print("\n[1/4] Dynamic Quantization...")
        try:
            quantizer = DynamicQuantizer(self.model)
            quantized_model = quantizer.quantize()
            
            quant_path = self.output_dir / 'model_quantized.pt'
            quantizer.save(str(quant_path))
            
            results['exports']['quantized'] = str(quant_path)
            results['quantized_size_mb'] = self._get_model_size_file(quant_path)
            
            # Benchmark
            bench = quantizer.benchmark(sample_image, sample_sensor, num_iterations=50)
            results['benchmarks']['quantization'] = bench
            print(f"  Speedup: {bench['speedup']:.2f}x")
        except Exception as e:
            print(f"  Quantization failed: {e}")
            results['exports']['quantized'] = None
        
        # 2. TorchScript Export
        print("\n[2/4] TorchScript Export...")
        try:
            ts_exporter = TorchScriptExporter(self.model)
            ts_path = self.output_dir / 'model_traced.pt'
            ts_exporter.export_traced(str(ts_path))
            results['exports']['torchscript'] = str(ts_path)
        except Exception as e:
            print(f"  TorchScript export failed: {e}")
            results['exports']['torchscript'] = None
        
        # 3. ONNX Export
        print("\n[3/4] ONNX Export...")
        try:
            onnx_exporter = ONNXExporter(self.model, self.config.model)
            onnx_path = self.output_dir / 'model.onnx'
            onnx_exporter.export(str(onnx_path))
            onnx_exporter.verify_onnx(str(onnx_path))
            results['exports']['onnx'] = str(onnx_path)
        except Exception as e:
            print(f"  ONNX export failed: {e}")
            results['exports']['onnx'] = None
        
        # 4. Save metadata
        print("\n[4/4] Saving metadata...")
        metadata = {
            'model_info': {
                'name': 'HybridMedicalTransformer',
                'input_image_size': [224, 224],
                'input_sensor_dim': 7,
                'num_classes': self.config.model.num_classes,
                'class_names': list(self.config.model.class_names)
            },
            'optimization_results': results,
            'deployment_info': {
                'recommended_format': 'torchscript',
                'mobile_format': 'onnx',
                'cpu_format': 'quantized'
            }
        }
        
        metadata_path = self.output_dir / 'deployment_metadata.json'
        with open(metadata_path, 'w') as f:
            json.dump(metadata, f, indent=2, default=str)
        
        results['metadata_path'] = str(metadata_path)
        
        return results
    
    def _get_model_size(self, model: nn.Module) -> float:
        """Get model size in MB"""
        param_size = sum(p.nelement() * p.element_size() for p in model.parameters())
        buffer_size = sum(b.nelement() * b.element_size() for b in model.buffers())
        return (param_size + buffer_size) / 1024 / 1024
    
    def _get_model_size_file(self, path: Path) -> float:
        """Get saved model file size in MB"""
        if path.exists():
            return path.stat().st_size / 1024 / 1024
        return 0


def main():
    """Optimize trained model for deployment"""
    from config.settings import get_config
    from src.models.hybrid_model import HybridMedicalTransformer
    
    config = get_config()
    
    # Load model
    model_path = config.paths.trained_dir / 'hybrid_medical_transformer.pt'
    print(f"Loading model from: {model_path}")
    
    checkpoint = torch.load(model_path, map_location='cpu', weights_only=False)
    model = HybridMedicalTransformer(config.model)
    model.load_state_dict(checkpoint['model_state_dict'])
    model.eval()
    
    print(f"Model loaded with {sum(p.numel() for p in model.parameters()):,} parameters")
    
    # Run optimization
    optimizer = ModelOptimizer(model, config)
    results = optimizer.optimize_all()
    
    print("\n" + "="*60)
    print("OPTIMIZATION COMPLETE")
    print("="*60)
    print(f"Original size: {results['original_size_mb']:.2f} MB")
    if results.get('quantized_size_mb'):
        print(f"Quantized size: {results['quantized_size_mb']:.2f} MB")
    print(f"\nExported formats:")
    for fmt, path in results['exports'].items():
        print(f"  {fmt}: {path}")
    
    if 'quantization' in results.get('benchmarks', {}):
        bench = results['benchmarks']['quantization']
        print(f"\nQuantization speedup: {bench['speedup']:.2f}x")
        print(f"  Original: {bench['original_ms']:.2f} ms/inference")
        print(f"  Quantized: {bench['quantized_ms']:.2f} ms/inference")
    
    print(f"\nAll files saved to: {config.paths.trained_dir / 'optimized'}")


if __name__ == '__main__':
    main()
