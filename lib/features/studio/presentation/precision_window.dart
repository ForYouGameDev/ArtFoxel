import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../application/sketch_controller.dart';
import '../domain/canvas_document.dart';
import '../domain/canvas_input.dart';
import '../domain/canvas_viewport.dart';

/// A small floating "zoom window" for drawing or erasing in a very small
/// place: it shows the canvas magnified around a spot, and strokes drawn in it
/// land on the real canvas at that spot. Brush, eraser and smudge all work.
///
/// Drag the title bar to move the window. One finger draws; two fingers pan
/// and pinch-zoom the magnified view (or switch on "Move view" to pan with
/// one finger).
class PrecisionWindow extends StatefulWidget {
  const PrecisionWindow({
    required this.controller,
    required this.document,
    required this.focus,
    required this.painterFor,
    required this.onClose,
    super.key,
  });

  final SketchController controller;
  final CanvasDocument document;

  /// Document point shown in the middle of the window when it opens.
  final Offset focus;

  /// Paints the artwork for a viewport (the stage's own painter).
  final CustomPainter Function(CanvasViewport viewport) painterFor;
  final VoidCallback onClose;

  @override
  State<PrecisionWindow> createState() => _PrecisionWindowState();
}

class _PrecisionWindowState extends State<PrecisionWindow> {
  static const List<double> _widths = [190, 250, 320];

  double _right = 12;
  double _bottom = 56;
  int _sizeIndex = 1;
  double _zoom = 4;
  bool _moveMode = false;
  Offset _centre = Offset.zero; // document point in the window's middle
  Size _inner = const Size(250, 200);

  final Map<int, Offset> _pointers = {};
  int? _drawPointer;
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _centre = widget.focus;
  }

  Size get _innerSize {
    final w = _widths[_sizeIndex];
    return Size(w, w * 0.8);
  }

  CanvasViewport get _viewport {
    final doc = widget.document;
    final docCentre = Offset(doc.width / 2, doc.height / 2);
    return CanvasViewport(
      document: doc,
      viewportSize: _inner,
      zoom: _zoom,
      pan: -(_centre - docCentre) * _zoom,
    );
  }

  void _setZoom(double zoom) => setState(() => _zoom = zoom.clamp(1.5, 24.0).toDouble());

  CanvasInputSample _sample(PointerEvent event, Offset local) =>
      CanvasInputSample.fromPointerEvent(
        event: event,
        screenPosition: local,
        documentPosition: _viewport.screenToDocument(local),
      );

  void _down(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    final c = widget.controller;
    if (_pointers.length > 1) {
      // A second finger: stop drawing and navigate.
      if (_drawPointer != null) {
        c.cancelStroke();
        _drawPointer = null;
      }
      _navigating = true;
      return;
    }
    if (_moveMode || c.tool != SketchTool.draw) {
      _navigating = true;
      return;
    }
    _navigating = false;
    _drawPointer = event.pointer;
    c.beginStroke(_sample(event, event.localPosition));
  }

  void _move(PointerMoveEvent event) {
    final previous = _pointers[event.pointer];
    if (previous == null) return;
    final c = widget.controller;
    if (_navigating || _drawPointer != event.pointer) {
      final before = Map<int, Offset>.of(_pointers);
      _pointers[event.pointer] = event.localPosition;
      if (before.length >= 2) {
        final a0 = before.values.toList();
        final a1 = _pointers.values.toList();
        final m0 = (a0[0] + a0[1]) / 2, m1 = (a1[0] + a1[1]) / 2;
        final d0 = (a0[0] - a0[1]).distance, d1 = (a1[0] - a1[1]).distance;
        setState(() {
          if (d0 > 8) _zoom = (_zoom * d1 / d0).clamp(1.5, 24.0).toDouble();
          _centre -= (m1 - m0) / _zoom;
        });
      } else {
        setState(() => _centre -= (event.localPosition - previous) / _zoom);
      }
      return;
    }
    _pointers[event.pointer] = event.localPosition;
    c.extendStroke(_sample(event, event.localPosition));
  }

  void _up(PointerUpEvent event) {
    final c = widget.controller;
    if (_drawPointer == event.pointer) {
      c.endStroke(_sample(event, event.localPosition));
      _drawPointer = null;
    }
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty) _navigating = false;
  }

  void _cancel(PointerCancelEvent event) {
    if (_drawPointer == event.pointer) {
      widget.controller.cancelStroke();
      _drawPointer = null;
    }
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty) _navigating = false;
  }

  @override
  void dispose() {
    if (_drawPointer != null) widget.controller.cancelStroke();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _inner = _innerSize;
    final viewport = _viewport;
    return Positioned(
      right: _right,
      bottom: _bottom,
      child: Material(
        elevation: 8,
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: _inner.width,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => setState(() {
                _right = math.max(0, _right - d.delta.dx);
                _bottom = math.max(0, _bottom - d.delta.dy);
              }),
              child: SizedBox(
                height: 34,
                child: Row(children: [
                  const SizedBox(width: 6),
                  const Icon(Icons.drag_indicator_rounded, size: 18),
                  const SizedBox(width: 2),
                  _mini(Icons.remove_rounded, 'Zoom out', () => _setZoom(_zoom / 1.5)),
                  Text('${_zoom.toStringAsFixed(_zoom < 10 ? 1 : 0)}x', style: const TextStyle(fontSize: 11)),
                  _mini(Icons.add_rounded, 'Zoom in', () => _setZoom(_zoom * 1.5)),
                  _mini(
                    Icons.pan_tool_alt_outlined,
                    'Move view with one finger',
                    () => setState(() => _moveMode = !_moveMode),
                    active: _moveMode,
                  ),
                  _mini(Icons.aspect_ratio_rounded, 'Window size',
                      () => setState(() => _sizeIndex = (_sizeIndex + 1) % _widths.length)),
                  const Spacer(),
                  _mini(Icons.close_rounded, 'Close zoom window', widget.onClose),
                ]),
              ),
            ),
            SizedBox(
              width: _inner.width,
              height: _inner.height,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _cancel,
                child: ClipRect(
                  child: Stack(children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(painter: widget.painterFor(viewport)),
                      ),
                    ),
                    if (widget.controller.tool != SketchTool.draw)
                      const Positioned(
                        left: 6,
                        right: 6,
                        bottom: 4,
                        child: IgnorePointer(
                          child: Text(
                            'Pick brush, eraser or smudge to draw here',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10, color: Colors.black87),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _mini(IconData icon, String tip, VoidCallback onTap, {bool active = false}) {
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      style: active
          ? IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primaryContainer)
          : null,
      icon: Icon(icon, size: 17),
    );
  }
}
