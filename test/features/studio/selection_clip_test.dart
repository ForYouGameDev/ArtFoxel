import 'dart:convert';
import 'dart:ui';

import 'package:artfoxel/features/studio/domain/alpha_mask.dart';
import 'package:artfoxel/features/studio/domain/stroke_model.dart';
import 'package:artfoxel/features/studio/rendering/stroke_clip.dart';
import 'package:flutter_test/flutter_test.dart';

SketchStroke _stroke(AlphaMask? clip) => SketchStroke(
      brushKey: 'b',
      colorArgb: 0xFF112233,
      size: 10,
      opacity: 1,
      flow: 1,
      seed: 1,
      points: const [StrokePoint(x: 1, y: 1, t: 0), StrokePoint(x: 5, y: 5, t: 10)],
      clip: clip,
    );

void main() {
  test('stroke clip survives JSON and copyWith', () {
    final mask = AlphaMask.rect(20, 20, const Rect.fromLTWH(2, 2, 8, 8));
    final back = SketchStroke.fromJson(
        jsonDecode(jsonEncode(_stroke(mask).toJson())) as Map<String, dynamic>);
    expect(back.clip, isNotNull);
    expect(back.clip!.at(5, 5), 255);
    expect(back.clip!.at(15, 15), 0);
    expect(_stroke(mask).copyWith(size: 4).clip, same(mask));
    expect(_stroke(null).toJson().containsKey('cl'), isFalse);
  });

  test('damaged clip data keeps the stroke', () {
    final json = _stroke(null).toJson()..['cl'] = {'bad': 1};
    expect(SketchStroke.fromJson(json).clip, isNull);
  });

  test('docBounds scales mask pixels to document pixels', () {
    final mask = AlphaMask.rect(10, 10, const Rect.fromLTWH(2, 2, 4, 4));
    final box = StrokeClip.docBounds(mask, 100, 100)!;
    expect(box.left, closeTo(20, 1));
    expect(box.right, closeTo(60, 1));
  });
}
