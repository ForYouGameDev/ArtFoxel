import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import '../application/sketch_controller.dart';
import '../domain/builtin_brushes.dart';
import '../domain/canvas_document.dart';
import '../domain/canvas_input.dart';
import '../domain/sketch_document_data.dart';
import 'drawing_probe.dart';

/// Step A baseline: scripted, deterministic drawing scenarios that drive a
/// real [SketchController] and record numbers through [DrawingProbe].
///
/// Nothing here changes the drawing engine. Scenarios use in-memory
/// documents only, so saved projects are never touched.
///
/// Honest scope: the benchmark paints through the real compositor but in a
/// simple host widget (zoom/rotation applied as a transform). It does not
/// include the Sketch Studio's widget rebuilds or real pointer hardware; for
/// those use the "real-use recording" in the benchmark screen.

typedef PumpFrame = Future<void> Function();
typedef ViewChanged = void Function(double zoom, double rotationRadians);

class BenchContext {
  BenchContext({
    required this.controller,
    required this.pump,
    required this.lengthScale,
    required this.onView,
    required this.errors,
  });

  final SketchController controller;
  final PumpFrame pump;

  /// 1.0 for a full run, smaller for a quick run (fewer strokes/points).
  final double lengthScale;
  final ViewChanged onView;
  final List<String> errors;
  final Map<String, Object?> checks = {};
  int _clockMs = 0;

  int n(int base) => math.max(1, (base * lengthScale).round());

  int get docW => controller.data.width;
  int get docH => controller.data.height;

  CanvasInputSample sample(Offset p, {double pressure = 0.6}) {
    _clockMs += 8; // ~120 Hz input
    return CanvasInputSample(
      pointerId: 1,
      kind: PointerDeviceKind.stylus,
      screenPosition: p,
      documentPosition: p,
      timestamp: Duration(milliseconds: _clockMs),
      pressure: pressure,
    );
  }

  /// Draws one stroke, feeding [perFrame] pointer samples per rendered frame.
  Future<void> stroke(
    List<Offset> points, {
    String? brushId,
    int? color,
    double? size,
    int perFrame = 2,
  }) async {
    if (points.length < 2) return;
    if (brushId != null) {
      final brush = BuiltInBrushes.byId(brushId);
      if (brush == null) {
        errors.add('Unknown brush $brushId');
        return;
      }
      controller.selectBrush(brush);
    }
    if (color != null) controller.colorArgb = color;
    if (size != null) controller.size = size;
    controller.beginStroke(sample(points.first));
    for (var i = 1; i < points.length; i++) {
      final t = i / points.length;
      controller.extendStroke(sample(points[i], pressure: 0.35 + 0.5 * math.sin(math.pi * t)));
      if (i % perFrame == 0) await pump();
    }
    controller.endStroke(sample(points.last));
    await pump();
  }

  /// Runs [action], waits for the next frame and records the total under
  /// [name]. The wait includes about one frame of fixed scheduling time.
  Future<void> timedFrame(String name, void Function() action) async {
    final token = DrawingProbe.begin();
    action();
    await pump();
    DrawingProbe.end(name, token);
  }

  int get activeStrokeCount => controller.activeLayer.strokes.length;

  // ---- deterministic geometry ------------------------------------------------

  List<Offset> wave({
    required int points,
    double x0 = 0.1,
    double x1 = 0.9,
    double y = 0.5,
    double amplitude = 0.1,
    double cycles = 2,
    double phase = 0,
  }) {
    return [
      for (var i = 0; i < points; i++)
        Offset(
          docW * (x0 + (x1 - x0) * i / (points - 1)),
          docH * y + math.sin(2 * math.pi * cycles * i / (points - 1) + phase) * docH * amplitude,
        ),
    ];
  }

  List<Offset> vertical({
    required int points,
    required double x,
    double y0 = 0.15,
    double y1 = 0.85,
    double amplitude = 0.02,
    double phase = 0,
  }) {
    return [
      for (var i = 0; i < points; i++)
        Offset(
          docW * x + math.sin(2 * math.pi * 1.5 * i / (points - 1) + phase) * docW * amplitude,
          docH * (y0 + (y1 - y0) * i / (points - 1)),
        ),
    ];
  }

