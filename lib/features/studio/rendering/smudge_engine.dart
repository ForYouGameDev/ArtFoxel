import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../domain/brush_preset.dart';
import '../domain/smudge_planner.dart';
import '../domain/stroke_model.dart';
import 'brush_resources.dart';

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
    paintOps(canvas, ops, source, scale);
  }

  /// Draws [ops] (document coordinates) taking pixels from [source].
  static void paintOps(
    Canvas canvas,
    List<SmudgeOp> ops,
    ui.Image source,
    double scale,
  ) {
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
    for (final op in ops) {
      _paintOp(canvas, op, patch);
    }
    shader.dispose();
  }

  /// Renders [ops] on top of [start] into a NEW image (the caller owns it and
  /// must dispose it). [start] is never changed or disposed. Used to keep the
  /// live preview cheap: finished ops are baked once instead of re-drawn on
  /// every frame.
  static ui.Image bake(
    ui.Image start,
    List<SmudgeOp> ops,
    ui.Image source,
    double scale,
    int docWidth,
    int docHeight, {
    Rect? clipBox,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    canvas.drawImageRect(
      start,
      Rect.fromLTWH(0, 0, start.width.toDouble(), start.height.toDouble()),
      Rect.fromLTWH(0, 0, docWidth.toDouble(), docHeight.toDouble()),
      Paint(),
    );
    if (clipBox != null) {
      canvas.save();
      canvas.clipRect(clipBox);
    }
    paintOps(canvas, ops, source, scale);
    if (clipBox != null) canvas.restore();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (docWidth * scale).ceil(),
      (docHeight * scale).ceil(),
    );
    picture.dispose();
    return image;
  }

  static void _paintOp(Canvas canvas, SmudgeOp op, Paint patch) {
    final centre = Offset(op.x, op.y);
    final soft = op.softness > 0.06;
    // A cached white soft-edged disc is used as the feathered mask. This
    // replaces a per-op MaskFilter.blur, which was by far the most expensive
    // part of smudging.
    final tip = soft ? BrushResources.softTip((1 - op.softness).clamp(0.0, 0.9)) : null;

    if (tip != null) {
      final reach = op.radius * (1 + op.softness * 0.5);
      final rect = Rect.fromCircle(center: centre, radius: reach);
      final tipRect = Rect.fromLTWH(0, 0, tip.width.toDouble(), tip.height.toDouble());
      final bounds = rect.inflate(2);

      // Make room where the moved pixels will land.
      canvas.drawImageRect(
        tip,
        tipRect,
        rect,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..colorFilter = ColorFilter.mode(
            Color.fromRGBO(0, 0, 0, op.strength),
            BlendMode.srcIn,
          ),
      );
      // Lay the source patch down, shifted by (dst - src), masked by the
      // soft disc, and ADD it (BlendMode.plus): dst*(1-s) + src*s keeps the
      // alpha at 100% on opaque paint (src-over lost alpha: "whitening").
      canvas.saveLayer(
        bounds,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, op.strength)
          ..blendMode = BlendMode.plus,
      );
      canvas.saveLayer(bounds, Paint());
      canvas.save();
      canvas.translate(op.x - op.sx, op.y - op.sy);
      canvas.drawRect(rect.shift(Offset(op.sx - op.x, op.sy - op.y)), patch);
      canvas.restore();
      canvas.drawImageRect(tip, tipRect, rect, Paint()..blendMode = BlendMode.dstIn);
      canvas.restore();
      canvas.restore();
      if (op.deposit > 0.01) {
        canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
        canvas.drawImageRect(
          tip,
          tipRect,
          rect,
          Paint()
            ..colorFilter = ColorFilter.mode(
              Color(op.depositColor).withValues(alpha: op.deposit * 0.5),
              BlendMode.srcIn,
            ),
        );
        canvas.restore();
      }
      return;
    }

    // Hard edge (or images unavailable, as in unit tests).
    final sigma = op.softness * op.radius * 0.45;
    final mask = sigma > 0.3 ? MaskFilter.blur(BlurStyle.normal, sigma) : null;
    final reach = op.radius * (1 + op.softness * 0.9);
    final bounds = Rect.fromCircle(center: centre, radius: reach + 2);
    canvas.drawCircle(
      centre,
      op.radius,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = Color.fromRGBO(0, 0, 0, op.strength)
        ..maskFilter = mask,
    );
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
    patch.maskFilter = null;
    canvas.restore();
    canvas.restore();
    if (op.deposit > 0.01) {
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
      canvas.drawCircle(
        centre,
        op.radius,
        Paint()
          ..color = Color(op.depositColor).withValues(alpha: op.deposit * 0.5)
          ..maskFilter = mask,
      );
      canvas.restore();
    }
  }
}
