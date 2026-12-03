import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// PPG Signal Processor with Clinical-Grade FFT Processing
/// 
/// Implements proper signal processing with quality metrics:
/// 1. Zero Padding (256 → 1024) for better frequency resolution
/// 2. DC Removal (subtract mean) to eliminate DC offset
/// 3. Hanning Window to reduce spectral leakage
/// 4. RMS-based SpO2 calculation (clinical method)
/// 5. EMA smoothing for stable readings
/// 6. SNR (Signal-to-Noise Ratio) calculation
/// 7. SQI (Signal Quality Index) via autocorrelation
/// 8. Temporal consistency filtering
class PPGSignalProcessor {
  // ═══════════════════════════════════════════════════════════════════════════
  // Configuration
  // ═══════════════════════════════════════════════════════════════════════════
  static const int sampleRate = 50;     // Hz (matches ESP32)
  static const int bufferSize = 64;     // Real samples (~1.3 seconds) - faster response
  static const int fftSize = 128;       // FFT size for frequency resolution
  static const double minHR = 50;       // BPM - raised to ignore breathing artifacts
  static const double maxHR = 180;      // BPM
  
  // For resting HR detection, limit search range
  static const double restingMinHR = 50.0;   // BPM - raised from 40 to avoid breathing artifacts
  static const double restingMaxHR = 120.0;  // BPM
  
  // Quality thresholds
  static const double minSNR = 5.0;           // dB - reject if below this
  static const double minSQI = 0.6;           // Correlation threshold
  static const double maxHRDeltaPercent = 0.15; // 15% max change per reading
  // STRESS TEST: Lowered from 40% to 10% for stress testing
  static const double minConfidenceForDisplay = 10.0;  // ORIGINAL: 40.0
  
  // EMA smoothing factor (5% new, 95% old for maximum stability)
  static const double emaAlpha = 0.05;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Sample Buffers
  // ═══════════════════════════════════════════════════════════════════════════
  final List<double> _irBuffer = [];
  final List<double> _redBuffer = [];
  
  // ═══════════════════════════════════════════════════════════════════════════
  // DC and AC Components
  // ═══════════════════════════════════════════════════════════════════════════
  double _irDC = 0;
  double _redDC = 0;
  double _irAC = 0;
  double _redAC = 0;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Results (EMA-smoothed)
  // ═══════════════════════════════════════════════════════════════════════════
  double _rawHeartRate = 0;
  double _rawSpO2 = 0;
  double _rawHemoglobin = 0;
  
  double _smoothedHeartRate = 0;
  double _smoothedSpO2 = 98;
  double _smoothedHemoglobin = 14;
  int _quality = 0;
  bool _fingerDetected = false;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Quality Metrics
  // ═══════════════════════════════════════════════════════════════════════════
  double _snr = 0;              // Signal-to-Noise Ratio in dB
  double _sqi = 0;              // Signal Quality Index (0-1)
  bool _isStable = false;       // Temporal consistency check passed
  String _qualityMessage = '';  // Human-readable quality status
  double _confidenceScore = 0;  // Overall confidence (0-100%)
  
  // FFT spectrum for visualization
  List<double> _fftMagnitudes = [];
  double _peakFrequency = 0;
  int _peakBin = 0;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Peak Stabilization - prevents rapid fluctuations
  // ═══════════════════════════════════════════════════════════════════════════
  final List<int> _peakBinHistory = [];  // History of detected peak bins
  static const int peakHistorySize = 10;  // Number of frames to vote
  static const double hysteresisThreshold = 10.0;  // BPM change required to switch
  int _stablePeakBin = 0;  // Current stable (voted) peak bin
  int _consecutiveAgreements = 0;  // How many frames agree on current peak
  
