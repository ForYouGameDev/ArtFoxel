import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

/// Step A of the drawing-engine work: measurement only.
///
/// The probe is OFF by default. While it is off every hook is one boolean
/// check and returns, so normal drawing is not affected. It never changes
/// what is drawn; it only reads clocks and counters.
///
/// What the numbers mean (so they are not over-read):
/// * Timings of `begin`/`end` pairs are wall-clock time on the UI isolate.
/// * `input.toPaint` is pointer event -> end of the UI-thread paint
///   recording. It does NOT include raster-thread time; add the frame
///   `raster` figures for the full picture.
/// * Frame figures come from the engine's [ui.FrameTiming] callback and are
///   only meaningful in profile/release builds. Debug builds are far slower.
class DrawingProbe {
  DrawingProbe._();
  static final DrawingProbe instance = DrawingProbe._();

  static const int _maxSamples = 6000;

  bool _enabled = false;
  bool get enabled => _enabled;

  final Map<String, _Series> _series = {};
  final Map<String, int> _counters = {};
  final Stopwatch _clock = Stopwatch()..start();

  final _Series _build = _Series();
  final _Series _raster = _Series();
  final _Series _frameTotal = _Series();
  int _frames = 0;
  int _jank = 0;
  int _severe = 0;
  double frameBudgetMs = 16.67;
  bool _timingsAttached = false;

  int _rssStart = 0;
  int _rssPeak = 0;

  int? _lastInputUs;

  /// Starts collecting. Clears earlier data.
  void enable({double budgetMs = 16.67}) {
    reset();
    frameBudgetMs = budgetMs;
    _enabled = true;
    _rssStart = _rss();
    _rssPeak = _rssStart;
    if (!_timingsAttached) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
      _timingsAttached = true;
    }
  }

  void disable() {
    _enabled = false;
    if (_timingsAttached) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _timingsAttached = false;
    }
  }

  void reset() {
    _series.clear();
    _counters.clear();
    _build.clear();
    _raster.clear();
    _frameTotal.clear();
    _frames = 0;
    _jank = 0;
    _severe = 0;
    _lastInputUs = null;
    _rssStart = _rss();
    _rssPeak = _rssStart;
  }

  // ---- hooks ---------------------------------------------------------------

  /// Returns a start token, or null when the probe is off.
  static int? begin() =>
      instance._enabled ? instance._clock.elapsedMicroseconds : null;

  /// Records the time since [token] under [name].
  static void end(String name, int? token) {
    if (token == null) return;
    final p = instance;
    p._record(name, p._clock.elapsedMicroseconds - token);
  }

  /// Adds to a counter (call counts, points painted, ...).
  static void count(String name, [int by = 1]) {
    final p = instance;
    if (!p._enabled) return;
    p._counters[name] = (p._counters[name] ?? 0) + by;
  }

  /// Notes a GPU image allocation of [width] x [height] RGBA pixels.
  static void imageAlloc(int width, int height) {
    final p = instance;
    if (!p._enabled) return;
    p._counters['image.allocs'] = (p._counters['image.allocs'] ?? 0) + 1;
    p._counters['image.allocBytes'] =
        (p._counters['image.allocBytes'] ?? 0) + width * height * 4;
  }

  /// A pointer sample reached the controller.
  static void inputArrived() {
    final p = instance;
    if (!p._enabled) return;
    p._lastInputUs ??= p._clock.elapsedMicroseconds;
  }

  /// A paint pass finished recording on the UI thread.
  static void painted() {
    final p = instance;
    if (!p._enabled) return;
    final at = p._lastInputUs;
    if (at == null) return;
    p._record('input.toPaint', p._clock.elapsedMicroseconds - at);
    p._lastInputUs = null;
  }

  /// Direct record for callers that already measured.
  void recordMicros(String name, int micros) {
    if (!_enabled) return;
    _record(name, micros);
  }

  void _record(String name, int micros) {
    (_series[name] ??= _Series()).add(micros / 1000.0);
  }

  void sampleMemory() {
    if (!_enabled) return;
    final rss = _rss();
    if (rss > _rssPeak) _rssPeak = rss;
  }

  void _onTimings(List<ui.FrameTiming> timings) {
    if (!_enabled) return;
    for (final t in timings) {
      final build = t.buildDuration.inMicroseconds / 1000.0;
      final raster = t.rasterDuration.inMicroseconds / 1000.0;
      final total = t.totalSpan.inMicroseconds / 1000.0;
      _build.add(build);
      _raster.add(raster);
      _frameTotal.add(total);
      _frames++;
      if (total > frameBudgetMs) _jank++;
      if (total > frameBudgetMs * 2) _severe++;
    }
  }

  /// Test hook: feeds frame durations without the engine.
  void addFrameForTest(double buildMs, double rasterMs, double totalMs) {
    if (!_enabled) return;
    _build.add(buildMs);
    _raster.add(rasterMs);
    _frameTotal.add(totalMs);
    _frames++;
    if (totalMs > frameBudgetMs) _jank++;
    if (totalMs > frameBudgetMs * 2) _severe++;
  }

  /// Test hook: enable without attaching to the scheduler.
  void enableForTest({double budgetMs = 16.67}) {
    reset();
    frameBudgetMs = budgetMs;
    _enabled = true;
  }

  static int _rss() {
    try {
      return ProcessInfo.currentRss;
    } catch (_) {
      return 0;
    }
  }

  // ---- report --------------------------------------------------------------

  Map<String, Object?> snapshot() {
    sampleMemory();
    return {
      'frames': {
        'count': _frames,
        'budgetMs': frameBudgetMs,
        'jank': _jank,
        'severeJank': _severe,
        'jankPercent': _frames == 0 ? 0 : _round(_jank * 100.0 / _frames),
        'buildMs': _build.summary(),
        'rasterMs': _raster.summary(),
        'totalMs': _frameTotal.summary(),
      },
      'timings': {
        for (final e in _series.entries) e.key: e.value.summary(),
      },
      'counters': Map<String, int>.of(_counters),
      'memory': {
        'rssStartMb': _mb(_rssStart),
        'rssPeakMb': _mb(_rssPeak),
        'rssNowMb': _mb(_rss()),
        'rssGrowthMb': _mb(_rssPeak - _rssStart),
      },
    };
  }

  static double _mb(int bytes) => _round(bytes / 1048576.0);
}

double _round(double v) => (v * 100).roundToDouble() / 100;

/// Keeps count/total/max exactly and a bounded sample list for percentiles.
class _Series {
  final List<double> _samples = [];
  int count = 0;
  double total = 0;
  double max = 0;

  void add(double ms) {
    count++;
    total += ms;
    if (ms > max) max = ms;
    if (_samples.length < DrawingProbe._maxSamples) {
      _samples.add(ms);
    } else {
      _samples[count % DrawingProbe._maxSamples] = ms;
    }
  }

  void clear() {
    _samples.clear();
    count = 0;
    total = 0;
    max = 0;
  }

  Map<String, Object?> summary() {
    if (count == 0) return {'count': 0};
    final sorted = List<double>.of(_samples)..sort();
    double pct(double p) {
      final i = math.min(sorted.length - 1, (p * (sorted.length - 1)).round());
      return _round(sorted[i]);
    }

    return {
      'count': count,
      'meanMs': _round(total / count),
      'p50Ms': pct(0.5),
      'p95Ms': pct(0.95),
      'p99Ms': pct(0.99),
      'maxMs': _round(max),
      'totalMs': _round(total),
    };
  }
}
