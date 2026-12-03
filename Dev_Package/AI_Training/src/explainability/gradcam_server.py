#!/usr/bin/env python3
"""
AI inference + GradCAM explainability server for the Medical Eye Scanner app.

Endpoints (served at both "/" and "/eye-api"):
  GET  /health   - model status
  POST /predict  - diagnosis used by the mobile app
  POST /explain  - GradCAM / saliency / modality contributions

Run from the AI_Training folder:
    python src/explainability/gradcam_server.py
Requires models/trained/vision_first_model.pt (see the main README).
Port can be changed with the EYE_API_PORT environment variable (default 8765).
"""
import base64
import io
import sys
from pathlib import Path
from typing import Dict, List, Optional

import numpy as np
import torch
import cv2
from PIL import Image
import os
import time

from fastapi import APIRouter, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import uvicorn

# Add project root to path
PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from config.settings import get_config
from src.training.train_vision_first import VisionFirstModel
from src.explainability.gradcam import MedicalExplainer

# ===== FastAPI App =====
app = FastAPI(
    title="GradCAM Explainability Server",
    description="Real neural network explainability for Desktop Lab",
    version="1.0.0"
)

# Allow CORS for Flutter Desktop
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ===== Global Model State =====
model: Optional[VisionFirstModel] = None
explainer: Optional[MedicalExplainer] = None
device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
config = get_config()


router = APIRouter()
CLASS_NAMES = ['anemia', 'jaundice', 'conjunctivitis', 'normal']


# ===== Request/Response Models =====
class ExplainRequest(BaseModel):
    """Request body for /explain endpoint"""
    image_base64: str  # Base64 encoded image
    sensor_data: List[float]  # [hb, r, g, b, spo2, skin_tone, age]


class ExplainResponse(BaseModel):
    """Response from /explain endpoint"""
    success: bool
    prediction: str
    confidence: float
    gradcam_overlay_base64: str
    attention_heatmap_base64: str
    saliency_map_base64: str
    vision_contribution: float
    sensor_contribution: float
    synergy_effect: float
    most_important_feature: str
    explanation_text: str
    error: Optional[str] = None


# ===== Helper Functions =====
def load_model():
    """Load PyTorch model and create explainer"""
    global model, explainer
    
    model_path = config.paths.trained_dir / "vision_first_model.pt"
    print(f"[GradCAM Server] Loading model from: {model_path}")
    
    if not model_path.exists():
        raise FileNotFoundError(f"Model not found: {model_path}")
    
    checkpoint = torch.load(model_path, map_location=device, weights_only=False)
    
    # Use VisionFirstModel (matches how it was trained)
    model = VisionFirstModel(pretrained=False).to(device)
    model.load_state_dict(checkpoint['model_state_dict'])
    model.eval()
    
    # Create explainer with correct class names
    explainer = MedicalExplainer(model, CLASS_NAMES)
    
    print(f"[GradCAM Server] ✓ Model loaded on {device}")
    return True


def preprocess_image(image_bytes: bytes) -> torch.Tensor:
    """Preprocess image for model input"""
    image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
    image = image.resize((224, 224))
    
    # Convert to tensor and normalize
    img_array = np.array(image).astype(np.float32) / 255.0
    mean = np.array([0.485, 0.456, 0.406])
    std = np.array([0.229, 0.224, 0.225])
    img_array = (img_array - mean) / std
    
    # CHW format
    img_tensor = torch.from_numpy(img_array.transpose(2, 0, 1)).unsqueeze(0).float()
    return img_tensor.to(device)


def numpy_to_base64(arr: np.ndarray, colormap: str = None) -> str:
    """Convert numpy array to base64 PNG"""
    if arr.max() <= 1.0:
        arr = (arr * 255).astype(np.uint8)
    else:
        arr = arr.astype(np.uint8)
    
    if colormap and len(arr.shape) == 2:
        if colormap == 'jet':
            arr = cv2.applyColorMap(arr, cv2.COLORMAP_JET)
            arr = cv2.cvtColor(arr, cv2.COLOR_BGR2RGB)
        elif colormap == 'hot':
            arr = cv2.applyColorMap(arr, cv2.COLORMAP_HOT)
            arr = cv2.cvtColor(arr, cv2.COLOR_BGR2RGB)
    
    img = Image.fromarray(arr)
    buffer = io.BytesIO()
    img.save(buffer, format='PNG')
    return base64.b64encode(buffer.getvalue()).decode('utf-8')


# ===== API Endpoints =====
@app.on_event("startup")
async def startup_event():
    """Load model on server startup"""
    try:
        load_model()
    except Exception as e:
        print(f"[GradCAM Server] ✗ Failed to load model: {e}")


@router.get("/health")
async def health_check():
    """Health check endpoint"""
    return {
        "status": "healthy" if model is not None else "model_not_loaded",
        "device": str(device),
        "model_loaded": model is not None
    }


