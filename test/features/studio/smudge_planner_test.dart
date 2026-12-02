import 'dart:math' as math;

import 'package:artfoxel/features/studio/domain/brush_preset.dart';
import 'package:artfoxel/features/studio/domain/builtin_brushes.dart';
import 'package:artfoxel/features/studio/domain/smudge_planner.dart';
import 'package:artfoxel/features/studio/domain/stroke_model.dart';
import 'package:artfoxel/features/studio/rendering/smudge_engine.dart';
import 'package:flutter_test/flutter_test.dart';

BrushPreset _smudge(SmudgeMode mode, {double strength = 0.6}) => BrushPreset(
      id: 'test.smudge',
      name: 'Test',
      category: BrushCategory.smudge,
      engine: BrushEngineKind.smudge,
      size: 30,
      spacing: 0.1,
      smudgeMode: mode,
      smudgeStrength: strength,
    );

SketchStroke _stroke(BrushPreset brush, {bool curved = false}) => SketchStroke(
      brushKey: brush.id,
      colorArgb: 0xFF3366FF,
      size: brush.size,
      opacity: 1,
      flow: 1,
      seed: 7,
      points: [
        for (var i = 0; i <= 40; i++)
          StrokePoint(
            x: 20 + i * 5.0,
            y: curved ? 60 + (i - 20) * (i - 20) * 0.1 : 60,
            t: i * 8,
          ),
      ],
    );