  // ---- test artwork -----------------------------------------------------------

  /// Two flat colour fields side by side (hard edge between them).
  Future<void> paintFlatAndEdge() async {
    for (var i = 0; i < 7; i++) {
      final y = 0.18 + 0.11 * i;
      await stroke(
        wave(points: 20, x0: 0.05, x1: 0.5, y: y, amplitude: 0),
        brushId: 'builtin.hard_round',
        color: 0xFF1F4E9C,
        size: docH * 0.14,
      );
      await stroke(
        wave(points: 20, x0: 0.5, x1: 0.95, y: y, amplitude: 0),
        brushId: 'builtin.hard_round',
        color: 0xFFF2C230,
        size: docH * 0.14,
      );
    }
  }

  /// Red -> blue ramp made of overlapping bands.
  Future<void> paintGradient() async {
    const bands = 22;
    for (var i = 0; i < bands; i++) {
      final t = i / (bands - 1);
      final r = (230 * (1 - t) + 30 * t).round();
      final b = (40 * (1 - t) + 220 * t).round();
      await stroke(
        wave(points: 16, x0: 0.05, x1: 0.95, y: 0.15 + 0.7 * t, amplitude: 0),
        brushId: 'builtin.hard_round',
        color: 0xFF000000 | (r << 16) | (60 << 8) | b,
        size: docH * 0.08,
      );
    }
  }

  /// Fine dark lines over a light band.
  Future<void> paintFineLines() async {
    await stroke(
      wave(points: 20, x0: 0.05, x1: 0.95, y: 0.5, amplitude: 0),
      brushId: 'builtin.hard_round',
      color: 0xFFEDE6D3,
      size: docH * 0.6,
    );
    for (var i = 0; i < n(14); i++) {
      await stroke(
        wave(
          points: 40,
          x0: 0.08,
          x1: 0.92,
          y: 0.25 + 0.5 * i / 14,
          amplitude: 0.03,
          cycles: 1.5,
          phase: i * 0.4,
        ),
        brushId: 'builtin.hard_round',
        color: 0xFF222222,
        size: math.max(2, docH * 0.004),
      );
    }
  }

  Future<void> smudgePass({
    required String brushId,
    required int strokes,
    required int points,
    double size = 0,
  }) async {
    final s = size > 0 ? size : docH * 0.09;
    for (var i = 0; i < strokes; i++) {
      await stroke(
        vertical(
          points: points,
          x: 0.15 + 0.7 * (i + 0.5) / strokes,
          phase: i * 0.7,
        ),
        brushId: brushId,
        size: s,
        perFrame: 2,
      );
    }
  }
}

class BenchScenario {
  const BenchScenario({
    required this.id,
    required this.title,
    required this.width,
    required this.height,
    required this.body,
  });

  final String id;
  final String title;
  final int width;
  final int height;
  final Future<void> Function(BenchContext ctx) body;
}

abstract final class BenchScenarios {
  static const String ibis = 'builtin.ibis_smudge';
  static const String wet = 'builtin.wet_smudge';
  static const String dry = 'builtin.basic_smudge';

