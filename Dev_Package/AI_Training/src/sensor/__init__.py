# Sensor Processing Module
# Handles spectral correction, calibration, and illumination compensation

from .spectral_corrector import (
    SpectralCrosstalkCorrector,
    SpectralProfile,
    IlluminationCompensator,
    MedicalColorSpaceConverter
)

from .calibration_pipeline import (
    ScleraCalibrator,
    LightingQualityChecker,
    ImageCalibrationPipeline,
    CalibrationResult,
    LightingAlert,
    calibrate_image
)

__all__ = [
    # Spectral correction
    'SpectralCrosstalkCorrector',
    'SpectralProfile',
    'IlluminationCompensator',
    'MedicalColorSpaceConverter',
    # Calibration pipeline
    'ScleraCalibrator',
    'LightingQualityChecker',
    'ImageCalibrationPipeline',
    'CalibrationResult',
    'LightingAlert',
    'calibrate_image'
]