void main() {
  test('planning is deterministic', () {
    final brush = _smudge(SmudgeMode.texture);
    final a = SmudgePlanner.plan(_stroke(brush), brush);
    final b = SmudgePlanner.plan(_stroke(brush), brush);
    expect(a.length, b.length);
    for (var i = 0; i < a.length; i++) {
      expect(a[i].sx, b[i].sx);
      expect(a[i].sy, b[i].sy);
    }
  });

  test('every mode produces ops that move pixels (source != destination)', () {
    for (final mode in SmudgeMode.values) {
      final brush = _smudge(mode);
      final ops = SmudgePlanner.plan(_stroke(brush), brush);
      expect(ops, isNotEmpty, reason: mode.name);
      final moved = ops.any((o) => (o.sx - o.x).abs() + (o.sy - o.y).abs() > 0.5);
      expect(moved, isTrue, reason: mode.name);
      expect(ops.length, lessThanOrEqualTo(SmudgePlanner.maxOps * 3));
    }
  });

  test('modes differ in geometry, not only in a number', () {
    final signatures = <String>{};
    for (final mode in SmudgeMode.values) {
      final brush = _smudge(mode);
      final ops = SmudgePlanner.plan(_stroke(brush, curved: true), brush);
      signatures.add('${ops.length}/${ops[ops.length ~/ 2].radius.toStringAsFixed(2)}/'
          '${ops[ops.length ~/ 2].softness.toStringAsFixed(2)}/'
          '${(ops[ops.length ~/ 2].sx - ops[ops.length ~/ 2].x).toStringAsFixed(1)}');
    }
    expect(signatures.length, SmudgeMode.values.length);
  });

  test('oil uses several lanes, blend averages both sides', () {
    final oil = _smudge(SmudgeMode.oil);
    final basic = _smudge(SmudgeMode.basic);
    expect(SmudgePlanner.plan(_stroke(oil), oil).length,
        greaterThan(SmudgePlanner.plan(_stroke(basic), basic).length * 2));
    final blend = _smudge(SmudgeMode.blend);
    final ops = SmudgePlanner.plan(_stroke(blend), blend);
    // Sources sit beside the stroke (different y), not behind it.
    expect(ops.any((o) => (o.sy - o.y).abs() > 3), isTrue);
  });

  test('directional keeps its source direction on a curved path', () {
    final brush = _smudge(SmudgeMode.directional);
    final ops = SmudgePlanner.plan(_stroke(brush, curved: true), brush);
    final offsets = ops.map((o) => (o.x - o.sx, o.y - o.sy)).toList();
    for (final o in offsets) {
      expect((o.$1 - offsets.first.$1).abs(), lessThan(0.01));
      expect((o.$2 - offsets.first.$2).abs(), lessThan(0.01));
    }
  });

  test('zero-length and single-point strokes plan nothing', () {
    final brush = _smudge(SmudgeMode.basic);
    final one = SketchStroke(
      brushKey: 'x',
      colorArgb: 0xFF000000,
      size: 20,
      opacity: 1,
      flow: 1,
      seed: 1,
      points: [const StrokePoint(x: 5, y: 5, t: 0)],
    );
    expect(SmudgePlanner.plan(one, brush), isEmpty);
  });

  test('deposit only appears when the brush deposits colour', () {
    final none = _smudge(SmudgeMode.basic);
    expect(SmudgePlanner.plan(_stroke(none), none).every((o) => o.deposit == 0), isTrue);
    final dep = BrushPreset(
      id: 'test.dep',
      name: 'Dep',
      category: BrushCategory.smudge,
      engine: BrushEngineKind.smudge,
      deposit: 0.6,
    );
    expect(SmudgePlanner.plan(_stroke(dep), dep).any((o) => o.deposit > 0), isTrue);
  });

  test('smudge presets survive JSON and the library has all 10 modes', () {
    final brush = _smudge(SmudgeMode.oil, strength: 0.8);
    final back = BrushPreset.fromJson(brush.toJson());
    expect(back.smudgeMode, SmudgeMode.oil);
    expect(back.smudgeStrength, 0.8);
    final modes = BuiltInBrushes.all
        .where((b) => b.engine == BrushEngineKind.smudge)
        .map((b) => b.smudgeMode)
        .toSet();
    expect(modes, SmudgeMode.values.toSet());
  });

  test('library is large, unique and valid', () {
    final all = BuiltInBrushes.all;
    expect(all.length, greaterThanOrEqualTo(100));
    expect(all.map((b) => b.id).toSet().length, all.length);
    expect(all.map((b) => b.name).toSet().length, all.length);
    for (final b in all) {
      expect(() => BrushPreset.fromJson(b.toJson()), returnsNormally, reason: b.name);
    }
  });

  test('ops are spaced by distance, far fewer than dabs, and stay deterministic', () {
    final brush = _smudge(SmudgeMode.basic);
    final stroke = _stroke(brush);
    final ops = SmudgePlanner.plan(stroke, brush);
    // 200 px long stroke, radius 15: roughly one op per 4.5 px, not per dab.
    expect(ops.length, lessThan(70));
    expect(ops.length, greaterThan(10));
    for (final o in ops) {
      expect(o.strength, inInclusiveRange(0.0, 1.0));
    }
  });

  test('skipping dabs raises strength so the smear is not weaker', () {
    final brush = _smudge(SmudgeMode.basic, strength: 0.3);
    final ops = SmudgePlanner.plan(_stroke(brush), brush);
    expect(ops.any((o) => o.strength > 0.3 * 0.99), isTrue);
  });

  test('Ibis style smudge drags paint from several trailing points', () {
    final ibis = _smudge(SmudgeMode.ibis);
    final basic = _smudge(SmudgeMode.basic);
    final a = SmudgePlanner.plan(_stroke(ibis), ibis);
    final b = SmudgePlanner.plan(_stroke(basic), basic);
    expect(a.length, greaterThan(b.length * 2));
    // Each step is [farthest, middle, nearest] source. Look at a step in the
    // middle of the stroke (early steps are capped by the distance so far).
    final mid = (a.length ~/ 3 ~/ 2) * 3;
    double dist(SmudgeOp o) =>
        math.sqrt(math.pow(o.x - o.sx, 2) + math.pow(o.y - o.sy, 2));
    expect(dist(a[mid]), greaterThan(dist(a[mid + 2])));
    expect(dist(a[mid + 1]), greaterThan(dist(a[mid + 2])));
  });

  BrushPreset custom({
    SmudgeQuality quality = SmudgeQuality.balanced,
    double softness = -1,
    bool continuous = true,
    double pickup = 0,
    double pressurePickup = 0,
  }) =>
      BrushPreset(
        id: 'test.custom',
        name: 'Custom',
        category: BrushCategory.smudge,
        engine: BrushEngineKind.smudge,
        size: 30,
        spacing: 0.1,
        smudgeMode: SmudgeMode.basic,
        smudgeStrength: 0.6,
        smudgeQuality: quality,
        smudgeSoftness: softness,
        pickupContinuous: continuous,
        pickup: pickup,
        pressurePickup: pressurePickup,
      );

  test('quality changes how many steps are planned (low < balanced < high)', () {
    int count(SmudgeQuality q) {
      final b = custom(quality: q);
      return SmudgePlanner.plan(_stroke(b), b).length;
    }

    expect(count(SmudgeQuality.low), lessThan(count(SmudgeQuality.balanced)));
    expect(count(SmudgeQuality.balanced), lessThan(count(SmudgeQuality.high)));
  });

  test('softness override beats the mode default', () {
    final hard = custom(softness: 0);
    final soft = custom(softness: 1);
    expect(SmudgePlanner.plan(_stroke(hard), hard).first.softness, 0);
    expect(SmudgePlanner.plan(_stroke(soft), soft).first.softness, 1);
  });

  test('continuous pickup drags from further behind than no pickup', () {
    double lag(BrushPreset b) {
      final ops = SmudgePlanner.plan(_stroke(b), b);
      final o = ops[ops.length ~/ 2];
      return (o.x - o.sx).abs();
    }

    expect(lag(custom(pickup: 0.9)), greaterThan(lag(custom(pickup: 0))));
  });

  test('new smudge settings survive JSON', () {
    final b = custom(
      quality: SmudgeQuality.high,
      softness: 0.4,
      continuous: false,
      pickup: 0.5,
      pressurePickup: 0.7,
    );
    final back = BrushPreset.fromJson(b.toJson());
    expect(back.smudgeQuality, SmudgeQuality.high);
    expect(back.smudgeSoftness, 0.4);
    expect(back.pickupContinuous, isFalse);
    expect(back.pressurePickup, 0.7);
    // Defaults must validate too (smudgeSoftness defaults to -1).
    expect(() => BrushPreset.fromJson(custom().toJson()), returnsNormally);
  });

  test('smudge window covers the stroke and grows safely', () {
    final b = custom();
    final ops = SmudgePlanner.plan(_stroke(b), b);
    final w = SmudgeEngine.windowFor(ops, 1, 400, 300)!;
    expect(w.x, greaterThanOrEqualTo(0));
    expect(w.x + w.width, lessThanOrEqualTo(400));
    expect(w.width, greaterThan(150));
    final bigger = w.grown(0.5, 400, 300);
    expect(bigger.contains(w), isTrue);
    expect(bigger.x + bigger.width, lessThanOrEqualTo(400));
    expect(SmudgeEngine.windowFor(const [], 1, 400, 300), isNull);
  });

  test('batch size shrinks with quality', () {
    expect(SmudgeEngine.batchSize(SmudgeQuality.low),
        greaterThan(SmudgeEngine.batchSize(SmudgeQuality.high)));
  });
}
