import 'package:flutter/material.dart';

import '../../../core/theme/design_tokens.dart';
import '../application/sketch_controller.dart';

/// Settings for the colour fill (bucket) tool.
Future<void> showFillSheet(BuildContext context, SketchController controller) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _FillSheet(c: controller),
    ),
  );
}

class _FillSheet extends StatelessWidget {
  const _FillSheet({required this.c});

  final SketchController c;

  Widget _slider(String label, double value, double min, double max, int divisions,
      ValueChanged<double> onChanged, String shown) {
    return Row(children: [
      SizedBox(width: 118, child: Text(label)),
      Expanded(
        child: Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
      ),
      SizedBox(width: 38, child: Text(shown, textAlign: TextAlign.end)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(ArtFoxelSpacing.lg, 0, ArtFoxelSpacing.lg, ArtFoxelSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('Colour fill', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () => c.setTool(c.tool == SketchTool.fill ? SketchTool.draw : SketchTool.fill),
                icon: Icon(c.tool == SketchTool.fill ? Icons.brush_rounded : Icons.format_color_fill_rounded),
                label: Text(c.tool == SketchTool.fill ? 'Back to brush' : 'Use fill tool'),
              ),
            ]),
            const SizedBox(height: ArtFoxelSpacing.xs),
            Text(
              'Tap inside an outline to fill it with the current colour. The colour goes on a '
              '"Fill" layer under the selected layer, so your line art stays untouched. '
              'Undo removes the fill.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: ArtFoxelSpacing.sm),
            _slider('Tolerance', c.fillTolerance.toDouble(), 0, 255, 51, (v) => c.setFillTolerance(v.round()),
                '${c.fillTolerance}'),
            _slider('Close gaps', c.fillGapClose.toDouble(), 0, 12, 12, (v) => c.setFillGapClose(v.round()),
                '${c.fillGapClose}px'),
            _slider('Grow under lines', c.fillGrow.toDouble(), 0, 4, 4, (v) => c.setFillGrow(v.round()),
                '${c.fillGrow}px'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Contiguous'),
              subtitle: const Text('Off = fill every matching area, not only the one you tap.'),
              value: c.fillContiguous,
              onChanged: c.setFillContiguous,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Read all visible layers'),
              subtitle: const Text('Off = only the selected layer decides where the fill stops.'),
              value: c.fillAllLayers,
              onChanged: c.setFillAllLayers,
            ),
          ],
        ),
      ),
    );
  }
}
