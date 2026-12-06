import 'package:artfoxel/features/studio/diagnostics/drawing_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => DrawingProbe.instance.disable());

  test('probe is off by default and hooks record nothing', () {
    final probe = DrawingProbe.instance..disable();
    expect(probe.enabled, isFalse);
    expect(DrawingProbe.begin(), isNull);
    DrawingProbe.end('x', DrawingProbe.begin());
    DrawingProbe.count('c');
    DrawingProbe.imageAlloc(10, 10);
    DrawingProbe.inputArrived();
    DrawingProbe.painted();
    probe.enableForTest();
    final snap = probe.snapshot();
    expect((snap['timings'] as Map), isEmpty);
    expect((snap['counters'] as Map), isEmpty);
  });

  test('timings, counters and image allocations are recorded when enabled', () {
    final probe = DrawingProbe.instance..enableForTest();
    final token = DrawingProbe.begin();
    expect(token, isNotNull);
    DrawingProbe.end('a', token);
    probe.recordMicros('b', 2000);
    probe.recordMicros('b', 4000);
    DrawingProbe.count('points', 5);
    DrawingProbe.count('points', 7);
    DrawingProbe.imageAlloc(100, 50);
    final snap = probe.snapshot();
    final timings = snap['timings'] as Map;
    expect((timings['a'] as Map)['count'], 1);
    final b = timings['b'] as Map;
    expect(b['count'], 2);
    expect(b['meanMs'], 3.0);
    expect(b['maxMs'], 4.0);
    final counters = snap['counters'] as Map;
    expect(counters['points'], 12);
    expect(counters['image.allocs'], 1);
    expect(counters['image.allocBytes'], 100 * 50 * 4);
  });

  test('percentiles follow the sorted samples', () {
    final probe = DrawingProbe.instance..enableForTest();
    for (var i = 1; i <= 100; i++) {
      probe.recordMicros('p', i * 1000);
    }
    final p = (probe.snapshot()['timings'] as Map)['p'] as Map;
    expect(p['count'], 100);
    expect(p['p50Ms'], closeTo(50, 1.5));
    expect(p['p95Ms'], closeTo(95, 1.5));
    expect(p['maxMs'], 100.0);
  });

  test('frame jank counts use the budget', () {
    final probe = DrawingProbe.instance..enableForTest(budgetMs: 16);
    probe.addFrameForTest(2, 3, 10);
    probe.addFrameForTest(2, 20, 25); // jank
    probe.addFrameForTest(2, 40, 50); // severe jank (> 2x budget)
    final f = probe.snapshot()['frames'] as Map;
    expect(f['count'], 3);
    expect(f['jank'], 2);
    expect(f['severeJank'], 1);
  });

  test('input latency pairs the first input with the next paint', () {
    final probe = DrawingProbe.instance..enableForTest();
    DrawingProbe.inputArrived();
    DrawingProbe.inputArrived(); // keeps the oldest pending input
    DrawingProbe.painted();
    DrawingProbe.painted(); // nothing pending, ignored
    final t = (probe.snapshot()['timings'] as Map)['input.toPaint'] as Map;
    expect(t['count'], 1);
  });

  test('reset clears everything', () {
    final probe = DrawingProbe.instance..enableForTest();
    probe.recordMicros('z', 1000);
    DrawingProbe.count('k');
    probe.reset();
    final snap = probe.snapshot();
    expect((snap['timings'] as Map), isEmpty);
    expect((snap['counters'] as Map), isEmpty);
  });
}
