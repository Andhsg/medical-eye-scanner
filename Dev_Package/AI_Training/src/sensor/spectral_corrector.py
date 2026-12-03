"""
Advanced Spectral Crosstalk Correction System
Corrects for channel interference in color sensors using SVD-based matrix inversion
"""
import numpy as np
from typing import Dict, Tuple, Optional
from dataclasses import dataclass
from scipy import linalg


@dataclass
class SpectralProfile:
    """Spectral response profile for a color sensor"""
    sensor_type: str  # e.g., 'TCS34725', 'AS7341'
    spectral_response: np.ndarray  # (n_channels, n_wavelengths)
    crosstalk_matrix: np.ndarray  # (n_channels, n_channels)
    calibration_date: str = ""
    temperature_coefficients: Dict[str, float] = None


class SpectralCrosstalkCorrector:
    """
    Corrects spectral crosstalk between color channels using SVD-based inversion.
    Essential for accurate color-based medical measurements.
    """
    
    def __init__(self, profile: Optional[SpectralProfile] = None):
        # Default crosstalk matrix based on typical RGB sensors
        if profile is None:
            # Typical smartphone camera crosstalk
            self.crosstalk_matrix = np.array([
                [1.00, 0.08, 0.02],   # R channel
                [0.10, 1.00, 0.05],   # G channel
                [0.03, 0.07, 1.00]    # B channel
            ], dtype=np.float32)
            self.sensor_type = "generic_rgb"
        else:
            self.crosstalk_matrix = profile.crosstalk_matrix
            self.sensor_type = profile.sensor_type
        
        # Compute correction matrix
        self.correction_matrix = self._compute_correction_matrix()
        
        # Temperature correction coefficients (per degree C deviation from 25°C)
        self.temperature_coefficients = {
            'R': -0.001,  # R sensitivity decreases with temperature
            'G': -0.0005,
            'B': 0.0008   # B sensitivity increases slightly
        }
    
    def _compute_correction_matrix(self) -> np.ndarray:
        """
        Compute the crosstalk correction matrix using SVD.
        Goal: Find C such that C @ M ≈ I, where M is the crosstalk matrix.
        """
        # Perform SVD
        U, s, Vh = linalg.svd(self.crosstalk_matrix)
        
        # Compute pseudo-inverse with regularization to prevent noise amplification
        s_inv = np.zeros_like(s)
        threshold = np.max(s) * 1e-6  # Regularization threshold
        
        for i in range(len(s)):
            if s[i] > threshold:
                s_inv[i] = 1.0 / s[i]
        
        # Reconstruct the inverse
        correction = Vh.T @ np.diag(s_inv) @ U.T
        
        # Normalize to preserve overall intensity
        correction = self._normalize_correction_matrix(correction)
        
        return correction.astype(np.float32)
    
    def _normalize_correction_matrix(self, matrix: np.ndarray) -> np.ndarray:
        """Normalize correction matrix to preserve total intensity"""
        # Each row should sum to approximately 1
        row_sums = np.sum(matrix, axis=1, keepdims=True)
        # Avoid division by zero
        row_sums = np.where(row_sums > 0.1, row_sums, 1.0)
        return matrix / row_sums
    
    def correct(self, 
                rgb: np.ndarray, 
                temperature: Optional[float] = None) -> np.ndarray:
        """
        Correct RGB values for crosstalk.
        
        Args:
            rgb: Input RGB values, shape (3,) or (N, 3)
            temperature: Sensor temperature in Celsius (optional)
            
        Returns:
            Corrected RGB values
        """
        rgb = np.asarray(rgb, dtype=np.float32)
        original_shape = rgb.shape
        
        # Handle both single and batch inputs
        if rgb.ndim == 1:
            rgb = rgb.reshape(1, -1)
        
        # Apply temperature correction if provided
        if temperature is not None:
            temp_correction = self._get_temperature_correction(temperature)
            rgb = rgb * temp_correction
        
        # Apply crosstalk correction
        corrected = np.dot(rgb, self.correction_matrix.T)
        
        # Ensure non-negative values (physical constraint)
        corrected = np.maximum(corrected, 0)
        
        # Restore original shape
        if len(original_shape) == 1:
            corrected = corrected.flatten()
        
        return corrected
    
    def _get_temperature_correction(self, temperature: float) -> np.ndarray:
        """Get temperature-based correction factors"""
        reference_temp = 25.0
        temp_diff = temperature - reference_temp
        
        correction = np.array([
            1.0 + self.temperature_coefficients['R'] * temp_diff,
            1.0 + self.temperature_coefficients['G'] * temp_diff,
            1.0 + self.temperature_coefficients['B'] * temp_diff
        ])
        
        return correction
    
    def get_correction_quality(self) -> Dict:
        """Assess the quality of the correction matrix"""
        # Compute residual after correction
        identity = np.eye(3)
        product = self.correction_matrix @ self.crosstalk_matrix
        residual = np.linalg.norm(product - identity, 'fro')
        
        # Condition number (stability indicator)
        condition_number = np.linalg.cond(self.correction_matrix)
        
        return {
            'residual_error': float(residual),
            'condition_number': float(condition_number),
            'is_stable': condition_number < 100,
            'quality_score': max(0, 1 - residual) * (1 if condition_number < 100 else 0.5)
        }


