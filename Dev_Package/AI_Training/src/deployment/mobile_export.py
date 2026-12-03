#!/usr/bin/env python3
"""
Mobile Deployment Export Module
Exports models to TFLite and ONNX formats with Float16 quantization.
Optimized for Cross-Modal Attention layer stability.
"""
import torch
import torch.nn as nn
import numpy as np
from pathlib import Path
from typing import Dict, Tuple, Optional
import sys
import os
import time

PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))


class ModelWrapper(nn.Module):
    """
    Wrapper for HybridMedicalTransformer that returns simple tensors.
    Required for TorchScript and ONNX export.
    """
    
    def __init__(self, model):
        super().__init__()
        self.model = model
    
    def forward(self, image: torch.Tensor, sensor: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """
        Forward pass returning simple tensors.
        
        Returns:
            logits: Raw class scores (batch, num_classes)
            probabilities: Softmax probabilities (batch, num_classes)
            prediction: Predicted class indices (batch,)
        """
        output = self.model(image, sensor)
        return output.logits, output.probabilities, output.prediction.float()


class Float16Quantizer:
    """
    Float16 quantization for model deployment.
    More stable than INT8 for attention layers.
    """
    
    def __init__(self, model: nn.Module):
        self.model = model
        self.original_dtype = next(model.parameters()).dtype
    
    def quantize(self) -> nn.Module:
        """Convert model to Float16"""
        model_fp16 = self.model.half()
        return model_fp16
    
    def quantize_and_save(self, save_path: str) -> Dict:
        """Quantize and save model"""
        model_fp16 = self.quantize()
        
        # Save model state
        torch.save({
            'model_state_dict': model_fp16.state_dict(),
            'dtype': 'float16',
            'timestamp': time.strftime('%Y%m%d_%H%M%S')
        }, save_path)
        
        # Get size comparison
        original_size = sum(p.numel() * p.element_size() for p in self.model.parameters())
        fp16_size = sum(p.numel() * 2 for p in model_fp16.parameters())  # 2 bytes for FP16
        
        return {
            'original_size_mb': original_size / (1024 * 1024),
            'fp16_size_mb': fp16_size / (1024 * 1024),
            'compression_ratio': original_size / fp16_size,
            'save_path': save_path
        }


class TFLiteExporter:
    """
    Export PyTorch model to TensorFlow Lite format.
    Uses ONNX as intermediate format.
    """
    
    def __init__(self, model: nn.Module, input_shapes: Dict[str, Tuple]):
        """
        Args:
            model: PyTorch model (should be wrapped with ModelWrapper)
            input_shapes: Dict with 'image' and 'sensor' input shapes
        """
        self.model = model
        self.input_shapes = input_shapes
    
    def export_to_onnx(self, onnx_path: str) -> bool:
        """Export model to ONNX format using legacy exporter"""
        try:
            # Create dummy inputs
            batch_size = 1
            image_input = torch.randn(batch_size, *self.input_shapes['image'])
            sensor_input = torch.randn(batch_size, *self.input_shapes['sensor'])
            
            # Ensure model is in FP32 and eval mode
            model = self.model.float()
            model.eval()
            
            # Use legacy ONNX export for better compatibility
            with torch.no_grad():
                torch.onnx.export(
                    model,
                    (image_input, sensor_input),
                    onnx_path,
                    input_names=['image', 'sensor'],
                    output_names=['logits', 'probabilities', 'prediction'],
                    dynamic_axes={
                        'image': {0: 'batch_size'},
                        'sensor': {0: 'batch_size'},
                        'logits': {0: 'batch_size'},
                        'probabilities': {0: 'batch_size'},
                        'prediction': {0: 'batch_size'}
                    },
                    opset_version=13,  # Minimum for aten::unflatten, IR v8 compatible with onnxruntime
                    do_constant_folding=True,
                    export_params=True,
                    dynamo=False  # Use legacy exporter
                )
            
            # Verify the ONNX model
            import onnx
            onnx_model = onnx.load(onnx_path)
            onnx.checker.check_model(onnx_model)
            
            file_size = os.path.getsize(onnx_path) / (1024 * 1024)
            print(f"✓ ONNX model saved to: {onnx_path}")
            print(f"  Size: {file_size:.2f} MB")
            return True
            
        except Exception as e:
            print(f"✗ ONNX export failed: {e}")
            import traceback
            traceback.print_exc()
            return False
    
    def export_to_tflite(self, 
                        onnx_path: str, 
                        tflite_path: str,
                        quantize_float16: bool = True) -> bool:
        """
        Convert ONNX model to TFLite.
        
        Args:
            onnx_path: Path to ONNX model
            tflite_path: Output TFLite path
            quantize_float16: Use Float16 quantization (recommended for attention)
        """
        try:
            import onnx
            from onnx_tf.backend import prepare
            import tensorflow as tf
            
            # Load ONNX model
            onnx_model = onnx.load(onnx_path)
            
            # Convert to TensorFlow
            tf_rep = prepare(onnx_model)
            
            # Save as SavedModel
            saved_model_path = onnx_path.replace('.onnx', '_saved_model')
            tf_rep.export_graph(saved_model_path)
            
            # Convert to TFLite
            converter = tf.lite.TFLiteConverter.from_saved_model(saved_model_path)
            
            if quantize_float16:
                # Float16 quantization (stable for attention layers)
                converter.optimizations = [tf.lite.Optimize.DEFAULT]
                converter.target_spec.supported_types = [tf.float16]
            
            tflite_model = converter.convert()
            
            # Save TFLite model
            with open(tflite_path, 'wb') as f:
                f.write(tflite_model)
            
            print(f"✓ TFLite model saved to: {tflite_path}")
            print(f"  Size: {len(tflite_model) / (1024*1024):.2f} MB")
            
            return True
            
        except ImportError as e:
            print(f"✗ TFLite export requires additional packages: {e}")
            print("  Install with: pip install onnx onnx-tf tensorflow")
            return False
        except Exception as e:
            print(f"✗ TFLite export failed: {e}")
            return False


class MobileDeploymentExporter:
    """
    Complete mobile deployment exporter.
    Handles Float16 quantization, ONNX, and TFLite export.
    """
    
    def __init__(self, 
                 model_path: str,
                 output_dir: str = None):
        """
        Args:
            model_path: Path to trained PyTorch model checkpoint
            output_dir: Output directory for exported models
        """
        from config.settings import get_config
        from src.models.hybrid_model import HybridMedicalTransformer
        
        self.config = get_config()
        self.model_path = Path(model_path)
        self.output_dir = Path(output_dir) if output_dir else self.config.paths.trained_dir / 'mobile'
        self.output_dir.mkdir(parents=True, exist_ok=True)
        
        # Load model
        print(f"Loading model from: {self.model_path}")
        checkpoint = torch.load(self.model_path, map_location='cpu', weights_only=False)
        
        self.model = HybridMedicalTransformer(self.config.model)
        self.model.load_state_dict(checkpoint['model_state_dict'])
        self.model.eval()
        
        # Create wrapped model for export
        self.wrapped_model = ModelWrapper(self.model)
        
        # Input shapes
        self.input_shapes = {
            'image': (3, 224, 224),  # CHW format
            'sensor': (7,)  # 7 sensor features
        }
    
    def export_float16(self) -> Dict:
        """Export Float16 quantized model"""
        print("\n" + "="*50)
        print("FLOAT16 QUANTIZATION")
        print("="*50)
        
        save_path = self.output_dir / 'model_float16.pt'
        
        quantizer = Float16Quantizer(self.wrapped_model)
        result = quantizer.quantize_and_save(str(save_path))
        
        print(f"✓ Float16 model exported")
        print(f"  Original: {result['original_size_mb']:.2f} MB")
        print(f"  Float16: {result['fp16_size_mb']:.2f} MB")
        print(f"  Compression: {result['compression_ratio']:.2f}x")
        
        return result
    
    def export_onnx(self) -> str:
        """Export to ONNX format"""
        print("\n" + "="*50)
        print("ONNX EXPORT")
        print("="*50)
        
        onnx_path = self.output_dir / 'model.onnx'
        
        exporter = TFLiteExporter(self.wrapped_model, self.input_shapes)
        success = exporter.export_to_onnx(str(onnx_path))
        
        if success:
            return str(onnx_path)
        return None
    
    def export_tflite(self, onnx_path: str = None) -> str:
        """Export to TFLite format with Float16 quantization"""
        print("\n" + "="*50)
        print("TFLITE EXPORT (Float16)")
        print("="*50)
        
        if onnx_path is None:
            onnx_path = str(self.output_dir / 'model.onnx')
        
        tflite_path = self.output_dir / 'model_float16.tflite'
        
        exporter = TFLiteExporter(self.wrapped_model, self.input_shapes)
        success = exporter.export_to_tflite(
            str(onnx_path), 
            str(tflite_path),
            quantize_float16=True
        )
        
        if success:
            return str(tflite_path)
        return None
    
    def export_all(self) -> Dict:
        """Run complete export pipeline"""
        results = {
            'float16': None,
            'onnx': None,
            'tflite': None,
            'output_dir': str(self.output_dir)
        }
        
        # Float16 quantization
        try:
            results['float16'] = self.export_float16()
        except Exception as e:
            print(f"✗ Float16 export failed: {e}")
        
        # ONNX export
        try:
            results['onnx'] = self.export_onnx()
        except Exception as e:
            print(f"✗ ONNX export failed: {e}")
        
        # TFLite export (requires ONNX)
        if results['onnx']:
            try:
                results['tflite'] = self.export_tflite(results['onnx'])
            except Exception as e:
                print(f"✗ TFLite export failed: {e}")
        
        return results


def main():
    """Run mobile deployment export"""
    from config.settings import get_config
    
    config = get_config()
    model_path = config.paths.trained_dir / 'hybrid_medical_transformer.pt'
    
    print("="*60)
    print("MOBILE DEPLOYMENT EXPORTER")
    print("="*60)
    
    exporter = MobileDeploymentExporter(str(model_path))
    results = exporter.export_all()
    
    print("\n" + "="*60)
    print("EXPORT SUMMARY")
    print("="*60)
    print(f"Output directory: {results['output_dir']}")
    print(f"Float16: {'✓' if results['float16'] else '✗'}")
    print(f"ONNX: {'✓' if results['onnx'] else '✗'}")
    print(f"TFLite: {'✓' if results['tflite'] else '✗'}")


if __name__ == '__main__':
    main()
