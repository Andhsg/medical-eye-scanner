"""
Advanced Physics-Based Sensor Simulator
Generates realistic sensor data with physical effects like crosstalk, noise, and temperature drift
"""
import csv
import random
import numpy as np
from pathlib import Path
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple
from enum import Enum
import pandas as pd

import sys
sys.path.insert(0, str(Path(__file__).parent.parent.parent))

from config.settings import get_config


class DiseaseType(Enum):
    ANEMIA = "anemia"
    JAUNDICE = "jaundice"
    CONJUNCTIVITIS = "conjunctivitis"
    NORMAL = "normal"


@dataclass
class SensorParameters:
    """Physical parameters for sensor simulation"""
    noise_level: float = 0.05  # Base noise level (0-1)
    crosstalk_factor: float = 0.15  # Channel crosstalk intensity
    temperature_drift: float = 0.02  # Temperature-induced drift
    sampling_rate: int = 100  # Hz
    resolution_bits: int = 12  # ADC resolution
    
    # Non-linearity parameters
    sensor_nonlinearity: float = 0.03
    saturation_threshold: float = 0.95


@dataclass
class PatientFactors:
    """Patient-specific factors affecting sensor readings"""
    age: int = 40
    skin_tone: int = 3  # Fitzpatrick scale 1-6
    gender: str = "unknown"
    
    # Physiological variations
    oxygen_saturation: float = 0.98
    melanin_index: float = 0.3


