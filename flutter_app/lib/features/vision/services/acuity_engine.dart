import 'dart:math' as math;

import '../models/vision_models.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// Adaptive tumbling-E visual-acuity engine (pure Dart, no Flutter dependency)
///
/// Two phases — the same logic used by validated smartphone acuity tests:
///  1. Screening (fast localisation): one optotype per level, stepping 0.2 logMAR
///     down while correct / up while wrong, to find the threshold region quickly.
///  2. Line-by-line ETDRS phase: 5 optotypes per line starting one line above the
///     estimated threshold; a line is passed with ≥3/5 correct; the test stops at
///     the first failed line. Letter-by-letter scoring:
///         VA = startLine + 0.1 − 0.02 × (total correct optotypes)
///     (0.02 logMAR per optotype, assuming every line above the start would be read).
///  Forced-choice 4AFC: guessing 3/5 by chance ≈ 10%, controlled by the ≥3/5 rule.
/// ═══════════════════════════════════════════════════════════════════════════
enum EnginePhase { screening, lines, done }

class AcuityEngine {
  /// Available levels on this screen/distance, largest → smallest, 0.1 apart.
  final List<double> levels;
  final math.Random _rng;
  final int perLine;

  EnginePhase phase = EnginePhase.screening;
  int _idx;
  int? _lastCorrectIdx;
  bool _anyCorrectInScreening = false;
  int _topRetries = 0;

  // line phase
  int _lineStartIdx = 0;
  int _lineShown = 0;
  int _lineCorrect = 0;
  int _totalCorrect = 0;
  bool _anyLinePassed = false;
  final List<LineScore> lines = [];

  int trials = 0;
  EOrientation _current = EOrientation.right;
  EOrientation? _previous;

  // outcome
  double? resultLogMAR;
  bool offChart = false;
  bool floorReached = false;

  AcuityEngine({
    required List<double> availableLevels,
    double startNear = 0.5,
    this.perLine = 5,
    int? seed,
  })  : levels = List<double>.from(availableLevels),
        _rng = math.Random(seed),
        _idx = 0 {
    assert(levels.isNotEmpty);
    // start at the level closest to `startNear`
    var best = 0;
    for (var i = 0; i < levels.length; i++) {
      if ((levels[i] - startNear).abs() < (levels[best] - startNear).abs()) best = i;
    }
    _idx = best;
    _nextOrientation();
  }

  /// Start the line phase directly (used for pinhole re-tests).
  AcuityEngine.linesFrom({
    required List<double> availableLevels,
    required double startLevel,
    this.perLine = 5,
    int? seed,
  })  : levels = List<double>.from(availableLevels),
        _rng = math.Random(seed),
        _idx = 0 {
    var best = 0;
    for (var i = 0; i < levels.length; i++) {
      if ((levels[i] - startLevel).abs() < (levels[best] - startLevel).abs()) best = i;
    }
    _beginLines(best);
    _nextOrientation();
  }

  double get topLevel => levels.first;
  double get floorLevel => levels.last;
  double get currentLevel => levels[_idx];
  EOrientation get currentOrientation => _current;
  bool get isDone => phase == EnginePhase.done;
  int get lineProgress => _lineShown; // 0..perLine-1 within the current line

  /// Rough progress 0..1 for the UI.
  double get progress {
    if (phase == EnginePhase.done) return 1;
    if (phase == EnginePhase.screening) return 0.15;
    final span = math.max(1, levels.length - _lineStartIdx);
    final done = (_idx - _lineStartIdx) + _lineShown / perLine;
    return (0.2 + 0.8 * done / span).clamp(0.0, 0.98).toDouble();
  }

  void _nextOrientation() {
    EOrientation o;
    do {
      o = EOrientation.values[_rng.nextInt(4)];
    } while (o == _previous);
    _previous = o;
    _current = o;
  }

  void _beginLines(int startIdx) {
    phase = EnginePhase.lines;
    _lineStartIdx = startIdx.clamp(0, levels.length - 1);
    _idx = _lineStartIdx;
    _lineShown = 0;
    _lineCorrect = 0;
    _totalCorrect = 0;
    _anyLinePassed = false;
    lines.clear();
  }

  /// Register an answer. `answer == null` means "cannot see" (counted wrong).
  void respond(EOrientation? answer) {
    if (phase == EnginePhase.done) return;
    trials++;
    final correct = answer != null && answer == _current;
    if (phase == EnginePhase.screening) {
      _screeningStep(correct);
    } else {
      _lineStep(correct);
    }
    if (phase != EnginePhase.done) _nextOrientation();
  }

  void _screeningStep(bool correct) {
    if (correct) {
      _anyCorrectInScreening = true;
      _lastCorrectIdx = _idx;
      if (_idx >= levels.length - 1) {
        // correct at the smallest line already → verify with full lines
        _beginLines(math.max(0, _idx - 1));
        return;
      }
      _idx = math.min(levels.length - 1, _idx + 2);
      return;
    }
    // wrong
    if (_anyCorrectInScreening && _lastCorrectIdx != null) {
      _beginLines(math.max(0, _lastCorrectIdx! - 1));
      return;
    }
    if (_idx > 0) {
      _idx = math.max(0, _idx - 2);
      return;
    }
    // wrong at the largest line: give two more chances before moving on
    _topRetries++;
    if (_topRetries >= 3) {
      _beginLines(0); // the line phase will confirm off-chart
    }
  }

  void _lineStep(bool correct) {
    _lineShown++;
    if (correct) _lineCorrect++;
    // Always show the complete line: letter-by-letter scoring needs every optotype.
    if (_lineShown < perLine) return;
    _closeLine(_lineCorrect >= 3);
  }

  void _closeLine(bool passed) {
    lines.add(LineScore(levels[_idx], _lineCorrect, _lineShown));
    _totalCorrect += _lineCorrect;

    if (passed) {
      _anyLinePassed = true;
      if (_idx >= levels.length - 1) {
        floorReached = true;
        _finish();
        return;
      }
      _idx++;
      _lineShown = 0;
      _lineCorrect = 0;
      return;
    }

    // failed line
    if (!_anyLinePassed) {
      if (_idx > 0) {
        // first line failed → restart one line larger
        _beginLines(_idx - 1);
        return;
      }
      // failed even the largest line → worse than the chart on this device
      offChart = true;
      resultLogMAR = null;
      phase = EnginePhase.done;
      return;
    }
    _finish();
  }

  void _finish() {
    final start = levels[_lineStartIdx];
    final va = start + 0.1 - 0.02 * _totalCorrect;
    // never report better than the smallest line shown on this device
    resultLogMAR = double.parse(math.max(va, floorLevel).toStringAsFixed(2));
    phase = EnginePhase.done;
  }
}
