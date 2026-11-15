part of 'sketch_controller.dart';

/// Colour fill (paint bucket).
///
/// The click is flood-filled on the pixels of the active layer (or of the whole
/// visible picture), at the same high resolution as selections. The colour
/// goes onto a "Fill" image layer directly *below* the active layer, so the
/// line art stays untouched on top and the fill is one undo step. Repeated
/// fills under the same layer are merged into one Fill layer.
extension SketchFillActions on SketchController {
  void setFillTolerance(int value) {
    fillTolerance = value.clamp(0, 255);
    _notify();
  }

  void setFillGapClose(int value) {
    fillGapClose = value.clamp(0, 12);
    _notify();
  }

  void setFillGrow(int value) {
    fillGrow = value.clamp(0, 4);
    _notify();
  }

  void setFillContiguous(bool value) {
    fillContiguous = value;
    _notify();
  }

  void setFillAllLayers(bool value) {
    fillAllLayers = value;
    _notify();
  }

  static const String fillLayerName = 'Fill';

  Future<void> fillAt(Offset doc) async {
    if (fillBusy) return;
    final layer = activeLayer;
    if (layer.isGroup) {
      _notice('Select a layer (not a group) to fill under.');
      return;
    }
    if (doc.dx < 0 || doc.dy < 0 || doc.dx >= data.width || doc.dy >= data.height) return;
    fillBusy = true;
    _notify();
    try {
      final pixels = await _renderPixels(
        layer: fillAllLayers ? null : layer,
        background: fillAllLayers,
      );
      if (pixels == null) return;
      final (w, h) = _maskSize;
      final p = _toMask(doc);

      // Reuse the Fill layer right under the active layer when it matches.
      final below = LayerOps.siblingBelow(data, layer);
      final reuse = below != null &&
          below.isImage &&
          below.name == fillLayerName &&
          below.image != null &&
          below.image!.width == w &&
          below.image!.height == h
          ? below
          : null;

      final job = _FillJob(
        pixels: pixels,
        w: w,
        h: h,
        sx: p.dx.floor(),
        sy: p.dy.floor(),
        tolerance: fillTolerance,
        gapClose: fillGapClose,
        grow: fillGrow,
        contiguous: fillContiguous,
        clip: selection != null && selection!.width == w && selection!.height == h
            ? Uint8List.fromList(selection!.data)
            : null,
        argb: colorArgb,
        opacity: opacity,
        existing: reuse?.image == null ? null : Uint8List.fromList(reuse!.image!.rgba),
      );
      final result = await compute(_runFill, job);
      if (result == null) {
        _notice('Nothing to fill there.');
        return;
      }
      _guard(() {
        _recordStructural('Fill', () {
          final target = data.layerById(layer.id);
          if (target == null) return;
          final image = LayerImage(width: w, height: h, rgba: result);
          final existing = reuse == null ? null : data.layerById(reuse.id);
          if (existing != null) {
            existing.image = image;
          } else {
            final fillLayer = SketchLayerData(
              id: LayerOps.newId(data),
              name: fillLayerName,
              kind: LayerKind.image,
              image: image,
              matrix: Affine2D.scale(data.width / w, data.height / h),
            );
            LayerOps.insertBelow(data, fillLayer, belowId: target.id);
          }
          activeLayerId = target.id;
        });
      });
    } on FillException catch (error) {
      _notice(error.message);
    } catch (error, stack) {
      AppLog.error('Fill failed', error: error, stackTrace: stack);
      _notice('The fill could not be completed.');
    } finally {
      fillBusy = false;
      _notify();
    }
  }
}

/// Everything the fill needs, as plain data so it can run in an isolate.
class _FillJob {
  const _FillJob({
    required this.pixels,
    required this.w,
    required this.h,
    required this.sx,
    required this.sy,
    required this.tolerance,
    required this.gapClose,
    required this.grow,
    required this.contiguous,
    required this.clip,
    required this.argb,
    required this.opacity,
    required this.existing,
  });

  final Uint8List pixels;
  final int w, h, sx, sy;
  final int tolerance, gapClose, grow;
  final bool contiguous;
  final Uint8List? clip;
  final int argb;
  final double opacity;
  final Uint8List? existing;
}

/// Returns the straight RGBA of the Fill layer after the fill, or null when
/// the click covered nothing. Public for tests.
Uint8List? runFillForTest(
  Uint8List pixels,
  int w,
  int h,
  int sx,
  int sy, {
  int tolerance = 24,
  int gapClose = 0,
  int grow = 1,
  bool contiguous = true,
  int argb = 0xFFFF0000,
  double opacity = 1,
}) =>
    _runFill(_FillJob(
      pixels: pixels,
      w: w,
      h: h,
      sx: sx,
      sy: sy,
      tolerance: tolerance,
      gapClose: gapClose,
      grow: grow,
      contiguous: contiguous,
      clip: null,
      argb: argb,
      opacity: opacity,
      existing: null,
    ));

Uint8List? _runFill(_FillJob j) {
  final mask = BucketFill.compute(
    j.pixels,
    j.w,
    j.h,
    j.sx,
    j.sy,
    FillOptions(
      tolerance: j.tolerance,
      contiguous: j.contiguous,
      gapClose: j.gapClose,
      antiAlias: true,
    ),
  );
  // Grow under the lines so anti-aliased line edges never leave a white halo.
  var data = mask.data;
  for (var r = 0; r < j.grow; r++) {
    data = _dilate(data, j.w, j.h);
  }
  final clip = j.clip;
  if (clip != null) {
    final clipped = Uint8List(data.length);
    for (var i = 0; i < data.length; i++) {
      clipped[i] = data[i] * clip[i] ~/ 255;
    }
    data = clipped;
  }
  var any = false;
  for (final v in data) {
    if (v != 0) {
      any = true;
      break;
    }
  }
  if (!any) return null;
  final out = j.existing != null ? Uint8List.fromList(j.existing!) : Uint8List(j.w * j.h * 4);
  FillPaint.apply(
    out,
    j.w,
    j.h,
    SelectionMask(j.w, j.h, data),
    FillPaint.solid(j.argb | 0xFF000000),
    opacity: j.opacity,
  );
  return out;
}

/// 3x3 maximum filter (one pixel of growth).
Uint8List _dilate(Uint8List src, int w, int h) {
  final tmp = Uint8List(src.length);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      var m = src[row + x];
      if (x > 0 && src[row + x - 1] > m) m = src[row + x - 1];
      if (x < w - 1 && src[row + x + 1] > m) m = src[row + x + 1];
      tmp[row + x] = m;
    }
  }
  final out = Uint8List(src.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var m = tmp[y * w + x];
      if (y > 0 && tmp[(y - 1) * w + x] > m) m = tmp[(y - 1) * w + x];
      if (y < h - 1 && tmp[(y + 1) * w + x] > m) m = tmp[(y + 1) * w + x];
      out[y * w + x] = m;
    }
  }
  return out;
}
