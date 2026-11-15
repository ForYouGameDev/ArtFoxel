import 'dart:typed_data';

import 'package:artfoxel/features/studio/application/sketch_controller.dart';
import 'package:artfoxel/features/studio/domain/canvas_document.dart';
import 'package:artfoxel/features/studio/domain/layer_ops.dart';
import 'package:artfoxel/features/studio/domain/sketch_document_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// White 24x24 page with a black 12x12 square outline (2px thick) at (6,6).
Uint8List _outline({int gap = 0}) {
  const w = 24, h = 24;
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    px[i * 4] = 255;
    px[i * 4 + 1] = 255;
    px[i * 4 + 2] = 255;
    px[i * 4 + 3] = 255;
  }
  void black(int x, int y) {
    final i = (y * w + x) * 4;
    px[i] = px[i + 1] = px[i + 2] = 0;
  }

  for (var x = 6; x < 18; x++) {
    for (var t = 0; t < 2; t++) {
      black(x, 6 + t);
      black(x, 16 + t);
    }
  }
  for (var y = 6; y < 18; y++) {
    for (var t = 0; t < 2; t++) {
      black(6 + t, y);
      // Optional gap in the right wall.
      if (!(gap > 0 && y >= 11 && y < 11 + gap)) black(16 + t, y);
    }
  }
  return px;
}

int _alphaAt(Uint8List rgba, int x, int y) => rgba[(y * 24 + x) * 4 + 3];

void main() {
  test('fill stays inside a closed outline', () {
    final out = runFillForTest(_outline(), 24, 24, 12, 12, grow: 0)!;
    expect(_alphaAt(out, 12, 12), 255);
    expect(_alphaAt(out, 9, 9), 255);
    expect(_alphaAt(out, 1, 1), 0, reason: 'outside the outline');
    expect(_alphaAt(out, 6, 6), 0, reason: 'on the line itself');
    expect(out[(12 * 24 + 12) * 4], 255, reason: 'red channel');
    expect(out[(12 * 24 + 12) * 4 + 1], 0);
  });

  test('a gap leaks the fill unless gap closing is on', () {
    final leaky = runFillForTest(_outline(gap: 2), 24, 24, 12, 12, grow: 0)!;
    expect(_alphaAt(leaky, 1, 1), 255, reason: 'leaked to the outside');
    final sealed = runFillForTest(_outline(gap: 2), 24, 24, 12, 12, grow: 0, gapClose: 4)!;
    expect(_alphaAt(sealed, 12, 12), 255);
    expect(_alphaAt(sealed, 1, 1), 0, reason: 'gap closing keeps it inside');
  });

  test('grow pushes the fill under the line', () {
    final a = runFillForTest(_outline(), 24, 24, 12, 12, grow: 0)!;
    final b = runFillForTest(_outline(), 24, 24, 12, 12, grow: 1)!;
    expect(_alphaAt(a, 7, 12), 0);
    expect(_alphaAt(b, 7, 12), greaterThan(0));
  });

  test('opacity scales the fill alpha', () {
    final out = runFillForTest(_outline(), 24, 24, 12, 12, grow: 0, opacity: .5)!;
    expect(_alphaAt(out, 12, 12), inInclusiveRange(126, 129));
  });

  test('inserting below puts a layer under the target', () {
    final doc = SketchDocumentData.blank(CanvasDocument(width: 64, height: 64, backgroundColor: null));
    final top = doc.layers.first;
    final fill = SketchLayerData(id: LayerOps.newId(doc), name: 'Fill');
    LayerOps.insertBelow(doc, fill, belowId: top.id);
    expect(doc.layers.map((l) => l.name).toList(), ['Fill', top.name]);
    expect(LayerOps.siblingBelow(doc, top)?.id, fill.id);
  });
}