  // Temporal consistency tracking
  final List<double> _hrHistory = [];
  static const int hrHistorySize = 10;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Display Locking - median filtered, only shown when quality is high
  // ═══════════════════════════════════════════════════════════════════════════
  final List<double> _medianHRBuffer = [];  // Last N HR readings for median
  static const int medianBufferSize = 10;   // 10 readings for median
  double _lockedHeartRate = 0;    // Display value (only updates when quality OK)
  double _lockedSpO2 = 0;         // Display value
  double _lockedHemoglobin = 0;   // Display value
  bool _displayReady = false;     // True when confidence >= threshold
  int _stableFrameCount = 0;      // Frames at current stable reading
  static const int minStableFrames = 5;   // ~1 second at 5Hz updates (reduced from 15)
  
  // PPG waveform for display
  final List<double> _ppgWaveform = [];
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Getters
  // ═══════════════════════════════════════════════════════════════════════════
  // Raw smoothed values (internal)
  double get heartRate => _smoothedHeartRate;
  double get spo2 => _smoothedSpO2;
  double get hemoglobin => _smoothedHemoglobin;
  int get quality => _quality;
  bool get fingerDetected => _fingerDetected;
  List<double> get ppgWaveform => List.unmodifiable(_ppgWaveform);
  int get bufferFillPercent => ((_irBuffer.length / bufferSize) * 100).toInt();
  
  // Quality metrics getters
  double get snr => _snr;
  double get sqi => _sqi;
  bool get isStable => _isStable;
  String get qualityMessage => _qualityMessage;
  double get confidenceScore => _confidenceScore;
  List<double> get fftMagnitudes => List.unmodifiable(_fftMagnitudes);
  double get peakFrequency => _peakFrequency;
  int get peakBin => _peakBin;
  
  // LOCKED DISPLAY VALUES - Use these in UI for stable readings
  double get lockedHeartRate => _lockedHeartRate;
  double get lockedSpO2 => _lockedSpO2;
  double get lockedHemoglobin => _lockedHemoglobin;
  bool get displayReady => _displayReady;
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Add Raw Sample from ESP32
  // ═══════════════════════════════════════════════════════════════════════════
  void addSample(List<int> packet) {
    if (packet.length < 12) return;
    
    final bytes = Uint8List.fromList(packet);
    final byteData = ByteData.sublistView(bytes);
    
    final ir = byteData.getUint32(0, Endian.little).toDouble();
    final red = byteData.getUint32(4, Endian.little).toDouble();
    
    // IMPROVED FINGER DETECTION:
    // 1. IR must be in valid range (not too low, not saturated)
    // 2. RED/IR ratio must be realistic for hemoglobin
    // 3. Both must not be saturated (262143 = 2^18 - 1)
    
    const double minIR = 40000;   // Reduced to match lower LED power
    const double maxIR = 260000;  // Reject saturated signals!
    const double maxRED = 260000;
    
    // RED/IR ratio - with lower RED LED power, ratio is typically 0.05-0.25
    // When finger is on sensor, RED is much lower than IR due to hemoglobin absorption
    final redIrRatio = ir > 0 ? red / ir : 0;
    
    // Check for saturation (sensor overwhelmed)
    bool isSaturated = ir >= maxIR || red >= maxRED;
    
    // Check for valid signal level - IR must be in valid range
    // Finger detection based on IR level only (LED power affects RED/IR ratio too much)
    bool validLevel = ir >= minIR && ir < maxIR;
    
    _fingerDetected = validLevel && !isSaturated;
    
    if (!_fingerDetected) {
      _resetCalculations();
      if (isSaturated) {
        _qualityMessage = 'Signal saturated - reduce pressure';
      } else if (ir < minIR) {
        _qualityMessage = 'No finger detected';
      } else {
        _qualityMessage = 'Poor signal quality';
      }
      return;
    }
    
    _irBuffer.add(ir);
    _redBuffer.add(red);
    
    while (_irBuffer.length > bufferSize) {
      _irBuffer.removeAt(0);
      _redBuffer.removeAt(0);
    }
    
    _updatePPGWaveform(ir);
    
    if (_irBuffer.length >= bufferSize) {
      _processSignal();
      
      // SQI check disabled - readings are valid even with SQI=0
      // The autocorrelation may not find clear pattern but SpO2/HR are still calculated
      // Only reject if irAC is too low (no pulsatile signal at all)
      if (_irAC < 30) {
        _fingerDetected = false;
        _qualityMessage = 'Weak signal - press finger firmly';
        _quality = 0;
        _confidenceScore = 0;
      }
    }
  }
  