  static final List<BenchScenario> all = [
    BenchScenario(
      id: 'brush_short_2k',
      title: 'Brush: 30 short strokes, 2048 canvas',
      width: 2048,
      height: 2048,
      body: (c) async {
        for (var i = 0; i < c.n(30); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 30, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 40,
          );
        }
      },
    ),
    BenchScenario(
      id: 'brush_long_2k',
      title: 'Brush: one very long stroke (1500 points)',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.stroke(
          c.wave(points: c.n(1500), cycles: 9, amplitude: 0.3),
          brushId: 'builtin.soft_round',
          color: 0xFF202A44,
          size: 40,
        );
      },
    ),
    BenchScenario(
      id: 'brush_rapid_2k',
      title: 'Brush: 80 rapid strokes back to back',
      width: 2048,
      height: 2048,
      body: (c) async {
        for (var i = 0; i < c.n(80); i++) {
          await c.stroke(
            c.wave(points: 25, y: 0.05 + 0.9 * i / 80, amplitude: 0.02, phase: i * 0.3),
            brushId: 'builtin.hard_round',
            color: 0xFF303030,
            size: 24,
            perFrame: 3,
          );
        }
      },
    ),
    BenchScenario(
      id: 'brush_zoom_in',
      title: 'Brush while zoomed in (4x)',
      width: 2048,
      height: 2048,
      body: (c) async {
        c.onView(4, 0);
        await c.pump();
        for (var i = 0; i < c.n(20); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.3 + 0.4 * i / 20, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 40,
          );
        }
      },
    ),
    BenchScenario(
      id: 'brush_zoom_out',
      title: 'Brush while zoomed out (0.25x)',
      width: 2048,
      height: 2048,
      body: (c) async {
        c.onView(0.25, 0);
        await c.pump();
        for (var i = 0; i < c.n(20); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 20, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 40,
          );
        }
      },
    ),
    BenchScenario(
      id: 'brush_rotated',
      title: 'Brush while canvas rotated 30 degrees',
      width: 2048,
      height: 2048,
      body: (c) async {
        c.onView(1, 0.5236);
        await c.pump();
        for (var i = 0; i < c.n(20); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 20, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 40,
          );
        }
      },
    ),
    BenchScenario(
      id: 'layers_15',
      title: 'Brush on top of 15 layers',
      width: 2048,
      height: 2048,
      body: (c) async {
        for (var l = 0; l < 14; l++) {
          c.controller.addLayer();
          for (var i = 0; i < 3; i++) {
            await c.stroke(
              c.wave(points: 40, y: 0.2 + 0.2 * i, amplitude: 0.05, phase: l + i.toDouble()),
              brushId: 'builtin.hard_round',
              color: 0xFF000000 | ((l * 17) << 16) | ((200 - l * 9) << 8) | (80 + l * 8),
              size: 60,
            );
          }
        }
        c.controller.addLayer();
        for (var i = 0; i < c.n(15); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 15, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 40,
          );
        }
      },
    ),
    BenchScenario(
      id: 'smudge_flat_edge',
      title: 'Smudge (Ibis) across flat colours and a hard edge',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintFlatAndEdge();
        await c.smudgePass(brushId: ibis, strokes: c.n(8), points: 80);
      },
    ),
    BenchScenario(
      id: 'smudge_gradient',
      title: 'Smudge (Ibis) across a gradient',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        await c.smudgePass(brushId: ibis, strokes: c.n(8), points: 80);
      },
    ),
    BenchScenario(
      id: 'smudge_fine_lines',
      title: 'Smudge (Ibis) over fine lines',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintFineLines();
        await c.smudgePass(brushId: ibis, strokes: c.n(8), points: 80);
      },
    ),
    BenchScenario(
      id: 'smudge_dry_gradient',
      title: 'Smudge (Basic/dry brush) across a gradient',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        await c.smudgePass(brushId: dry, strokes: c.n(8), points: 80);
      },
    ),
    BenchScenario(
      id: 'smudge_wet_gradient',
      title: 'Smudge (Wet brush) across a gradient',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        await c.smudgePass(brushId: wet, strokes: c.n(8), points: 80);
      },
    ),
    BenchScenario(
      id: 'smudge_long',
      title: 'Smudge: one very long stroke (1200 points)',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        await c.stroke(
          c.wave(points: c.n(1200), cycles: 6, amplitude: 0.25, x0: 0.1, x1: 0.9),
          brushId: ibis,
          size: c.docH * 0.09,
        );
      },
    ),
    BenchScenario(
      id: 'smudge_multilayer',
      title: 'Smudge on layer 2 with art on layers 1 and 2',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        c.controller.addLayer();
        await c.paintFineLines();
        await c.smudgePass(brushId: ibis, strokes: c.n(6), points: 80);
      },
    ),
    BenchScenario(
      id: 'undo_redo_after_smudge',
      title: 'Undo/redo after 25 brush + 5 smudge strokes',
      width: 2048,
      height: 2048,
      body: (c) async {
        for (var i = 0; i < 25; i++) {
          await c.stroke(
            c.wave(points: 40, y: 0.1 + 0.8 * i / 25, amplitude: 0.04, phase: i.toDouble()),
            brushId: 'builtin.hard_round',
            color: 0xFF000000 | ((i * 9) << 16) | (90 << 8) | (240 - i * 7),
            size: 70,
          );
        }
        await c.smudgePass(brushId: ibis, strokes: 5, points: 70);
        final strokesBefore = c.activeStrokeCount;
        for (var i = 0; i < 8; i++) {
          await c.timedFrame('history.undoToFrame', c.controller.undo);
        }
        final afterUndo = c.activeStrokeCount;
        for (var i = 0; i < 8; i++) {
          await c.timedFrame('history.redoToFrame', c.controller.redo);
        }
        c.checks['strokesBefore'] = strokesBefore;
        c.checks['strokesAfter8Undo'] = afterUndo;
        c.checks['strokesAfter8Redo'] = c.activeStrokeCount;
        c.checks['undoRedoRestoredCount'] = c.activeStrokeCount == strokesBefore;
      },
    ),
    BenchScenario(
      id: 'highres_4k',
      title: 'High resolution 4096 canvas: brush + smudge',
      width: 4096,
      height: 4096,
      body: (c) async {
        await c.paintGradient();
        for (var i = 0; i < c.n(10); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 10, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 80,
          );
        }
        await c.smudgePass(brushId: ibis, strokes: c.n(3), points: 80, size: 180);
      },
    ),
    BenchScenario(
      id: 'highres_6k',
      title: 'Very large 6000 canvas (raster is capped at 4096): brush + smudge',
      width: 6000,
      height: 6000,
      body: (c) async {
        await c.paintGradient();
        for (var i = 0; i < c.n(8); i++) {
          await c.stroke(
            c.wave(points: 60, y: 0.1 + 0.8 * i / 8, amplitude: 0.03, phase: i.toDouble()),
            brushId: 'builtin.soft_round',
            color: 0xFF202A44,
            size: 120,
          );
        }
        await c.smudgePass(brushId: ibis, strokes: c.n(3), points: 80, size: 260);
      },
    ),
    BenchScenario(
      id: 'save_reopen',
      title: 'Save and reopen: serialise, parse, compare',
      width: 2048,
      height: 2048,
      body: (c) async {
        await c.paintGradient();
        await c.smudgePass(brushId: ibis, strokes: 3, points: 60);
        final strokes = c.activeStrokeCount;

        final encodeToken = DrawingProbe.begin();
        final text = jsonEncode(c.controller.data.toJson());
        DrawingProbe.end('save.encode', encodeToken);

        final parseToken = DrawingProbe.begin();
        final back = SketchDocumentData.fromJson(jsonDecode(text) as Map<String, dynamic>);
        DrawingProbe.end('save.parse', parseToken);

        c.checks['jsonBytes'] = text.length;
        c.checks['strokesOriginal'] = strokes;
        c.checks['strokesReopened'] = back.layers.fold<int>(0, (s, l) => s + l.strokes.length);
        c.checks['sizeMatches'] = back.width == c.docW && back.height == c.docH;
        c.checks['roundTripOk'] =
            c.checks['strokesOriginal'] == c.checks['strokesReopened'] && c.checks['sizeMatches'] == true;
      },
    ),
    BenchScenario(
      id: 'tool_and_layer_switch',
      title: 'Switch tool / layer in the middle of a stroke',
      width: 1024,
      height: 1024,
      body: (c) async {
        await c.stroke(c.wave(points: 30), brushId: 'builtin.hard_round', color: 0xFF222222, size: 30);
        final base = c.activeStrokeCount;
        final firstLayer = c.controller.activeLayerId;

        // Switch brush to smudge while drawing.
        try {
          c.controller.selectBrush(BuiltInBrushes.byId('builtin.hard_round')!);
          c.controller.beginStroke(c.sample(Offset(c.docW * .2, c.docH * .3)));
          for (var i = 1; i < 10; i++) {
            c.controller.extendStroke(c.sample(Offset(c.docW * (.2 + i * .03), c.docH * .3)));
            await c.pump();
          }
          c.controller.selectBrush(BuiltInBrushes.byId(BenchScenarios.ibis)!);
          for (var i = 10; i < 20; i++) {
            c.controller.extendStroke(c.sample(Offset(c.docW * (.2 + i * .03), c.docH * .3)));
            await c.pump();
          }
          c.controller.endStroke(c.sample(Offset(c.docW * .8, c.docH * .3)));
          await c.pump();
        } catch (e) {
          c.errors.add('brush switch mid-stroke threw: $e');
        }
        c.checks['strokesAfterBrushSwitch'] = c.activeStrokeCount - base;

        // Switch layer while a stroke is live.
        try {
          c.controller.addLayer();
          final second = c.controller.activeLayerId;
          c.controller.selectBrush(BuiltInBrushes.byId('builtin.hard_round')!);
          c.controller.beginStroke(c.sample(Offset(c.docW * .2, c.docH * .6)));
          for (var i = 1; i < 6; i++) {
            c.controller.extendStroke(c.sample(Offset(c.docW * (.2 + i * .05), c.docH * .6)));
            await c.pump();
          }
          c.controller.selectLayer(firstLayer);
          c.controller.endStroke(c.sample(Offset(c.docW * .7, c.docH * .6)));
          await c.pump();
          c.checks['secondLayerStrokesAfterSwitch'] =
              c.controller.data.layerById(second)!.strokes.length;
          c.checks['firstLayerStrokesAfterSwitch'] =
              c.controller.data.layerById(firstLayer)!.strokes.length;
        } catch (e) {
          c.errors.add('layer switch mid-stroke threw: $e');
        }
      },
    ),
  ];
}

