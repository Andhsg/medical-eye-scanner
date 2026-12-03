from ultralytics import YOLO
import os

# Configuration
DATA_YAML = os.environ.get('YOLO_DATA_YAML', 'data/raw/Conjunctivitis_Data/data.yaml')
MODEL_NAME = os.environ.get('YOLO_BASE_MODEL', 'models/pretrained/yolov8n.pt') # Nano model for mobile efficiency
EPOCHS = 5 
IMG_SIZE = 640
PROJECT_DIR = os.environ.get('YOLO_PROJECT_DIR', 'models/trained/yolo_models')

def train_eye_detector():
    print("Initializing YOLOv8 for Eye Region Detection...")
    
    # Load model
    model = YOLO(MODEL_NAME)
    
    # Train
    # This detects specific eye conditions as bounding boxes (e.g., VPE, APE)
    # which effectively acts as an "Eye Region" detector + Initial Diagnosis
    results = model.train(
        data=DATA_YAML,
        epochs=EPOCHS,
        imgsz=IMG_SIZE,
        project=PROJECT_DIR,
        name='eye_region_detector',
        exist_ok=True
    )
    
    print("Training Complete.")
    
    # Export to TFLite for Phase 1 Mobile Prep
    try:
        model.export(format='tflite', int8=True)
        print("Exported to TFLite successfully.")
    except Exception as e:
        print(f"Export failed (likely due to missing dependency): {e}")

if __name__ == '__main__':
    train_eye_detector()