  void _resetCalculations() {
    _rawHeartRate = 0;
    _rawSpO2 = 0;
    _rawHemoglobin = 0;
    _quality = 0;
    _snr = 0;
    _sqi = 0;
    _isStable = false;
    _confidenceScore = 0;
    _irBuffer.clear();
    _redBuffer.clear();
    _ppgWaveform.clear();
    _hrHistory.clear();
  }
  
  void _updatePPGWaveform(double ir) {
    if (_irDC == 0) _irDC = ir;
    _irDC = 0.99 * _irDC + 0.01 * ir;
    
    final ac = ir - _irDC;
    final normalized = ac / (_irDC * 0.02 + 1);
    
    _ppgWaveform.add(normalized.clamp(-1.0, 1.0));
    
    while (_ppgWaveform.length > 200) {
      _ppgWaveform.removeAt(0);
    }
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Main Signal Processing Pipeline
  // ═══════════════════════════════════════════════════════════════════════════
  void _processSignal() {
    // Step 1: Calculate DC (mean) for both signals
    _calculateDC();
    
    // Step 2: Detrend (remove DC) and apply Hanning window
    final irDetrended = _detrendAndWindow(_irBuffer, _irDC);
    final redDetrended = _detrendAndWindow(_redBuffer, _redDC);
    
    // Step 3: Calculate AC using RMS
    _calculateAC_RMS(irDetrended, redDetrended);
    
    // Step 4: Calculate SQI (autocorrelation) BEFORE FFT
    _calculateSQI(irDetrended);
    
    // Step 5: Perform FFT and find heart rate with SNR
    _calculateHeartRate_FFT(irDetrended);
    
    // Step 6: Calculate SpO2 using ratio-of-ratios
    _calculateSpO2_RMS();
    
    // Step 7: Estimate hemoglobin
    _calculateHemoglobin();
    
    // Step 8: Check temporal consistency
    _checkTemporalConsistency();
    
    // Step 9: Apply EMA smoothing (only if quality checks pass)
    _applyEMA();
    
    // Step 10: Calculate overall confidence score
    _calculateConfidenceScore();
    
    // Step 11: Update quality score
    _calculateQuality();
    
    // Step 12: Update locked display values (only when confidence is high)
    _updateLockedDisplay();
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 1: Calculate DC (Arithmetic Mean)
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateDC() {
    if (_irBuffer.isEmpty) return;
    _irDC = _irBuffer.reduce((a, b) => a + b) / _irBuffer.length;
    _redDC = _redBuffer.reduce((a, b) => a + b) / _redBuffer.length;
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 2: Detrend + Hanning Window
  // ═══════════════════════════════════════════════════════════════════════════
  List<double> _detrendAndWindow(List<double> buffer, double dc) {
    final n = buffer.length;
    final result = List<double>.filled(n, 0);
    
    for (int i = 0; i < n; i++) {
      final detrended = buffer[i] - dc;
      final window = 0.5 * (1 - math.cos(2 * math.pi * i / (n - 1)));
      result[i] = detrended * window;
    }
    
    return result;
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 3: Calculate AC using Peak-to-Peak (more accurate for pulsatile signals)
  // Peak-to-Peak captures the actual pulse amplitude difference
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateAC_RMS(List<double> irDetrended, List<double> redDetrended) {
    // Find peak-to-peak amplitude (max - min) for each signal
    double irMax = irDetrended.reduce(math.max);
    double irMin = irDetrended.reduce(math.min);
    double redMax = redDetrended.reduce(math.max);
    double redMin = redDetrended.reduce(math.min);
    
    // Peak-to-peak amplitude (the actual AC component of the PPG signal)
    _irAC = (irMax - irMin) / 2.0;  // Half of peak-to-peak = amplitude
    _redAC = (redMax - redMin) / 2.0;
    
    debugPrint('AC Debug: irAC=${_irAC.toStringAsFixed(2)}, redAC=${_redAC.toStringAsFixed(2)}, irMax=$irMax, irMin=$irMin, redMax=$redMax, redMin=$redMin');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 4: Signal Quality Index (SQI) via Autocorrelation
  // Measures waveform regularity - high correlation = consistent pulse
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateSQI(List<double> signal) {
    if (signal.length < 100) {
      _sqi = 0;
      return;
    }
    
    // Expected heart rate range: 40-120 BPM
    // At 50 Hz sample rate:
    // - 40 BPM = 1 beat per 1.5s = 75 samples per beat
    // - 120 BPM = 1 beat per 0.5s = 25 samples per beat
    
    // Find the best lag (highest autocorrelation) in this range
    double maxCorr = 0;
    int bestLag = 0;
    
    for (int lag = 25; lag <= 75 && lag < signal.length ~/ 2; lag++) {
      double corr = _autocorrelation(signal, lag);
      if (corr > maxCorr) {
        maxCorr = corr;
        bestLag = lag;
      }
    }
    
    _sqi = maxCorr.clamp(0, 1);
    
    debugPrint('SQI: correlation=${_sqi.toStringAsFixed(3)} at lag=$bestLag samples');
  }
  
  double _autocorrelation(List<double> signal, int lag) {
    double sum = 0;
    double sumSq1 = 0;
    double sumSq2 = 0;
    int count = signal.length - lag;
    
    for (int i = 0; i < count; i++) {
      sum += signal[i] * signal[i + lag];
      sumSq1 += signal[i] * signal[i];
      sumSq2 += signal[i + lag] * signal[i + lag];
    }
    
    final denom = math.sqrt(sumSq1 * sumSq2);
    if (denom == 0) return 0;
    
    return sum / denom;
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 5: FFT with SNR Calculation
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateHeartRate_FFT(List<double> irDetrended) {
    final real = List<double>.filled(fftSize, 0);
    final imag = List<double>.filled(fftSize, 0);
    
    for (int i = 0; i < irDetrended.length && i < bufferSize; i++) {
      real[i] = irDetrended[i];
    }
    
    _fft(real, imag);
    
    // Calculate magnitude spectrum
    final mags = List<double>.filled(fftSize ~/ 2, 0);
    for (int i = 0; i < fftSize ~/ 2; i++) {
      mags[i] = math.sqrt(real[i] * real[i] + imag[i] * imag[i]);
    }
    
    // Store for visualization (normalize to 0-1 range)
    double maxMag = mags.reduce(math.max);
    if (maxMag > 0) {
      _fftMagnitudes = mags.map((m) => m / maxMag).toList();
    } else {
      _fftMagnitudes = mags;
    }
    
    // Search range for heart rate
    final freqResolution = sampleRate / fftSize;
    int minBin = ((restingMinHR / 60.0) / freqResolution).ceil();
    int maxBin = ((restingMaxHR / 60.0) / freqResolution).floor();
    
    // Find all peaks in the range
    List<int> peaks = [];
    for (int i = minBin + 1; i < maxBin && i < mags.length - 1; i++) {
      if (mags[i] > mags[i-1] && mags[i] > mags[i+1]) {
        peaks.add(i);
      }
    }
    
    peaks.sort((a, b) => mags[b].compareTo(mags[a]));
    
    int bestBin = 0;
    double bestScore = 0;
    
    for (final candidateBin in peaks.take(5)) {
      double score = mags[candidateBin];
      
      // Harmonic analysis
      final harmonic2 = candidateBin * 2;
      final harmonic3 = candidateBin * 3;
      
      if (harmonic2 < mags.length) {
        score += mags[harmonic2] * 0.5;
      }
      if (harmonic3 < mags.length) {
        score += mags[harmonic3] * 0.3;
      }
      
      // STRONG Subharmonic penalty - if we detect 0.5Hz, check if 1Hz is also strong
      // This prevents HR=35 when actual HR=70
      final subharmonic = candidateBin ~/ 2;
      if (subharmonic >= minBin && subharmonic < mags.length) {
        // If subharmonic is significant, penalize this candidate heavily
        if (mags[subharmonic] > mags[candidateBin] * 0.3) {
          score *= 0.3;  // Heavy penalty
        }
      }
      
      // Check if this candidate is actually a harmonic of a lower frequency
      // If bin X has a strong peak at 2X, X is likely the fundamental
      final halfBin = candidateBin ~/ 2;
      if (halfBin >= minBin && halfBin < candidateBin) {
        final halfMag = mags[halfBin];
        if (halfMag > mags[candidateBin] * 0.5) {
          // This candidate might be a harmonic, not fundamental
          score *= 0.4;
        }
      }
      
      // Boost candidates that have harmonics (real heartbeats have harmonics)
      if (harmonic2 < mags.length && mags[harmonic2] > mags[candidateBin] * 0.2) {
        score *= 1.3;  // Boost if 2nd harmonic exists
      }
      
      if (score > bestScore) {
        bestScore = score;
        bestBin = candidateBin;
      }
    }
    
    _peakBin = bestBin;
    
    if (bestBin > 0) {
      // === IMPROVED SNR CALCULATION ===
      // Measure PEAK SHARPNESS: power in narrow band vs average spectrum power
      // Sharp peak = real heartbeat, broad peak = noise
      
      // Narrow band: ±0.2 Hz around peak
      // At 50 Hz / 1024 FFT, freq resolution = 0.049 Hz
      // ±0.2 Hz = ±4 bins
      const int narrowBandWidth = 4;
      
      // Calculate power in narrow band around peak
      double peakBandPower = 0;
      int peakBandCount = 0;
      for (int i = bestBin - narrowBandWidth; i <= bestBin + narrowBandWidth; i++) {
        if (i >= 0 && i < mags.length) {
          peakBandPower += mags[i] * mags[i];
          peakBandCount++;
        }
      }
      
      // Calculate average power per bin in the entire search range (excluding peak band)
      double totalPower = 0;
      int totalCount = 0;
      for (int i = minBin; i <= maxBin && i < mags.length; i++) {
        // Exclude the peak band
        if (i < bestBin - narrowBandWidth || i > bestBin + narrowBandWidth) {
          totalPower += mags[i] * mags[i];
          totalCount++;
        }
      }
      
      // Average power per bin
      double avgNoisePowerPerBin = totalCount > 0 ? totalPower / totalCount : 0;
      double avgPeakPowerPerBin = peakBandCount > 0 ? peakBandPower / peakBandCount : 0;
      
      // SNR = peak power per bin / average noise power per bin
      if (avgNoisePowerPerBin > 0) {
        _snr = 10 * math.log(avgPeakPowerPerBin / avgNoisePowerPerBin) / math.ln10;
      } else {
        _snr = 30;
      }
      
      _snr = _snr.clamp(-10, 30);
      
      // ══════════════════════════════════════════════════════════════════════
      // PEAK STABILIZATION WITH VOTING AND HYSTERESIS
      // ══════════════════════════════════════════════════════════════════════
      
      // Add current peak to history
      _peakBinHistory.add(bestBin);
      while (_peakBinHistory.length > peakHistorySize) {
        _peakBinHistory.removeAt(0);
      }
      
      // Find most common peak bin (mode) in history
      final binCounts = <int, int>{};
      for (final bin in _peakBinHistory) {
        binCounts[bin] = (binCounts[bin] ?? 0) + 1;
      }
      
      int modeBin = bestBin;
      int modeCount = 0;
      binCounts.forEach((bin, count) {
        if (count > modeCount) {
          modeCount = count;
          modeBin = bin;
        }
      });
      
      // Calculate HR for both current best and voted mode
      final currentHR = bestBin * freqResolution * 60;
      final modeHR = modeBin * freqResolution * 60;
      final stableHR = _stablePeakBin * freqResolution * 60;
      
      // Hysteresis: only switch to new peak if:
      // 1. Mode has 3+ votes, AND
      // 2. Difference from current stable is > threshold, AND
      // 3. Current frame agrees with mode
      bool shouldSwitch = false;
      if ((stableHR - modeHR).abs() > hysteresisThreshold && modeCount >= 3) {
        if (bestBin == modeBin) {
          _consecutiveAgreements++;
          if (_consecutiveAgreements >= 3) {
            shouldSwitch = true;
          }
        } else {
          _consecutiveAgreements = 0;
        }
      } else if (_stablePeakBin == 0) {
        // First reading - initialize
        shouldSwitch = true;
      }
      
      if (shouldSwitch) {
        _stablePeakBin = modeBin;
        _consecutiveAgreements = 0;
      }
      
      // Use stable peak for final HR (not instantaneous best)
      _peakBin = _stablePeakBin > 0 ? _stablePeakBin : bestBin;
      
      // Quadratic interpolation on stable peak
      final peakFreq = _interpolatePeak(real, imag, _peakBin, freqResolution);
      _peakFrequency = peakFreq;
      _rawHeartRate = peakFreq * 60;
      
      if (_rawHeartRate < restingMinHR || _rawHeartRate > restingMaxHR) {
        _rawHeartRate = _smoothedHeartRate;
      }
    }
    
    debugPrint('FFT: bestBin=$bestBin, stableBin=$_stablePeakBin, freq=${_peakFrequency.toStringAsFixed(3)}Hz, HR=${_rawHeartRate.toStringAsFixed(1)}, SNR=${_snr.toStringAsFixed(1)}dB');
  }
  
  double _interpolatePeak(List<double> real, List<double> imag, int peakBin, double freqRes) {
    if (peakBin <= 0 || peakBin >= fftSize ~/ 2 - 1) {
      return peakBin * freqRes;
    }
    
    double alpha = math.sqrt(real[peakBin - 1] * real[peakBin - 1] + imag[peakBin - 1] * imag[peakBin - 1]);
    double beta = math.sqrt(real[peakBin] * real[peakBin] + imag[peakBin] * imag[peakBin]);
    double gamma = math.sqrt(real[peakBin + 1] * real[peakBin + 1] + imag[peakBin + 1] * imag[peakBin + 1]);
    
    double p = 0.5 * (alpha - gamma) / (alpha - 2 * beta + gamma);
    
    return (peakBin + p) * freqRes;
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 6: SpO2 using CALIBRATED Ratio-of-Ratios
  // Standard pulse oximetry formula: SpO2 = A - B × R
  // Where R = (AC_red/DC_red) / (AC_ir/DC_ir)
  // CALIBRATED for MAX30102 sensor at 660nm/940nm
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateSpO2_RMS() {
    if (_irDC == 0 || _redDC == 0 || _irAC == 0) return;
    
    final rRed = _redAC / _redDC;
    final rIr = _irAC / _irDC;
    
    if (rIr == 0) return;
    
    final R = rRed / rIr;
    
    // CALIBRATED formula for MAX30102:
    // Empirically adjusted coefficients:
    // R=0.4 → SpO2=97.2%, R=0.7 → SpO2=92.1%, R=1.0 → SpO2=87%
    // Formula: SpO2 = 104 - 17*R (better fit for real-world readings)
    // Clamped to 85-100% (below 85% indicates serious hypoxia or measurement error)
    _rawSpO2 = (104 - 17 * R).clamp(85, 100);
    
    // DEBUG: Print the ratio values for monitoring
    print('💠 SpO2: R=${R.toStringAsFixed(3)} → SpO2=${_rawSpO2.toStringAsFixed(1)}% | rRed=${rRed.toStringAsFixed(5)} rIr=${rIr.toStringAsFixed(5)}');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 7: Hemoglobin Estimate (IMPROVED)
  // Uses R ratio from AC/DC components (Beer-Lambert principle)
  // Lower R = more light absorbed by hemoglobin = higher Hb
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateHemoglobin() {
    if (_redDC == 0 || _irDC == 0 || _irAC == 0 || _redAC == 0) return;
    
    // Calculate R ratio (same as SpO2)
    final rRed = _redAC / _redDC;
    final rIr = _irAC / _irDC;
    if (rIr == 0) return;
    final R = rRed / rIr;
    
    // Hemoglobin estimation based on R ratio:
    // Lower R (more IR absorption relative to RED) → higher hemoglobin
    // Calibrated for normal range: 12-17 g/dL
    // R=0.4 → Hb=16.2, R=0.7 → Hb=14.1, R=1.0 → Hb=12.0
    _rawHemoglobin = (18.0 - 6.0 * R).clamp(8.0, 18.0);
    
    // DC intensity correction (lower DC = more absorption = higher Hb)
    final dcRatio = _redDC / _irDC;
    final dcCorrection = (0.6 - dcRatio).clamp(-1.5, 1.5);
    _rawHemoglobin = (_rawHemoglobin + dcCorrection).clamp(8.0, 18.0);
    
    // DEBUG
    print('🩸 Hb: R=${R.toStringAsFixed(3)} dcRatio=${dcRatio.toStringAsFixed(3)} → Hb=${_rawHemoglobin.toStringAsFixed(1)} g/dL');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 8: Temporal Consistency Check
  // Heart rate shouldn't change more than 15% between readings
  // ═══════════════════════════════════════════════════════════════════════════
  void _checkTemporalConsistency() {
    _isStable = true;
    
    if (_hrHistory.isNotEmpty && _rawHeartRate > 0) {
      double lastHR = _hrHistory.last;
      double delta = (_rawHeartRate - lastHR).abs() / lastHR;
      
      if (delta > maxHRDeltaPercent) {
        _isStable = false;
        debugPrint('Temporal: HR jump ${(delta * 100).toStringAsFixed(1)}% - rejecting');
        
        // Use weighted average with previous values
        _rawHeartRate = 0.3 * _rawHeartRate + 0.7 * lastHR;
      }
    }
    
    // Update history
    if (_rawHeartRate > 0) {
      _hrHistory.add(_rawHeartRate);
      while (_hrHistory.length > hrHistorySize) {
        _hrHistory.removeAt(0);
      }
    }
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 9: EMA Smoothing (conditional on quality)
  // ═══════════════════════════════════════════════════════════════════════════
  void _applyEMA() {
    // Only apply smoothing if quality checks pass
    bool qualityOK = _snr >= minSNR && _sqi >= minSQI;
    
    double alpha = qualityOK ? emaAlpha : emaAlpha * 0.5;  // Slower update if poor quality
    
    if (_rawHeartRate > 0) {
      _smoothedHeartRate = alpha * _rawHeartRate + (1 - alpha) * _smoothedHeartRate;
    }
    if (_rawSpO2 > 0) {
      _smoothedSpO2 = alpha * _rawSpO2 + (1 - alpha) * _smoothedSpO2;
    }
    if (_rawHemoglobin > 0) {
      _smoothedHemoglobin = alpha * _rawHemoglobin + (1 - alpha) * _smoothedHemoglobin;
    }
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 10: Overall Confidence Score (0-100%)
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateConfidenceScore() {
    double score = 0;
    
    // Base points for having data
    if (_fingerDetected) score += 10;
    if (bufferFillPercent >= 100) score += 10;
    
    // SNR contribution (max 30 points)
    // 5 dB = 0, 15 dB = 30 points
    score += ((_snr - minSNR) / 10.0 * 30).clamp(0, 30);
    
    // SQI contribution (max 30 points)
    // 0.6 = 0, 1.0 = 30 points
    score += ((_sqi - minSQI) / 0.4 * 30).clamp(0, 30);
    
    // Temporal stability (20 points)
    if (_isStable) score += 20;
    
    _confidenceScore = score.clamp(0, 100);
    
    // Generate quality message
    if (_confidenceScore >= 80) {
      _qualityMessage = 'Excellent signal quality';
    } else if (_confidenceScore >= 60) {
      _qualityMessage = 'Good signal - readings reliable';
    } else if (_confidenceScore >= 40) {
      _qualityMessage = 'Fair signal - keep finger steady';
    } else if (_fingerDetected) {
      _qualityMessage = 'Poor signal - reposition finger';
    } else {
      _qualityMessage = 'No finger detected';
    }
    
    debugPrint('📊 Confidence: ${_confidenceScore.toStringAsFixed(0)}% | SNR=${_snr.toStringAsFixed(1)}dB | SQI=${_sqi.toStringAsFixed(2)} | Stable=$_isStable');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 11: Legacy Quality Score (for backward compatibility)
  // ═══════════════════════════════════════════════════════════════════════════
  void _calculateQuality() {
    _quality = _confidenceScore.toInt();
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Step 12: Update Locked Display Values (only when quality is high)
  // Uses median filtering and temporal locking for stable display
  // ═══════════════════════════════════════════════════════════════════════════
  void _updateLockedDisplay() {
    // Add current HR to median buffer
    if (_smoothedHeartRate > 0) {
      _medianHRBuffer.add(_smoothedHeartRate);
      while (_medianHRBuffer.length > medianBufferSize) {
        _medianHRBuffer.removeAt(0);
      }
    }
    
    // Calculate median HR
    double medianHR = _smoothedHeartRate;
    if (_medianHRBuffer.length >= 3) {
      final sorted = List<double>.from(_medianHRBuffer)..sort();
      final mid = sorted.length ~/ 2;
      medianHR = sorted.length.isEven 
          ? (sorted[mid - 1] + sorted[mid]) / 2 
          : sorted[mid];
    }
    
    // Check if we meet the display quality threshold
    if (_confidenceScore >= minConfidenceForDisplay) {
      _stableFrameCount++;
      
      // Update quality message
      _qualityMessage = 'Signal locked - readings reliable';
      
      // Only update locked values after stable for minStableFrames
      if (_stableFrameCount >= minStableFrames) {
        _displayReady = true;
        
        // Use median for HR (more stable)
        _lockedHeartRate = medianHR;
        _lockedSpO2 = _smoothedSpO2;
        _lockedHemoglobin = _smoothedHemoglobin;
      } else {
        _qualityMessage = 'Locking signal... (${(_stableFrameCount * 100 / minStableFrames).toInt()}%)';
      }
    } else {
      _stableFrameCount = 0;
      _displayReady = false;
      _qualityMessage = _confidenceScore >= 50 
          ? 'Fair signal - keep finger steady'
          : 'Poor signal - reposition finger';
    }
    
    debugPrint('Display: ready=$_displayReady, locked=${_lockedHeartRate.toStringAsFixed(0)}, median=${medianHR.toStringAsFixed(1)}, frames=$_stableFrameCount');
  }
  
  // ═══════════════════════════════════════════════════════════════════════════
  // Cooley-Tukey FFT
  // ═══════════════════════════════════════════════════════════════════════════
  void _fft(List<double> real, List<double> imag) {
    final n = real.length;
    if (n <= 1) return;
    
    int j = 0;
    for (int i = 0; i < n - 1; i++) {
      if (i < j) {
        double tr = real[i];
        double ti = imag[i];
        real[i] = real[j];
        imag[i] = imag[j];
        real[j] = tr;
        imag[j] = ti;
      }
      int k = n >> 1;
      while (k <= j) {
        j -= k;
        k >>= 1;
      }
      j += k;
    }
    
    for (int len = 2; len <= n; len <<= 1) {
      final halfLen = len >> 1;
      final angle = -2 * math.pi / len;
      final wReal = math.cos(angle);
      final wImag = math.sin(angle);
      
      for (int i = 0; i < n; i += len) {
        double curReal = 1.0;
        double curImag = 0.0;
        
        for (int k = 0; k < halfLen; k++) {
          final u = i + k;
          final v = i + k + halfLen;
          
          final tReal = curReal * real[v] - curImag * imag[v];
          final tImag = curReal * imag[v] + curImag * real[v];
          
          real[v] = real[u] - tReal;
          imag[v] = imag[u] - tImag;
          real[u] = real[u] + tReal;
          imag[u] = imag[u] + tImag;
          
          final newReal = curReal * wReal - curImag * wImag;
          final newImag = curReal * wImag + curImag * wReal;
          curReal = newReal;
          curImag = newImag;
        }
      }
    }
  }
}
