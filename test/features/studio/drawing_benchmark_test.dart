import 'package:artfoxel/features/studio/diagnostics/drawing_benchmark.dart';
import 'package:artfoxel/features/studio/diagnostics/drawing_probe.dart';
import 'package:artfoxel/features/studio/domain/builtin_brushes.dart';
import 'package:artfoxel/features/studio/domain/smudge_planner.dart';
import 'package:artfoxel/features/studio/domain/stroke_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Headless (no GPU) checks of the Step A benchmark harness. They prove the
/// scripts run against the real controller and that results are consistent.
/// They do NOT measure rendering speed: that needs a device.
BenchRunner _runner() => BenchRunner(
      BenchHost(attach: (_) {}, pump: () async {}, setView: (_, _) {}),
      rasterize: false,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => DrawingProbe.instance.disable());

  test('scenario ids are unique and brushes exist', () {
    final ids = BenchScenarios.all.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final id in [BenchScenarios.ibis, BenchScenarios.wet, BenchScenarios.dry]) {
      expect(BuiltInBrushes.byId(id), isNotNull, reason: id);
    }
  });

  for (final scenario in BenchScenarios.all) {
    test('scenario ${scenario.id} runs without errors', () async {
      final result = await _runner().run(scenario, lengthScale: 0.1);
      expect(result.errors, isEmpty);
      expect(result.snapshot['timings'], isA<Map>());
      if (scenario.id == 'save_reopen') {
        expect(result.checks['roundTripOk'], isTrue);
        expect(result.checks['jsonBytes'], greaterThan(0));
      }
      if (scenario.id == 'undo_redo_after_smudge') {
        expect(result.checks['undoRedoRestoredCount'], isTrue);
        expect(result.checks['strokesAfter8Undo'], lessThan(result.checks['strokesBefore'] as int));
      }
    });
  }

  test('report summary and JSON list every scenario', () async {
    final result = await _runner().run(BenchScenarios.all.first, lengthScale: 0.1);
    final text = BenchReport.summary([result], quick: true);
    expect(text, contains(result.id));
    expect(BenchReport.pretty([result], quick: true), contains('"schema": 1'));
  });

  test('planner cost of re-planning a growing live stroke (CI log only)', () {
    // Today the live smudge preview re-plans the whole stroke every frame.
    // This prints how that cost grows; it asserts only correctness.
    final brush = BuiltInBrushes.byId(BenchScenarios.ibis)!;
    SketchStroke prefix(int n) => SketchStroke(
          brushKey: brush.id,
          colorArgb: 0xFF3366FF,
          size: 60,
          opacity: 1,
          flow: 1,
          seed: 7,
          points: [for (var i = 0; i < n; i++) StrokePoint(x: 100 + i * 2.0, y: 300 + (i % 50) * 1.0, t: i * 8)],
        );

    final full = SmudgePlanner.plan(prefix(1200), brush);
    expect(full, isNotEmpty);
    expect(SmudgePlanner.plan(prefix(1200), brush).length, full.length);

    final watch = Stopwatch()..start();
    SmudgePlanner.plan(prefix(1200), brush);
    final singleUs = watch.elapsedMicroseconds;

    watch
      ..reset()
      ..start();
    var calls = 0;
    for (var n = 20; n <= 1200; n += 20) {
      SmudgePlanner.plan(prefix(n), brush);
      calls++;
    }
    final replanUs = watch.elapsedMicroseconds;
    debugPrint('PLANNER single full plan: ${singleUs / 1000} ms; '
        'replanning every 20 points ($calls frames): ${replanUs / 1000} ms '
        '(x${(replanUs / (singleUs == 0 ? 1 : singleUs)).toStringAsFixed(1)} of one plan)');
  });
}