class IlluminationCompensator:
    """
    Compensates for varying illumination conditions.
    Essential for consistent color measurements across different lighting.
    """
    
    def __init__(self):
        # Standard illuminant D65 (daylight)
        self.reference_illuminant = np.array([0.95047, 1.0, 1.08883])
        
        # Common light source color temperatures (Kelvin)
        self.light_sources = {
            'daylight': 6500,
            'fluorescent': 4000,
            'incandescent': 2700,
            'led_warm': 3000,
            'led_cool': 5000
        }
    
    def estimate_illuminant(self, rgb_image: np.ndarray) -> np.ndarray:
        """
        Estimate the scene illuminant using Grey World assumption.
        
        Args:
            rgb_image: RGB image array (H, W, 3) or mean RGB values (3,)
        """
        if rgb_image.ndim == 3:
            # Take mean across spatial dimensions
            mean_rgb = np.mean(rgb_image, axis=(0, 1))
        else:
            mean_rgb = rgb_image
        
        # Normalize
        illuminant = mean_rgb / (np.sum(mean_rgb) + 1e-6)
        return illuminant
    
    def compensate(self, 
                   rgb: np.ndarray, 
                   estimated_illuminant: np.ndarray) -> np.ndarray:
        """
        Apply illumination compensation to normalize colors.
        
        Uses von Kries chromatic adaptation.
        """
        rgb = np.asarray(rgb, dtype=np.float32)
        
        # Compute adaptation matrix
        # Scale each channel by the ratio of reference to estimated illuminant
        scale = self.reference_illuminant / (estimated_illuminant + 1e-6)
        
        # Clip to reasonable range
        scale = np.clip(scale, 0.5, 2.0)
        
        # Apply compensation
        if rgb.ndim == 1:
            compensated = rgb * scale
        else:
            compensated = rgb * scale.reshape(1, -1)
        
        return compensated
    
    def compensate_with_lux(self, 
                           rgb: np.ndarray, 
                           lux_level: float,
                           target_lux: float = 500.0) -> np.ndarray:
        """
        Compensate for brightness differences based on lux measurement.
        
        Args:
            rgb: Input RGB values
            lux_level: Measured ambient light level in lux
            target_lux: Target reference light level
        """
        if lux_level <= 0:
            return rgb
        
        # Compute brightness adjustment
        adjustment = np.sqrt(target_lux / lux_level)
        adjustment = np.clip(adjustment, 0.5, 2.0)
        
        return rgb * adjustment


class MedicalColorSpaceConverter:
    """
    Converts colors to medical-optimized color spaces.
    CIELAB is preferred for medical applications due to perceptual uniformity.
    """
    
    def __init__(self):
        # sRGB to XYZ matrix (D65 illuminant)
        self.rgb_to_xyz = np.array([
            [0.4124564, 0.3575761, 0.1804375],
            [0.2126729, 0.7151522, 0.0721750],
            [0.0193339, 0.1191920, 0.9503041]
        ])
        
        # D65 white point
        self.white_point = np.array([0.95047, 1.0, 1.08883])
    
    def rgb_to_lab(self, rgb: np.ndarray) -> np.ndarray:
        """
        Convert RGB (0-255) to CIELAB.
        
        Returns: (L, a, b) where:
            L: Lightness (0-100)
            a: Green-Red axis (-128 to 127)
            b: Blue-Yellow axis (-128 to 127)
        """
        rgb = np.asarray(rgb, dtype=np.float32)
        
        # Normalize to 0-1
        if rgb.max() > 1:
            rgb = rgb / 255.0
        
        # Linearize sRGB (gamma correction)
        rgb_linear = np.where(
            rgb > 0.04045,
            np.power((rgb + 0.055) / 1.055, 2.4),
            rgb / 12.92
        )
        
        # Convert to XYZ
        if rgb_linear.ndim == 1:
            xyz = np.dot(self.rgb_to_xyz, rgb_linear)
        else:
            xyz = np.dot(rgb_linear, self.rgb_to_xyz.T)
        
        # Normalize by white point
        xyz_normalized = xyz / self.white_point
        
        # Apply LAB transformation
        def f(t):
            delta = 6/29
            return np.where(
                t > delta**3,
                np.power(t, 1/3),
                t / (3 * delta**2) + 4/29
            )
        
        f_xyz = f(xyz_normalized)
        
        if f_xyz.ndim == 1:
            L = 116 * f_xyz[1] - 16
            a = 500 * (f_xyz[0] - f_xyz[1])
            b = 200 * (f_xyz[1] - f_xyz[2])
        else:
            L = 116 * f_xyz[:, 1] - 16
            a = 500 * (f_xyz[:, 0] - f_xyz[:, 1])
            b = 200 * (f_xyz[:, 1] - f_xyz[:, 2])
        
        return np.stack([L, a, b], axis=-1)
    
    def get_medical_features(self, rgb: np.ndarray) -> Dict:
        """
        Extract medically-relevant color features.
        
        Returns dict with:
            - lab: L, a, b values
            - redness_index: Indicator of inflammation/vascularity
            - yellowness_index: Indicator of jaundice
            - paleness_index: Indicator of anemia
        """
        lab = self.rgb_to_lab(rgb)
        
        if lab.ndim == 1:
            L, a, b = lab
        else:
            L, a, b = lab[:, 0], lab[:, 1], lab[:, 2]
        
        # Redness: positive 'a' value
        redness = np.clip(a / 50, 0, 1)
        
        # Yellowness: positive 'b' value relative to typical sclera
        yellowness = np.clip((b - 5) / 30, 0, 1)
        
        # Paleness: high L with low a (lacking red)
        paleness = np.clip((L - 80) / 20 * (1 - a/20), 0, 1)
        
        return {
            'L': L,
            'a': a,
            'b': b,
            'redness_index': redness,
            'yellowness_index': yellowness,
            'paleness_index': paleness
        }