class PhysicsBasedSensorSimulator:
    """
    Advanced sensor simulator with realistic physical modeling.
    Simulates: Hemoglobin, Bilirubin estimation, RGB color, SpO2
    """
    
    def __init__(self, 
                 output_file: Optional[str] = None,
                 params: Optional[SensorParameters] = None):
        config = get_config()
        self.output_file = output_file or str(config.data.sensor_data_path)
        self.params = params or SensorParameters()
        
        # Extended headers for more features
        self.headers = [
            'hemoglobin', 'bilirubin_estimate', 
            'R', 'G', 'B',
            'oxygen_saturation', 'skin_tone', 'age',
            'redness_index', 'yellowness_index',
            'measurement_quality', 'label'
        ]
        
        # Medical reference ranges
        self.reference_ranges = {
            'hemoglobin': {'normal': (12.0, 17.0), 'anemia': (5.0, 11.0)},
            'bilirubin': {'normal': (0.1, 1.0), 'jaundice': (2.0, 20.0)},
            'spo2': {'normal': (95, 100), 'low': (85, 94)}
        }
        
        # Crosstalk matrix (RGB channel interference)
        self.crosstalk_matrix = np.array([
            [1.0, 0.08, 0.02],   # R channel receives from G, B
            [0.10, 1.0, 0.05],   # G channel receives from R, B
            [0.03, 0.07, 1.0]    # B channel receives from R, G
        ])
    
    def _apply_crosstalk(self, rgb: np.ndarray) -> np.ndarray:
        """Apply spectral crosstalk between color channels"""
        # Intensify crosstalk based on parameter
        crosstalk = self.crosstalk_matrix * self.params.crosstalk_factor
        np.fill_diagonal(crosstalk, 1.0)
        
        # Apply crosstalk
        rgb_with_crosstalk = np.dot(crosstalk, rgb)
        return np.clip(rgb_with_crosstalk, 0, 255)
    
    def _apply_noise(self, values: np.ndarray) -> np.ndarray:
        """Apply realistic sensor noise (Gaussian + shot noise)"""
        # Gaussian noise (thermal)
        gaussian_noise = np.random.normal(0, self.params.noise_level, values.shape)
        
        # Shot noise (depends on signal level)
        shot_noise = np.random.poisson(np.maximum(values, 1)) - values
        shot_noise = shot_noise * 0.01 * self.params.noise_level
        
        return values + gaussian_noise * values + shot_noise
    
    def _apply_temperature_drift(self, values: np.ndarray) -> np.ndarray:
        """Simulate temperature-induced measurement drift"""
        # Random temperature offset (simulating device warming)
        temp_offset = np.random.uniform(-1, 1) * self.params.temperature_drift
        return values * (1 + temp_offset)
    
    def _apply_quantization(self, values: np.ndarray, max_val: float = 255) -> np.ndarray:
        """Simulate ADC quantization"""
        levels = 2 ** self.params.resolution_bits
        step = max_val / levels
        return np.round(values / step) * step
    
    def _calculate_redness_index(self, r: float, g: float, b: float) -> float:
        """Calculate redness index from RGB (higher = more red/inflamed)"""
        if g + b == 0:
            return 0.5
        return (r - 0.5 * (g + b)) / (r + g + b + 1e-6)
    
    def _calculate_yellowness_index(self, r: float, g: float, b: float) -> float:
        """Calculate yellowness index (higher = more yellow/jaundice)"""
        if b == 0:
            return 0.5
        return (r + g - 2 * b) / (r + g + b + 1e-6)
    
    def generate_sample(self, 
                       condition: str, 
                       severity: float = 0.5,
                       patient: Optional[PatientFactors] = None) -> Dict:
        """
        Generate a single sensor reading with physical effects.
        
        Args:
            condition: Disease type (anemia, jaundice, conjunctivitis, normal)
            severity: Disease severity 0-1 (0=mild, 1=severe)
            patient: Patient-specific factors
        """
        patient = patient or PatientFactors()
        severity = np.clip(severity, 0.1, 0.9)
        
        # Base physiological values based on condition
        if condition == 'anemia':
            # Anemia: Low Hb, pale color (low R relative to normal)
            hb = random.gauss(8.0 + (1 - severity) * 3, 1.0)
            hb = max(5.0, min(hb, 11.5))
            bili = random.gauss(0.6, 0.2)
            
            # Pale conjunctiva: less red, washed out
            base_r = 180 + (1 - severity) * 30
            base_g = 170 + (1 - severity) * 20
            base_b = 170 + (1 - severity) * 20
            
        elif condition == 'jaundice':
            # Jaundice: Normal Hb, high bilirubin, yellow color
            hb = random.gauss(13.5, 1.5)
            bili = random.gauss(3.0 + severity * 10, 2.0)
            bili = max(1.5, min(bili, 25.0))
            
            # Yellow sclera: high R+G, low B
            base_r = 240 - severity * 10
            base_g = 220 - severity * 20
            base_b = 80 + (1 - severity) * 40
            
        elif condition == 'conjunctivitis':
            # Conjunctivitis: Normal Hb, inflamed red eyes
            hb = random.gauss(13.5, 1.5)
            bili = random.gauss(0.6, 0.2)
            
            # Red inflamed eyes: high R, low G and B
            base_r = 220 + severity * 30
            base_g = 100 + (1 - severity) * 50
            base_b = 90 + (1 - severity) * 40
            
        else:  # normal
            # Normal: healthy Hb, normal color
            hb = random.gauss(14.0, 1.2)
            hb = max(12.0, min(hb, 18.0))
            bili = random.gauss(0.5, 0.15)
            
            # Healthy pink conjunctiva
            base_r = 220
            base_g = 160
            base_b = 150
        
        # Apply patient-specific modifications
        # Darker skin tone reduces apparent redness
        skin_modifier = 1.0 - (patient.skin_tone - 3) * 0.05
        base_r *= skin_modifier
        base_g *= skin_modifier
        base_b *= skin_modifier
        
        # Age affects baseline hemoglobin
        if patient.age > 60:
            hb -= random.uniform(0.3, 0.8)
        
        # Create RGB array
        rgb = np.array([base_r, base_g, base_b])
        
        # Add variation
        rgb += np.random.normal(0, 10, 3)
        
        # Apply physical effects
        rgb = self._apply_crosstalk(rgb)
        rgb = self._apply_noise(rgb)
        rgb = self._apply_temperature_drift(rgb)
        rgb = self._apply_quantization(rgb)
        rgb = np.clip(rgb, 0, 255)
        
        # Calculate derived indices
        redness_idx = self._calculate_redness_index(rgb[0], rgb[1], rgb[2])
        yellowness_idx = self._calculate_yellowness_index(rgb[0], rgb[1], rgb[2])
        
        # Measurement quality (affected by noise and saturation)
        quality = 1.0 - self.params.noise_level
        if np.any(rgb > 250):
            quality -= 0.1  # Saturation penalty
        quality = max(0.5, quality)
        
        return {
            'hemoglobin': round(hb, 2),
            'bilirubin_estimate': round(max(0.1, bili), 2),
            'R': int(rgb[0]),
            'G': int(rgb[1]),
            'B': int(rgb[2]),
            'oxygen_saturation': round(patient.oxygen_saturation, 3),
            'skin_tone': patient.skin_tone,
            'age': patient.age,
            'redness_index': round(redness_idx, 4),
            'yellowness_index': round(yellowness_idx, 4),
            'measurement_quality': round(quality, 3),
            'label': condition
        }
    
    def _random_patient(self) -> PatientFactors:
        """Generate random patient factors"""
        return PatientFactors(
            age=random.randint(18, 80),
            skin_tone=random.randint(1, 6),
            gender=random.choice(['male', 'female']),
            oxygen_saturation=random.gauss(0.97, 0.02),
            melanin_index=random.uniform(0.1, 0.8)
        )
    
    def _random_severity(self, condition: str) -> float:
        """Generate realistic severity distribution"""
        if condition == 'normal':
            return 0.0
        # Most cases are mild to moderate
        return np.clip(random.betavariate(2, 5) * 1.5, 0.1, 0.9)
    
    def generate_dataset(self, 
                        num_samples_per_class: int = 2000,
                        balance: bool = True) -> pd.DataFrame:
        """
        Generate a complete training dataset.
        
        Args:
            num_samples_per_class: Samples per disease class
            balance: Whether to balance classes equally
        """
        print(f"Generating {num_samples_per_class} samples per class...")
        
        data = []
        conditions = ['anemia', 'jaundice', 'conjunctivitis', 'normal']
        
        for condition in conditions:
            for i in range(num_samples_per_class):
                patient = self._random_patient()
                severity = self._random_severity(condition)
                
                sample = self.generate_sample(condition, severity, patient)
                data.append(sample)
                
                if (i + 1) % 500 == 0:
                    print(f"  {condition}: {i + 1}/{num_samples_per_class}")
        
        # Shuffle
        random.shuffle(data)
        
        # Convert to DataFrame
        df = pd.DataFrame(data)
        
        # Save to file
        output_path = Path(self.output_file)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        df.to_csv(output_path, index=False)
        
        print(f"Saved {len(df)} samples to {output_path}")
        print(f"Class distribution:\n{df['label'].value_counts()}")
        
        return df
    
    def generate_simple_dataset(self, num_samples: int = 8000) -> None:
        """
        Generate simplified dataset compatible with existing training code.
        Outputs: hemoglobin, R, G, B, label
        """
        print(f"Generating simplified dataset with {num_samples} total samples...")
        
        data = []
        conditions = ['anemia', 'jaundice', 'conjunctivitis', 'normal']
        samples_per_class = num_samples // 4
        
        for condition in conditions:
            for _ in range(samples_per_class):
                patient = self._random_patient()
                severity = self._random_severity(condition)
                sample = self.generate_sample(condition, severity, patient)
                
                # Simplified format for backward compatibility
                data.append([
                    sample['hemoglobin'],
                    sample['R'],
                    sample['G'],
                    sample['B'],
                    sample['label']
                ])
        
        random.shuffle(data)
        
        output_path = Path(self.output_file)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        
        with open(output_path, 'w', newline='') as f:
            writer = csv.writer(f)
            writer.writerow(['hemoglobin', 'R', 'G', 'B', 'label'])
            writer.writerows(data)
        
        print(f"Saved {len(data)} samples to {output_path}")


if __name__ == '__main__':
    # Generate both simple and extended datasets
    simulator = PhysicsBasedSensorSimulator()
    
    # Simple dataset for backward compatibility
    simulator.generate_simple_dataset(num_samples=8000)
    
    # Extended dataset with all features
    extended_path = str(Path(simulator.output_file).parent / "sensor_data_extended.csv")
    simulator_ext = PhysicsBasedSensorSimulator(output_file=extended_path)
    simulator_ext.generate_dataset(num_samples_per_class=2000)