@router.post("/predict")
async def predict(request: ExplainRequest):
    """Diagnosis endpoint consumed by PytorchInferenceService in the Flutter app."""
    if model is None:
        return {"isSuccess": False, "errorMessage": "Model not loaded"}
    try:
        start = time.time()
        image_tensor = preprocess_image(base64.b64decode(request.image_base64))
        sensor_tensor = torch.tensor([request.sensor_data], dtype=torch.float32).to(device)
        with torch.no_grad():
            out = model(image_tensor, sensor_tensor)
        probs = out['probabilities'][0].cpu().tolist()
        idx = int(np.argmax(probs))
        return {
            "isSuccess": True,
            "prediction": CLASS_NAMES[idx],
            "predictionIndex": idx,
            "confidence": float(probs[idx]),
            "probabilities": probs,
            "inferenceTimeMs": int((time.time() - start) * 1000),
            "isRealModel": True,
            "wasOverridden": False,
            "overrideReason": None,
        }
    except Exception as e:  # noqa: BLE001 - report any failure to the app
        return {"isSuccess": False, "errorMessage": str(e)}


@router.post("/explain", response_model=ExplainResponse)
async def explain(request: ExplainRequest):
    """Generate explainability visualizations for an image"""
    global model, explainer
    
    if model is None or explainer is None:
        return ExplainResponse(
            success=False,
            prediction="",
            confidence=0.0,
            gradcam_overlay_base64="",
            attention_heatmap_base64="",
            saliency_map_base64="",
            vision_contribution=0.0,
            sensor_contribution=0.0,
            synergy_effect=0.0,
            most_important_feature="",
            explanation_text="",
            error="Model not loaded"
        )
    
    try:
        # Decode image
        image_bytes = base64.b64decode(request.image_base64)
        image_tensor = preprocess_image(image_bytes)
        
        # Create sensor tensor
        sensor_tensor = torch.tensor(
            [request.sensor_data], 
            dtype=torch.float32
        ).to(device)
        
        # Generate explanations
        result = explainer.explain(image_tensor, sensor_tensor)
        
        # Convert numpy arrays to base64 images
        gradcam_overlay_b64 = numpy_to_base64(result['gradcam_heatmap'], colormap='jet')
        
        # For the overlay, we need to blend with original
        original = np.array(Image.open(io.BytesIO(image_bytes)).resize((224, 224)))
        heatmap_resized = cv2.resize(
            (result['gradcam_heatmap'] * 255).astype(np.uint8), 
            (224, 224)
        )
        heatmap_colored = cv2.applyColorMap(heatmap_resized, cv2.COLORMAP_JET)
        heatmap_colored = cv2.cvtColor(heatmap_colored, cv2.COLOR_BGR2RGB)
        overlay = cv2.addWeighted(original, 0.5, heatmap_colored, 0.5, 0)
        gradcam_overlay_b64 = numpy_to_base64(overlay)
        
        # Attention heatmap (just the raw heatmap)
        attention_b64 = numpy_to_base64(result['gradcam_heatmap'], colormap='jet')
        
        # Saliency map
        saliency_b64 = numpy_to_base64(result['saliency_map'], colormap='hot')
        
        return ExplainResponse(
            success=True,
            prediction=result['prediction'],
            confidence=result['confidence'],
            gradcam_overlay_base64=gradcam_overlay_b64,
            attention_heatmap_base64=attention_b64,
            saliency_map_base64=saliency_b64,
            vision_contribution=result['modality_analysis']['vision_contribution'],
            sensor_contribution=result['modality_analysis']['sensor_contribution'],
            synergy_effect=result['modality_analysis']['synergy_effect'],
            most_important_feature=result['sensor_analysis']['most_important'],
            explanation_text=result['explanation_text']
        )
        
    except Exception as e:
        print(f"[GradCAM Server] Error: {e}")
        import traceback
        traceback.print_exc()
        return ExplainResponse(
            success=False,
            prediction="",
            confidence=0.0,
            gradcam_overlay_base64="",
            attention_heatmap_base64="",
            saliency_map_base64="",
            vision_contribution=0.0,
            sensor_contribution=0.0,
            synergy_effect=0.0,
            most_important_feature="",
            explanation_text="",
            error=str(e)
        )


# Serve the same routes at the root and under /eye-api (the path the app uses)
app.include_router(router)
app.include_router(router, prefix="/eye-api")


# ===== Main Entry Point =====
if __name__ == "__main__":
    print("=" * 60)
    print("   GradCAM Explainability Server")
    print("   Real Neural Network Visualizations for Desktop Lab")
    print("=" * 60)
    print(f"   Device: {device}")
    port = int(os.environ.get("EYE_API_PORT", "8765"))
    print(f"   Endpoints: http://localhost:{port}/eye-api/{{health,predict,explain}}")
    print("=" * 60)

    uvicorn.run(app, host="0.0.0.0", port=port, log_level="info")
