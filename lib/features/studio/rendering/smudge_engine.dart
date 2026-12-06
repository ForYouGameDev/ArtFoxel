import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../domain/brush_preset.dart';
import '../domain/smudge_planner.dart';
import '../domain/stroke_model.dart';
import '../diagnostics/drawing_probe.dart';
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
    double scale, {
    Offset origin = Offset.zero,
  }) {
    if (ops.isEmpty) return;
    final inv = 1 / scale;
    // [origin] is where the image's top-left pixel sits in document units
    // (non-zero when [source] is a crop of the layer).
    final matrix = Float64List.fromList(<double>[
      inv, 0, 0, 0, //
      0, inv, 0, 0,
      0, 0, 1, 0,
      origin.dx, origin.dy, 0, 1,
    ]);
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
    DrawingProbe.imageAlloc((docWidth * scale).ceil(), (docHeight * scale).ceil());
    return image;
  }

  /// Steps per feedback batch. Every step of a batch reads the pixels as they
  /// were before the batch; the NEXT batch reads the result of this one, so
  /// paint that was pushed along is picked up again and carried further.
  static int batchSize(SmudgeQuality quality) => switch (quality) {
        SmudgeQuality.low => 6,
        SmudgeQuality.balanced => 3,
        SmudgeQuality.high => 2,
      };

  /// Pixel rectangle (in raster pixels) a set of ops can touch.
  static SmudgeWindow? windowFor(
    List<SmudgeOp> ops,
    double scale,
    int rasterWidth,
    int rasterHeight,
  ) {
    if (ops.isEmpty) return null;
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final o in ops) {
      final reach = o.radius * 1.6 + 3;
      l = math.min(l, math.min(o.x, o.sx) - reach);
      t = math.min(t, math.min(o.y, o.sy) - reach);
      r = math.max(r, math.max(o.x, o.sx) + reach);
      b = math.max(b, math.max(o.y, o.sy) + reach);
    }
    final x0 = (l * scale).floor().clamp(0, rasterWidth);
    final y0 = (t * scale).floor().clamp(0, rasterHeight);
    final x1 = (r * scale).ceil().clamp(0, rasterWidth);
    final y1 = (b * scale).ceil().clamp(0, rasterHeight);
    if (x1 - x0 < 1 || y1 - y0 < 1) return null;
    return SmudgeWindow(x0, y0, x1 - x0, y1 - y0);
  }

  /// Copies [window] out of [source] into a new, small image.
  static ui.Image cropWindow(ui.Image source, SmudgeWindow window) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(window.x.toDouble(), window.y.toDouble(),
          window.width.toDouble(), window.height.toDouble()),
      Rect.fromLTWH(0, 0, window.width.toDouble(), window.height.toDouble()),
      Paint()..filterQuality = FilterQuality.none,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(window.width, window.height);
    picture.dispose();
    DrawingProbe.imageAlloc(window.width, window.height);
    return image;
  }

  /// Applies one batch of [ops] to [win] (a crop at [window]) and returns the
  /// result as a NEW window image. [win] is not changed or disposed.
  static ui.Image applyBatch(
    ui.Image win,
    SmudgeWindow window,
    List<SmudgeOp> batch,
    double scale, {
    Rect? clipBox,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(win, Offset.zero, Paint()..filterQuality = FilterQuality.none);
    canvas.save();
    // Document coordinates -> window pixels.
    canvas.scale(scale);
    canvas.translate(-window.x / scale, -window.y / scale);
    if (clipBox != null) canvas.clipRect(clipBox);
    paintOps(canvas, batch, win, scale,
        origin: Offset(window.x / scale, window.y / scale));
    canvas.restore();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(window.width, window.height);
    picture.dispose();
    DrawingProbe.imageAlloc(window.width, window.height);
    return image;
  }

  /// Puts the smudged [win] back into a copy of [full] (same pixel size).
  static ui.Image composeBack(ui.Image full, ui.Image win, SmudgeWindow window) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(full, Offset.zero, Paint()..filterQuality = FilterQuality.none);
    canvas.drawImageRect(
      win,
      Rect.fromLTWH(0, 0, window.width.toDouble(), window.height.toDouble()),
      Rect.fromLTWH(window.x.toDouble(), window.y.toDouble(),
          window.width.toDouble(), window.height.toDouble()),
      Paint()
        ..blendMode = BlendMode.src
        ..filterQuality = FilterQuality.none,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(full.width, full.height);
    picture.dispose();
    DrawingProbe.imageAlloc(full.width, full.height);
    return image;
  }

  /// Renders a whole smudge stroke with feedback and returns a NEW full-size
  /// image (the caller owns it). Only the stroke's window is processed, never
  /// the whole canvas. [source] is not changed or disposed.
  static ui.Image render(
    ui.Image source,
    List<SmudgeOp> ops,
    double scale,
    SmudgeQuality quality, {
    Rect? clipBox,
  }) {
    final window = windowFor(ops, scale, source.width, source.height);
    if (window == null) return source.clone();
    var win = cropWindow(source, window);
    final size = batchSize(quality);
    for (var i = 0; i < ops.length; i += size) {
      final next = applyBatch(
        win,
        window,
        ops.sublist(i, math.min(ops.length, i + size)),
        scale,
        clipBox: clipBox,
      );
      win.dispose();
      win = next;
    }
    final result = composeBack(source, win, window);
    win.dispose();
    return result;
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

/// A pixel rectangle of the layer raster.
class SmudgeWindow {
  const SmudgeWindow(this.x, this.y, this.width, this.height);

  final int x;
  final int y;
  final int width;
  final int height;

  bool contains(SmudgeWindow other) =>
      other.x >= x &&
      other.y >= y &&
      other.x + other.width <= x + width &&
      other.y + other.height <= y + height;

  /// A bigger window around this one (so a growing stroke does not rebuild
  /// the window on every frame).
  SmudgeWindow grown(double fraction, int maxWidth, int maxHeight) {
    final dx = (width * fraction).ceil() + 32;
    final dy = (height * fraction).ceil() + 32;
    final x0 = math.max(0, x - dx);
    final y0 = math.max(0, y - dy);
    final x1 = math.min(maxWidth, x + width + dx);
    final y1 = math.min(maxHeight, y + height + dy);
    return SmudgeWindow(x0, y0, x1 - x0, y1 - y0);
  }
}

/// Live preview state for the smudge stroke being drawn. Finished batches are
/// baked once into a window image; each frame only the newest few steps are
/// drawn on top. Never reads pixels back from the GPU.
class SmudgeLiveSession {
  SmudgeLiveSession({
    required this.layerId,
    required this.seed,
    required this.source,
    required this.scale,
  });

  final String layerId;
  final int seed;
  final ui.Image source;
  final double scale;

  SmudgeWindow? _window;
  ui.Image? _win;
  int _applied = 0;

  /// Steps that may still change as the stroke grows stay un-baked.
  static const int unstableTail = 8;
  static const int maxBatchesPerFrame = 6;

  void dispose() {
    _win?.dispose();
    _win = null;
    _window = null;
    _applied = 0;
  }

  /// Draws the preview of [ops] into [canvas] (document coordinates).
  void paint(
    Canvas canvas,
    List<SmudgeOp> ops,
    SmudgeQuality quality, {
    Rect? clipBox,
  }) {
    final needed = SmudgeEngine.windowFor(ops, scale, source.width, source.height);
    if (needed == null) return;
    final size = SmudgeEngine.batchSize(quality);
    final stable = math.max(0, ops.length - unstableTail);
    final bakeable = (stable ~/ size) * size;

    var window = _window;
    if (window == null || !window.contains(needed) || _applied > bakeable) {
      _win?.dispose();
      window = needed.grown(0.5, source.width, source.height);
      _window = window;
      _win = SmudgeEngine.cropWindow(source, window);
      _applied = 0;
    }
    var batches = 0;
    while (_applied < bakeable && batches < maxBatchesPerFrame) {
      final next = SmudgeEngine.applyBatch(
        _win!,
        window,
        ops.sublist(_applied, _applied + size),
        scale,
        clipBox: clipBox,
      );
      _win!.dispose();
      _win = next;
      _applied += size;
      batches++;
    }

    final win = _win!;
    final inv = 1 / scale;
    // Replace the layer pixels inside the window by the baked result...
    canvas.drawImageRect(
      win,
      Rect.fromLTWH(0, 0, window.width.toDouble(), window.height.toDouble()),
      Rect.fromLTWH(window.x * inv, window.y * inv, window.width * inv, window.height * inv),
      Paint()
        ..blendMode = BlendMode.src
        ..filterQuality = FilterQuality.none,
    );
    // ...then draw the not-yet-baked newest steps on top, reading from it.
    final tail = ops.sublist(_applied);
    if (tail.isEmpty) return;
    if (clipBox != null) {
      canvas.save();
      canvas.clipRect(clipBox);
    }
    SmudgeEngine.paintOps(canvas, tail, win, scale,
        origin: Offset(window.x * inv, window.y * inv));
    if (clipBox != null) canvas.restore();
  }
}