class ScenarioResult {
  ScenarioResult({
    required this.id,
    required this.title,
    required this.canvas,
    required this.wallMs,
    required this.snapshot,
    required this.errors,
    required this.checks,
  });

  final String id, title, canvas;
  final int wallMs;
  final Map<String, Object?> snapshot;
  final List<String> errors;
  final Map<String, Object?> checks;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'canvas': canvas,
        'wallMs': wallMs,
        'errors': errors,
        'checks': checks,
        ...snapshot,
      };
}

class BenchHost {
  const BenchHost({
    required this.attach,
    required this.pump,
    required this.setView,
  });

  /// Called with the scenario's controller so the screen can paint it.
  final void Function(SketchController? controller) attach;
  final PumpFrame pump;
  final ViewChanged setView;
}

class BenchRunner {
  BenchRunner(this.host, {this.rasterize = true});
  final BenchHost host;

  /// False only in unit tests, which have no GPU (strokes are still
  /// recorded and undone, nothing is rendered).
  final bool rasterize;

  /// Draws a little with a normal brush and a smudge brush on a tiny canvas
  /// so shader/sprite resources exist before anything is timed.
  Future<void> warmUp() async {
    final controller = _controller(256, 256, rasterize);
    host.attach(controller);
    final errors = <String>[];
    final ctx = BenchContext(
      controller: controller,
      pump: host.pump,
      lengthScale: 1,
      onView: (_, _) {},
      errors: errors,
    );
    try {
      await ctx.stroke(ctx.wave(points: 20, amplitude: 0.1), brushId: 'builtin.hard_round', color: 0xFF336699, size: 30);
      await ctx.stroke(ctx.vertical(points: 20, x: 0.5), brushId: BenchScenarios.ibis, size: 30);
      await ctx.stroke(ctx.vertical(points: 20, x: 0.3), brushId: BenchScenarios.wet, size: 30);
    } catch (_) {}
    host.attach(null);
    controller.dispose();
  }

