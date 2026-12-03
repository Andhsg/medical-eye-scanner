/// Temporal Health Analyzer
/// Tracks disease progression over time for longitudinal monitoring
/// Generates trend reports and alerts for significant changes

import '../services/inference_service.dart';

class TemporalHealthAnalyzer {
  final List<HealthRecord> _records = [];

  /// Add a new diagnosis record
  void addRecord(DiagnosisResult result, {DateTime? timestamp}) {
    _records.add(HealthRecord(
      timestamp: timestamp ?? DateTime.now(),
      prediction: result.prediction,
      confidence: result.confidence,
      probabilities: result.probabilities,
    ));
    _records.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  /// Get all records for display
  List<HealthRecord> get records => List.unmodifiable(_records);

  /// Analyze trends for a specific condition
  TrendAnalysis analyzeTrend(String condition) {
    if (_records.length < 2) {
      return TrendAnalysis(
        condition: condition,
        trend: Trend.stable,
        changePercent: 0,
        message: 'Not enough data for trend analysis.',
      );
    }

    final conditionIndex = DiagnosisResult.classNames.indexOf(condition);
    if (conditionIndex == -1) {
      return TrendAnalysis(
        condition: condition,
        trend: Trend.stable,
        changePercent: 0,
        message: 'Unknown condition.',
      );
    }

    // Compare last 5 records or all available
    final recentRecords = _records.length > 5 
        ? _records.sublist(_records.length - 5) 
        : _records;

    // Calculate average probability change
    double firstAvg = 0;
    double lastAvg = 0;
    final half = recentRecords.length ~/ 2;

    for (int i = 0; i < half; i++) {
      firstAvg += recentRecords[i].probabilities[conditionIndex];
    }
    firstAvg /= half;

    for (int i = half; i < recentRecords.length; i++) {
      lastAvg += recentRecords[i].probabilities[conditionIndex];
    }
    lastAvg /= (recentRecords.length - half);

    final changePercent = ((lastAvg - firstAvg) / (firstAvg + 0.001)) * 100;

    Trend trend;
    String message;

    if (changePercent > 10) {
      trend = Trend.worsening;
      message = 'Increasing signs of $condition detected over time.';
    } else if (changePercent < -10) {
      trend = Trend.improving;
      message = 'Signs of $condition appear to be decreasing.';
    } else {
      trend = Trend.stable;
      message = 'Condition appears stable.';
    }

    return TrendAnalysis(
      condition: condition,
      trend: trend,
      changePercent: changePercent,
      message: message,
    );
  }

  /// Get data points for chart visualization
  List<ChartDataPoint> getChartData(String condition) {
    final conditionIndex = DiagnosisResult.classNames.indexOf(condition);
    if (conditionIndex == -1) return [];

    return _records.map((record) => ChartDataPoint(
      timestamp: record.timestamp,
      value: record.probabilities[conditionIndex] * 100,
    )).toList();
  }

  /// Generate summary report
  HealthSummary generateSummary() {
    if (_records.isEmpty) {
      return HealthSummary(
        totalScans: 0,
        mostFrequentCondition: 'none',
        averageConfidence: 0,
        dateRange: 'No scans recorded',
        trends: {},
      );
    }

    // Count predictions
    final counts = <String, int>{};
    double totalConfidence = 0;

    for (final record in _records) {
      counts[record.prediction] = (counts[record.prediction] ?? 0) + 1;
      totalConfidence += record.confidence;
    }

    final mostFrequent = counts.entries
        .reduce((a, b) => a.value > b.value ? a : b)
        .key;

    // Analyze all conditions
    final trends = <String, TrendAnalysis>{};
    for (final condition in DiagnosisResult.classNames) {
      trends[condition] = analyzeTrend(condition);
    }

    return HealthSummary(
      totalScans: _records.length,
      mostFrequentCondition: mostFrequent,
      averageConfidence: totalConfidence / _records.length,
      dateRange: '${_records.first.timestamp.toLocal()} - ${_records.last.timestamp.toLocal()}',
      trends: trends,
    );
  }

  /// Check for significant changes that warrant alerts
  List<String> getAlerts() {
    List<String> alerts = [];

    for (final condition in ['anemia', 'jaundice']) {
      final trend = analyzeTrend(condition);
      if (trend.trend == Trend.worsening && trend.changePercent > 20) {
        alerts.add('⚠️ Significant increase in $condition indicators detected.');
      }
    }

    return alerts;
  }
}

/// Single health record entry
class HealthRecord {
  final DateTime timestamp;
  final String prediction;
  final double confidence;
  final List<double> probabilities;

  const HealthRecord({
    required this.timestamp,
    required this.prediction,
    required this.confidence,
    required this.probabilities,
  });

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp.toIso8601String(),
    'prediction': prediction,
    'confidence': confidence,
    'probabilities': probabilities,
  };

  factory HealthRecord.fromJson(Map<String, dynamic> json) => HealthRecord(
    timestamp: DateTime.parse(json['timestamp']),
    prediction: json['prediction'],
    confidence: json['confidence'],
    probabilities: List<double>.from(json['probabilities']),
  );
}

/// Trend analysis result
class TrendAnalysis {
  final String condition;
  final Trend trend;
  final double changePercent;
  final String message;

  const TrendAnalysis({
    required this.condition,
    required this.trend,
    required this.changePercent,
    required this.message,
  });
}

/// Trend direction
enum Trend {
  improving,
  stable,
  worsening,
}

/// Chart data point for visualization
class ChartDataPoint {
  final DateTime timestamp;
  final double value;

  const ChartDataPoint({
    required this.timestamp,
    required this.value,
  });
}

/// Overall health summary
class HealthSummary {
  final int totalScans;
  final String mostFrequentCondition;
  final double averageConfidence;
  final String dateRange;
  final Map<String, TrendAnalysis> trends;

  const HealthSummary({
    required this.totalScans,
    required this.mostFrequentCondition,
    required this.averageConfidence,
    required this.dateRange,
    required this.trends,
  });
}
