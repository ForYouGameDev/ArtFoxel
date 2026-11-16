import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../domain/brush_preset.dart';
import '../domain/smudge_planner.dart';
import '../domain/stroke_model.dart';

/// Paints a smudge stroke by moving real pixels of [source] (the layer as it
/// was before the stroke) with GPU image shaders. No blur filter is applied
/// to the artwork: the only feathering is on the *mask* of each patch.
abstract final class SmudgeEngine {
  /// [canvas] must already be in document coordinates and [source] must be
  /// the layer raster whose pixels are `scale` times the document size.
  static void paintOver(
    Canvas canvas,
    SketchStroke stroke,
    BrushPreset brush,
    ui.Image source,
    double scale,
  ) {
    final ops = SmudgePlanner.plan(stroke, brush);
    if (ops.isEmpty) return;
    final inv = 1 / scale;
    final matrix = Float64List.fromList(<double>[inv, 0, 0, 0, 0, inv, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    final shader = ui.ImageShader(
      source,
      TileMode.decal,
      TileMode.decal,
      matrix,
      filterQuality: FilterQuality.medium,
    );
    final patch = Paint()..shader = shader;
    final erase = Paint()..blendMode = BlendMode.dstOut;
    for (final op in ops) {
      final sigma = op.softness * op.radius * 0.45;
      final mask = sigma > 0.3 ? MaskFilter.blur(BlurStyle.normal, sigma) : null;
      final reach = op.radius * (1 + op.softness * 0.9);
      final bounds = Rect.fromCircle(center: Offset(op.x, op.y), radius: reach + 2);
      // Make room where the moved pixels will land.
      erase
        ..color = Color.fromRGBO(0, 0, 0, op.strength)
        ..maskFilter = mask;
      canvas.drawCircle(Offset(op.x, op.y), op.radius, erase);
      // Lay the source patch down, shifted by (dst - src). The patch is ADDED
      // (BlendMode.plus) to the room made above: dst*(1-s) + src*s is an exact
      // mix of the two colours and keeps the alpha at 100% on opaque paint.
      // (Compositing it with the normal src-over lost alpha on every dab, which
      // let the white page show through: that was the "whitening".)
      canvas.saveLayer(
        bounds,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, op.strength)
          ..blendMode = BlendMode.plus,
      );
      canvas.save();
      canvas.translate(op.x - op.sx, op.y - op.sy);
      patch.maskFilter = mask;
      canvas.drawCircle(Offset(op.sx, op.sy), op.radius, patch);
      canvas.restore();
      canvas.restore();
      if (op.deposit > 0.01) {
        canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
        canvas.drawCircle(
          Offset(op.x, op.y),
          op.radius,
          Paint()
            ..color = Color(op.depositColor).withValues(alpha: op.deposit * 0.5)
            ..maskFilter = mask,
        );
        canvas.restore();
      }
    }
    shader.dispose();
  }
}