  Future<ScenarioResult> run(BenchScenario scenario, {double lengthScale = 1}) async {
    final probe = DrawingProbe.instance;
    final controller = _controller(scenario.width, scenario.height, rasterize);
    host.attach(controller);
    host.setView(1, 0);
    await host.pump();
    final errors = <String>[];
    final ctx = BenchContext(
      controller: controller,
      pump: host.pump,
      lengthScale: lengthScale,
      onView: host.setView,
      errors: errors,
    );

    probe.enable();
    final memory = Timer.periodic(const Duration(milliseconds: 200), (_) => probe.sampleMemory());
    final wall = Stopwatch()..start();
    try {
      await scenario.body(ctx);
      await host.pump();
    } catch (e, st) {
      errors.add('scenario threw: $e');
      if (kDebugMode) errors.add(st.toString().split('\n').take(4).join(' | '));
    }
    wall.stop();
    memory.cancel();
    final snapshot = probe.snapshot();
    probe.disable();
    host.attach(null);
    controller.dispose();
    return ScenarioResult(
      id: scenario.id,
      title: scenario.title,
      canvas: '${scenario.width}x${scenario.height}',
      wallMs: wall.elapsedMilliseconds,
      snapshot: snapshot,
      errors: errors,
      checks: ctx.checks,
    );
  }

