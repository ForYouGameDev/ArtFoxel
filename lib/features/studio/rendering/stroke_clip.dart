import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../core/diagnostics/app_log.dart';
import '../domain/alpha_mask.dart';

/// Clips a brush stroke to the selection that was active when it was drawn.
///
/// The selection mask is turned into a small GPU image (built synchronously
/// from row runs, then cached per mask instance) and applied with a
/// `dstIn` layer, so soft (feathered) selection edges paint softly.
abstract final class StrokeClip {
  static final Expando<ui.Image> _plain = Expando<ui.Image>('clip');
  static final Expando<ui.Image> _inverse = Expando<ui.Image>('clipInv');

  /// Runs [draw] so that its effect only lands inside [clip]. When [clip] is
  /// null (or its image cannot be built) [draw] simply runs unclipped.
  ///
  /// [erase] strokes cannot be drawn into a transparent layer (erasing
  /// nothing), so they use the identity  dst * (1 - cover * mask)  built from
  /// the inverse mask instead.
  static void paint(
    Canvas canvas,
    Rect docRect,
    AlphaMask? clip,
    void Function() draw, {
    bool erase = false,
  }) {
    final image = clip == null ? null : imageFor(clip, inverse: erase);
    if (clip == null || image == null) {
      draw();
      return;
    }
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    if (erase) {
      canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
      canvas.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
      draw();
      canvas.drawImageRect(image, src, docRect, Paint()..filterQuality = FilterQuality.low);
      canvas.restore();
    } else {
      canvas.saveLayer(docRect, Paint());
      draw();
      canvas.drawImageRect(
        image,
        src,
        docRect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..filterQuality = FilterQuality.low,
      );
      canvas.restore();
    }
  }

  /// Bounding rectangle of the selection in document coordinates.
  static Rect? docBounds(AlphaMask clip, double docWidth, double docHeight) {
    final b = clip.bounds();
    if (b == null) return null;
    final sx = docWidth / clip.width, sy = docHeight / clip.height;
    return Rect.fromLTRB(b.left * sx, b.top * sy, b.right * sx, b.bottom * sy);
  }

  static ui.Image? imageFor(AlphaMask mask, {bool inverse = false}) {
    final cache = inverse ? _inverse : _plain;
    final cached = cache[mask];
    if (cached != null) return cached;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final paint = Paint()..isAntiAlias = false;
      final w = mask.width, h = mask.height;
      final data = mask.data;
      for (var y = 0; y < h; y++) {
        var x = 0;
        final row = y * w;
        while (x < w) {
          final v = inverse ? 255 - data[row + x] : data[row + x];
          var end = x + 1;
          while (end < w && (inverse ? 255 - data[row + end] : data[row + end]) == v) {
            end++;
          }
          if (v != 0) {
            paint.color = Color.fromARGB(v, 255, 255, 255);
            canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), (end - x).toDouble(), 1), paint);
          }
          x = end;
        }
      }
      final picture = recorder.endRecording();
      final image = picture.toImageSync(w, h);
      picture.dispose();
      cache[mask] = image;
      return image;
    } catch (error, stack) {
      AppLog.error('Selection clip image failed', error: error, stackTrace: stack);
      return null;
    }
  }
}
