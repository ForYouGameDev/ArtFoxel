import 'package:flutter/material.dart';

import '../application/sketch_controller.dart';
import '../domain/brush_preset.dart';
import 'brush_preview.dart';

/// Opens the full smudge settings panel for the current smudge brush.
Future<void> showSmudgeSettings(BuildContext context, SketchController c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SmudgeSettingsSheet(controller: c),
  );
}

class SmudgeSettingsSheet extends StatelessWidget {
  const SmudgeSettingsSheet({required this.controller, super.key});

  final SketchController controller;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * 0.85),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final c = controller;
          final b = c.brush;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            shrinkWrap: true,
            children: [
              Center(child: BrushPreview(brush: b, width: 260, height: 72)),
              const SizedBox(height: 8),
              _title(context, 'Brush'),
              _row('Size', c.size, 1, 500, c.setSize, '${c.size.round()} px'),
              _row('Strength', b.smudgeStrength, 0.01, 1,
                  (v) => c.tweakBrush({'smudgeStrength': v}), '${(b.smudgeStrength * 100).round()}%'),
              _row('Softness', b.smudgeSoftness < 0 ? 0.5 : b.smudgeSoftness, 0, 1,
                  (v) => c.tweakBrush({'smudgeSoftness': v}),
                  b.smudgeSoftness < 0 ? 'auto' : '${(b.smudgeSoftness * 100).round()}%'),
              _row('Spacing', b.spacing.clamp(0.04, 1.0).toDouble(), 0.04, 1,
                  (v) => c.tweakBrush({'spacing': v}), '${(b.spacing * 100).round()}%'),
              _row('Stabilization', c.stabilization, 0, 1, c.setStabilization,
                  '${(c.stabilization * 100).round()}%'),
              _title(context, 'Pickup'),
              _row('Pickup amount', b.pickup, 0, 1,
                  (v) => c.tweakBrush({'pickup': v}), '${(b.pickup * 100).round()}%'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('Continuous')),
                    ButtonSegment(value: false, label: Text('Initial colour')),
                  ],
                  selected: {b.pickupContinuous},
                  onSelectionChanged: (s) => c.tweakBrush({'pickupContinuous': s.first}),
                ),
              ),
              _row('Wetness (drag length)', b.wetness, 0, 1,
                  (v) => c.tweakBrush({'wetness': v}), '${(b.wetness * 100).round()}%'),
              _row('Colour deposit', b.deposit, 0, 1,
                  (v) => c.tweakBrush({'deposit': v}), '${(b.deposit * 100).round()}%'),
              _title(context, 'Pressure (pen)'),
              _row('Pressure → size', b.pressureSize, 0, 1,
                  (v) => c.tweakBrush({'pressureSize': v}), '${(b.pressureSize * 100).round()}%'),
              _row('Pressure → strength', b.pressureOpacity, 0, 1,
                  (v) => c.tweakBrush({'pressureOpacity': v}), '${(b.pressureOpacity * 100).round()}%'),
              _row('Pressure → pickup', b.pressurePickup, 0, 1,
                  (v) => c.tweakBrush({'pressurePickup': v}), '${(b.pressurePickup * 100).round()}%'),
              _title(context, 'Mode'),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final mode in SmudgeMode.values)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(mode.label, style: const TextStyle(fontSize: 12)),
                    selected: b.smudgeMode == mode,
                    onSelected: (_) => c.tweakBrush({'smudgeMode': mode.name}),
                  ),
              ]),
              _title(context, 'Performance'),
              SegmentedButton<SmudgeQuality>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: SmudgeQuality.low, label: Text('Low')),
                  ButtonSegment(value: SmudgeQuality.balanced, label: Text('Balanced')),
                  ButtonSegment(value: SmudgeQuality.high, label: Text('High')),
                ],
                selected: {b.smudgeQuality},
                onSelectionChanged: (s) => c.tweakBrush({'smudgeQuality': s.first.name}),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Low uses fewer, bigger steps (fast on weak phones). High blends best. '
                  'Export always uses the full resolution.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _title(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 2),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _row(String label, double value, double min, double max,
      ValueChanged<double> onChanged, String text) {
    return Row(children: [
      SizedBox(width: 120, child: Text(label, style: const TextStyle(fontSize: 12))),
      Expanded(
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 52,
        child: Text(text, textAlign: TextAlign.end, style: const TextStyle(fontSize: 11)),
      ),
    ]);
  }
}
