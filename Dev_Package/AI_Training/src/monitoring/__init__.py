"""
Monitoring Module for Medical Eye Diagnosis
Provides fairness monitoring and bias detection.
"""

from .fairness import (
    FairnessMetrics,
    BiasDetector,
    MedicalFairnessMonitor
)

__all__ = [
    'FairnessMetrics',
    'BiasDetector',
    'MedicalFairnessMonitor'
]
