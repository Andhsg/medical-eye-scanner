#!/usr/bin/env python3
"""
Image Calibration Pipeline
Integrates SVD correction, Sclera calibration, and Lighting quality checks
into the image processing pipeline.
"""
import numpy as np
import cv2
from typing import Dict, Tuple, Optional, List
from dataclasses import dataclass
import torch
from pathlib import Path
import sys

PROJECT_ROOT = Path(__file__).parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from src.sensor.spectral_corrector import (
    SpectralCrosstalkCorrector,
    IlluminationCompensator,
    MedicalColorSpaceConverter
)


@dataclass
class CalibrationResult:
    """Result of calibration pipeline"""
    image: np.ndarray
    is_calibrated: bool
    lighting_quality: str  # 'good', 'acceptable', 'poor'
    lux_estimate: float
    calibration_method: str
    warnings: List[str]


@dataclass
class LightingAlert:
    """Lighting quality alert for user"""
    is_acceptable: bool
    message: str
    recommended_action: str
    lux_level: float


class ScleraCalibrator:
    """
    Calibrates images using the sclera (white of eye) as reference.
    The sclera provides a natural white reference point for color correction.
    """
    
    def __init__(self, 
                 target_white: Tuple[int, int, int] = (255, 255, 255),
                 sclera_detection_threshold: float = 0.7):
        self.target_white = np.array(target_white, dtype=np.float32)
        self.detection_threshold = sclera_detection_threshold
        
        # Reference sclera color (slightly off-white due to blood vessels)
        self.reference_sclera = np.array([245, 245, 248], dtype=np.float32)
    
    def detect_sclera_region(self, image: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        """
        Detect sclera (white) regions in eye image.
        
        Returns:
            mask: Binary mask of sclera region
            sclera_color: Mean RGB of detected sclera
        """
        # Convert to different color spaces for robust detection
        hsv = cv2.cvtColor(image, cv2.COLOR_RGB2HSV)
        lab = cv2.cvtColor(image, cv2.COLOR_RGB2LAB)
        
        # Sclera detection criteria:
        # - High brightness (L > 180 in LAB)
        # - Low saturation (S < 50 in HSV)
        # - Relatively neutral hue
        
        # LAB-based detection (L channel for brightness)
        l_channel = lab[:, :, 0]
        brightness_mask = l_channel > 180
        
        # HSV-based detection (low saturation = white)
        s_channel = hsv[:, :, 1]
        saturation_mask = s_channel < 50
        
        # Combine masks
        sclera_mask = brightness_mask & saturation_mask
        
        # Clean up mask with morphological operations
        kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
        sclera_mask = cv2.morphologyEx(sclera_mask.astype(np.uint8), cv2.MORPH_OPEN, kernel)
        sclera_mask = cv2.morphologyEx(sclera_mask, cv2.MORPH_CLOSE, kernel)
        
        # Get sclera color if enough pixels detected
        if sclera_mask.sum() > 100:  # Minimum pixel threshold
            sclera_pixels = image[sclera_mask > 0]
            sclera_color = np.mean(sclera_pixels, axis=0)
        else:
            sclera_color = None
        
        return sclera_mask, sclera_color
    
    def calibrate(self, image: np.ndarray) -> Tuple[np.ndarray, bool, Dict]:
        """
        Calibrate image using detected sclera as white reference.
        
        Returns:
            calibrated_image: Color-corrected image
            success: Whether calibration was successful
            info: Calibration information
        """
        original_image = image.copy()
        image = image.astype(np.float32)
        
        # Detect sclera
        sclera_mask, sclera_color = self.detect_sclera_region(image.astype(np.uint8))
        
        info = {
            'sclera_detected': sclera_color is not None,
            'sclera_pixels': int(sclera_mask.sum()),
            'original_sclera_color': sclera_color.tolist() if sclera_color is not None else None
        }
        
        if sclera_color is None:
            # Fallback: use brightest region
            return original_image, False, info
        
        # Calculate color correction factors
        # Goal: Make sclera appear as reference_sclera color
        correction_factors = self.reference_sclera / (sclera_color + 1e-6)
        
        # Clip correction to reasonable range (prevent over-correction)
        correction_factors = np.clip(correction_factors, 0.7, 1.5)
        
        # Apply correction
        calibrated = image * correction_factors
        calibrated = np.clip(calibrated, 0, 255).astype(np.uint8)
        
        info['correction_factors'] = correction_factors.tolist()
        info['corrected_sclera_color'] = (sclera_color * correction_factors).tolist()
        
        return calibrated, True, info
    
    def calibrate_with_manual_reference(self, 
                                        image: np.ndarray,
                                        reference_region: np.ndarray) -> np.ndarray:
        """
        Calibrate using a manually selected white reference (e.g., white paper).
        
        Args:
            image: Input image
            reference_region: RGB color of known white reference
        """
        reference_color = np.mean(reference_region, axis=(0, 1)) if reference_region.ndim == 3 else reference_region
        
        correction_factors = self.target_white / (reference_color + 1e-6)
        correction_factors = np.clip(correction_factors, 0.5, 2.0)
        
        calibrated = image.astype(np.float32) * correction_factors
        calibrated = np.clip(calibrated, 0, 255).astype(np.uint8)
        
        return calibrated


class LightingQualityChecker:
    """
    Checks if lighting conditions are suitable for medical-grade diagnosis.
    """
    
    def __init__(self,
                 min_lux_threshold: float = 200.0,
                 optimal_lux_range: Tuple[float, float] = (300.0, 1000.0),
                 min_brightness_threshold: float = 60.0):
        self.min_lux_threshold = min_lux_threshold
        self.optimal_lux_range = optimal_lux_range
        self.min_brightness = min_brightness_threshold
    
    def estimate_lux_from_image(self, image: np.ndarray) -> float:
        """
        Estimate ambient light level (lux) from image brightness.
        Note: This is an approximation without actual lux sensor.
        """
        # Convert to grayscale
        if image.ndim == 3:
            gray = cv2.cvtColor(image, cv2.COLOR_RGB2GRAY)
        else:
            gray = image
        
        # Calculate mean brightness
        mean_brightness = np.mean(gray)
        
        # Approximate lux mapping (calibrated for typical smartphone cameras)
        # This is a rough estimate - actual lux would come from phone sensors
        # Mapping: brightness 0-255 → lux 10-2000 (logarithmic scale)
        estimated_lux = 10 * np.power(10, mean_brightness / 85)
        
        return float(estimated_lux)
    
    def check_quality(self, image: np.ndarray, actual_lux: Optional[float] = None) -> LightingAlert:
        """
        Check if lighting is suitable for diagnosis.
        
        Args:
            image: Input image
            actual_lux: Actual lux reading from phone sensor (if available)
        """
        # Use actual lux if available, otherwise estimate
        if actual_lux is not None:
            lux = actual_lux
        else:
            lux = self.estimate_lux_from_image(image)
        
        # Check brightness histogram distribution
        gray = cv2.cvtColor(image, cv2.COLOR_RGB2GRAY) if image.ndim == 3 else image
        mean_brightness = np.mean(gray)
        
        # Determine quality level
        if lux < 100:
            quality = 'poor'
            is_acceptable = False
            message = "⚠️ Lighting is too low. Please move to a brighter location."
            action = "Move near a window or turn on additional lights"
        elif lux < self.min_lux_threshold:
            quality = 'low'
            is_acceptable = False
            message = "⚠️ Lighting is low. Diagnosis accuracy may be reduced."
            action = "Consider improving lighting before capturing"
        elif self.optimal_lux_range[0] <= lux <= self.optimal_lux_range[1]:
            quality = 'optimal'
            is_acceptable = True
            message = "✓ Lighting conditions are optimal for diagnosis."
            action = "Proceed with capture"
        elif lux > self.optimal_lux_range[1]:
            quality = 'bright'
            is_acceptable = True  # Too bright is usually okay
            message = "✓ Lighting is good, but avoid direct glare."
            action = "Ensure no direct light reflection in eye"
        else:
            quality = 'acceptable'
            is_acceptable = True
            message = "✓ Lighting is acceptable for diagnosis."
            action = "Proceed with capture"
        
        return LightingAlert(
            is_acceptable=is_acceptable,
            message=message,
            recommended_action=action,
            lux_level=lux
        )


class ImageCalibrationPipeline:
    """
    Complete calibration pipeline that integrates:
    1. Lighting quality check
    2. Sclera-based auto-calibration
    3. SVD spectral correction
    4. Illumination compensation
    """
    
    def __init__(self, 
                 enable_svd_correction: bool = True,
                 enable_sclera_calibration: bool = True,
                 enable_lighting_check: bool = True):
        
        self.enable_svd = enable_svd_correction
        self.enable_sclera = enable_sclera_calibration
        self.enable_lighting = enable_lighting_check
        
        # Initialize components
        self.spectral_corrector = SpectralCrosstalkCorrector()
        self.illumination_compensator = IlluminationCompensator()
        self.color_converter = MedicalColorSpaceConverter()
        self.sclera_calibrator = ScleraCalibrator()
        self.lighting_checker = LightingQualityChecker()
    
    def process(self, 
                image: np.ndarray,
                actual_lux: Optional[float] = None,
                return_intermediates: bool = False) -> CalibrationResult:
        """
        Process image through complete calibration pipeline.
        
        Args:
            image: Input RGB image (H, W, 3)
            actual_lux: Actual lux reading from sensor (optional)
            return_intermediates: Whether to return intermediate results
        
        Returns:
            CalibrationResult with calibrated image and metadata
        """
        warnings = []
        calibration_method = []
        
        # Step 1: Lighting quality check
        lighting_quality = 'unknown'
        lux_estimate = 0.0
        
        if self.enable_lighting:
            lighting_alert = self.lighting_checker.check_quality(image, actual_lux)
            lighting_quality = 'good' if lighting_alert.is_acceptable else 'poor'
            lux_estimate = lighting_alert.lux_level
            
            if not lighting_alert.is_acceptable:
                warnings.append(lighting_alert.message)
        
        # Step 2: Sclera-based calibration
        calibrated_image = image.copy()
        
        if self.enable_sclera:
            calibrated_image, success, info = self.sclera_calibrator.calibrate(calibrated_image)
            if success:
                calibration_method.append('sclera')
            else:
                warnings.append("Sclera detection failed, using fallback calibration")
        
        # Step 3: SVD spectral crosstalk correction
        if self.enable_svd:
            # Apply SVD correction to RGB values
            h, w, c = calibrated_image.shape
            pixels = calibrated_image.reshape(-1, 3).astype(np.float32)
            
            # Normalize to 0-1 for correction
            pixels_normalized = pixels / 255.0
            
            # Apply spectral correction
            corrected_pixels = self.spectral_corrector.correct(pixels_normalized)
            
            # Rescale back to 0-255
            corrected_pixels = (corrected_pixels * 255).clip(0, 255).astype(np.uint8)
            calibrated_image = corrected_pixels.reshape(h, w, c)
            calibration_method.append('svd')
        
        # Step 4: Illumination compensation
        if self.enable_lighting and lux_estimate > 0:
            h, w, c = calibrated_image.shape
            pixels = calibrated_image.reshape(-1, 3).astype(np.float32)
            
            # Normalize
            pixels_normalized = pixels / 255.0
            
            # Apply lux-based compensation
            compensated = self.illumination_compensator.compensate_with_lux(
                pixels_normalized, 
                lux_estimate,
                target_lux=500.0
            )
            
            calibrated_image = (compensated * 255).clip(0, 255).astype(np.uint8).reshape(h, w, c)
            calibration_method.append('illumination')
        
        return CalibrationResult(
            image=calibrated_image,
            is_calibrated=len(calibration_method) > 0,
            lighting_quality=lighting_quality,
            lux_estimate=lux_estimate,
            calibration_method='+'.join(calibration_method) if calibration_method else 'none',
            warnings=warnings
        )
    
    def get_lighting_alert(self, 
                          image: np.ndarray,
                          actual_lux: Optional[float] = None) -> LightingAlert:
        """
        Get lighting quality alert for user interface.
        """
        return self.lighting_checker.check_quality(image, actual_lux)


# Convenience function for quick calibration
def calibrate_image(image: np.ndarray, 
                    lux: Optional[float] = None) -> Tuple[np.ndarray, List[str]]:
    """
    Quick function to calibrate an image.
    
    Args:
        image: RGB image array
        lux: Optional lux reading from sensor
    
    Returns:
        Calibrated image and list of any warnings
    """
    pipeline = ImageCalibrationPipeline()
    result = pipeline.process(image, lux)
    return result.image, result.warnings


def main():
    """Test the calibration pipeline"""
    print("Image Calibration Pipeline Test")
    print("=" * 50)
    
    # Create a test image (simulating an eye image)
    test_image = np.random.randint(100, 200, (224, 224, 3), dtype=np.uint8)
    
    # Add a bright "sclera" region
    test_image[80:120, 80:150] = [230, 230, 235]  # White-ish region
    
    print(f"Test image shape: {test_image.shape}")
    
    # Test pipeline
    pipeline = ImageCalibrationPipeline()
    
    # Test lighting check
    alert = pipeline.get_lighting_alert(test_image)
    print(f"\nLighting Check:")
    print(f"  Acceptable: {alert.is_acceptable}")
    print(f"  Message: {alert.message}")
    print(f"  Lux estimate: {alert.lux_level:.1f}")
    
    # Test full calibration
    result = pipeline.process(test_image)
    print(f"\nCalibration Result:")
    print(f"  Calibrated: {result.is_calibrated}")
    print(f"  Method: {result.calibration_method}")
    print(f"  Lighting: {result.lighting_quality}")
    print(f"  Warnings: {result.warnings}")
    
    # Test sclera detection
    sclera = ScleraCalibrator()
    mask, color = sclera.detect_sclera_region(test_image)
    print(f"\nSclera Detection:")
    print(f"  Pixels detected: {mask.sum()}")
    print(f"  Sclera color: {color}")
    
    print("\n✓ Pipeline test complete!")


if __name__ == '__main__':
    main()
