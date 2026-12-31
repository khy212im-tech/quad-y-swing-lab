import 'dart:math' as math;

/// Live camera heuristic, not a golf-specific classifier or impact detector.
/// Values are projected lead-wrist height above the hip, in torso lengths.
enum CaptureStage { searching, ready, backswing, finishing, complete }

class SwingCaptureDetector {
  static const minimumStableMs = 650;
  static const maximumGapMs = 500;
  static const followThroughMs = 1200;
  CaptureStage stage = CaptureStage.searching;
  int? onsetMs, peakMs, returnMs;
  double? _baseline, _peak;
  int? _lastUsable, _lastTime, _riseStart;
  final _stable = <(int, double)>[];

  void _reset() {
    stage = CaptureStage.searching;
    onsetMs = peakMs = returnMs = _riseStart = null;
    _baseline = _peak = null;
    _stable.clear();
  }

  /// Input timestamps are monotonic elapsed camera-session times, not
  /// validated video frame presentation timestamps. Null means unavailable.
  void add(int ms, double? height) {
    if (ms < 0 || (_lastTime != null && ms <= _lastTime!)) return;
    _lastTime = ms;
    if (stage == CaptureStage.complete) return;
    if (stage == CaptureStage.finishing) {
      if (ms - returnMs! >= followThroughMs) stage = CaptureStage.complete;
      return;
    }
    if (_lastUsable != null && ms - _lastUsable! > maximumGapMs) {
      _reset();
      _lastUsable = null;
    }
    if (height == null || !height.isFinite || height.abs() > 4) return;
    _lastUsable = ms;

    if (stage == CaptureStage.searching) {
      // At address the lead wrist should be approximately at hip level
      // or below; a stationary raised arm is not an address candidate.
      if (height > .35 || height < -1.5) {
        _stable.clear();
        return;
      }
      _stable.add((ms, height));
      while (_stable.length > 1 && ms - _stable.first.$1 > 1200) {
        _stable.removeAt(0);
      }
      final values = _stable.map((p) => p.$2).toList();
      if (values.reduce(math.max) - values.reduce(math.min) > .16) {
        _stable
          ..clear()
          ..add((ms, height));
        return;
      }
      if (_stable.length >= 4 && ms - _stable.first.$1 >= minimumStableMs) {
        _baseline = values.reduce((a, b) => a + b) / values.length;
        stage = CaptureStage.ready;
      }
      return;
    }

    final delta = height - _baseline!;
    if (stage == CaptureStage.ready) {
      if (delta >= .28) {
        if (_riseStart == null) {
          _riseStart = ms;
        } else {
          onsetMs = _riseStart;
          peakMs = ms;
          _peak = delta;
          stage = CaptureStage.backswing;
        }
      } else {
        _riseStart = null;
        if (delta < -.25) _reset();
      }
      return;
    }

    if (stage == CaptureStage.backswing) {
      if (ms - onsetMs! > 4000) {
        _reset();
        return;
      }
      if (delta > _peak!) {
        _peak = delta;
        peakMs = ms;
      }
      final ascent = peakMs! - onsetMs!;
      final descent = ms - peakMs!;
      if (_peak! >= .65 && ascent >= 200 && ascent <= 2600 &&
          descent >= 80 && descent <= 1400 && delta.abs() <= .32) {
        returnMs = ms;
        stage = CaptureStage.finishing;
      } else if (delta.abs() <= .18 && ms - onsetMs! >= 600) {
        // A small/aborted motion must not trigger an automatic stop.
        _reset();
      }
    }
  }

  /// Can run without a camera frame so the post-swing buffer completes
  /// even if the detector loses sight of the golfer after follow-through.
  void tick(int ms) {
    if (stage == CaptureStage.finishing && ms - returnMs! >= followThroughMs) {
      stage = CaptureStage.complete;
    } else if (stage != CaptureStage.complete &&
        stage != CaptureStage.finishing &&
        _lastUsable != null && ms - _lastUsable! > maximumGapMs) {
      _reset();
      _lastUsable = null;
    }
  }
}