  static SketchController _controller(int w, int h, bool rasterize) {
    final controller = SketchController(
      data: SketchDocumentData.blank(CanvasDocument(width: w, height: h, backgroundColor: null)),
      rasterize: rasterize,
    );
    controller.autosaveEnabled = false;
    return controller;
  }
}

abstract final class BenchReport {
  static String _mode() => kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug');

  static Map<String, Object?> device() {
    int? memTotalMb;
    try {
      final text = File('/proc/meminfo').readAsStringSync();
      final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(text);
      if (match != null) memTotalMb = int.parse(match.group(1)!) ~/ 1024;
    } catch (_) {}
    return {
      'buildMode': _mode(),
      'os': Platform.operatingSystem,
      'osVersion': Platform.operatingSystemVersion,
      'cores': Platform.numberOfProcessors,
      'memTotalMb': memTotalMb,
      'dart': Platform.version.split(' ').first,
    };
  }

  static Map<String, Object?> toJson(List<ScenarioResult> results, {required bool quick}) => {
        'schema': 1,
        'step': 'A-baseline',
        'quickRun': quick,
        'device': device(),
        'note': _mode() == 'debug'
            ? 'DEBUG BUILD: numbers are not representative. Use a release or profile build.'
            : 'ok',
        'scenarios': [for (final r in results) r.toJson()],
      };

  static String pretty(List<ScenarioResult> results, {required bool quick}) =>
      const JsonEncoder.withIndent(' ').convert(toJson(results, quick: quick));

  static num? _n(Map<String, Object?> m, List<String> path) {
    Object? cur = m;
    for (final key in path) {
      if (cur is Map<String, Object?>) {
        cur = cur[key];
      } else if (cur is Map) {
        cur = cur[key];
      } else {
        return null;
      }
    }
    return cur is num ? cur : null;
  }

  /// One short line per scenario, easy to paste into a chat.
  static String summary(List<ScenarioResult> results, {required bool quick}) {
    final d = device();
    final b = StringBuffer()
      ..writeln('ARTFOXEL drawing baseline (Step A) | ${d['buildMode']} | ${d['cores']} cores | ${d['memTotalMb']} MB | quick=$quick')
      ..writeln('id | frames | jank% | frame p95 ms | raster p95 | commit p95/max | undo p95 | planLive p95 | live-gpu p95 | in->paint p95 | img MB | rss+ MB | err');
    String f(num? v) => v == null ? '-' : v.toString();
    for (final r in results) {
      final s = r.snapshot;
      b.writeln([
        r.id,
        f(_n(s, ['frames', 'count'])),
        f(_n(s, ['frames', 'jankPercent'])),
        f(_n(s, ['frames', 'totalMs', 'p95Ms'])),
        f(_n(s, ['frames', 'rasterMs', 'p95Ms'])),
        '${f(_n(s, ['timings', 'stroke.commit', 'p95Ms']))}/${f(_n(s, ['timings', 'stroke.commit', 'maxMs']))}',
        f(_n(s, ['timings', 'history.undoToFrame', 'p95Ms'])),
        f(_n(s, ['timings', 'smudge.planLive', 'p95Ms'])),
        f(_n(s, ['timings', 'smudge.liveGpu', 'p95Ms'])),
        f(_n(s, ['timings', 'input.toPaint', 'p95Ms'])),
        f(((_n(s, ['counters', 'image.allocBytes']) ?? 0) / 1048576).round()),
        f(_n(s, ['memory', 'rssGrowthMb'])),
        r.errors.isEmpty ? 'ok' : '${r.errors.length}!',
      ].join(' | '));
    }
    return b.toString();
  }
}
