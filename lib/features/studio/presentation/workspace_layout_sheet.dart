import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/workspace_layout.dart';

Future<void> showWorkspaceLayoutSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => _LayoutSheet(scroll: scroll),
    ),
  );
}

/// Layout, mode and toolbar customisation. Every change is saved at once and
/// applies to both Sketch and Animation Studio.
class _LayoutSheet extends ConsumerWidget {
  const _LayoutSheet({required this.scroll});
  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(workspaceLayoutProvider);
    final ctl = ref.read(workspaceLayoutProvider.notifier);
    final theme = Theme.of(context);
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Text('Workspace layout', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('Quick layouts', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in LayoutPresets.builtIn)
              Tooltip(
                message: preset.description,
                child: ActionChip(
                  avatar: Icon(_presetIcon(preset.id), size: 18),
                  label: Text(preset.name),
                  onPressed: () => ctl.update(preset.layout),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('My layouts', style: theme.textTheme.titleSmall)),
          TextButton.icon(
            onPressed: () => _saveCurrent(context, ref, layout),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save current'),
          ),
        ]),
        if (ref.watch(savedLayoutsProvider).isEmpty)
          Text('Arrange the toolbar the way you like, then tap "Save current".',
              style: theme.textTheme.bodySmall)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final saved in ref.watch(savedLayoutsProvider))
                InputChip(
                  avatar: const Icon(Icons.dashboard_customize_outlined, size: 18),
                  label: Text(saved.name),
                  onPressed: () => ctl.update(saved.layout),
                  onDeleted: () => ref.read(savedLayoutsProvider.notifier).remove(saved.name),
                  deleteButtonTooltipMessage: 'Delete layout',
                ),
            ],
          ),
        const Divider(height: 24),
        Text('Mode', style: theme.textTheme.titleSmall),
        SegmentedButton<UiMode>(
          segments: [for (final m in UiMode.values) ButtonSegment(value: m, label: Text(m.label))],
          selected: {layout.mode},
          onSelectionChanged: (s) => ctl.update(layout.copyWith(mode: s.first)),
        ),
        Text(
          layout.mode == UiMode.beginner
              ? 'Beginner shows the essential tools only. The rest stay available in menus.'
              : 'Professional shows every tool and brush control.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text('Toolbar side', style: theme.textTheme.titleSmall),
        SegmentedButton<ToolbarSide>(
          segments: const [
            ButtonSegment(value: ToolbarSide.left, label: Text('Left (right-handed)')),
            ButtonSegment(value: ToolbarSide.right, label: Text('Right (left-handed)')),
          ],
          selected: {layout.side},
          onSelectionChanged: (s) => ctl.update(layout.copyWith(side: s.first)),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Side toolbar'),
          value: layout.showSideBar,
          onChanged: (v) => ctl.update(layout.copyWith(showSideBar: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Bottom panel'),
          value: layout.showBottomPanel && !layout.bottomCollapsed,
          onChanged: (v) => ctl.update(layout.copyWith(showBottomPanel: true, bottomCollapsed: !v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Brush quick strip'),
          value: layout.showQuickStrip,
          onChanged: (v) => ctl.update(layout.copyWith(showQuickStrip: v)),
        ),
        const Divider(height: 24),
        Text('Side toolbar tools', style: theme.textTheme.titleSmall),
        Text('Show, hide and reorder. Hidden tools stay reachable from the menus.', style: theme.textTheme.bodySmall),
        for (var i = 0; i < layout.toolOrder.length; i++)
          _toolRow(context, layout, ctl, i),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: ctl.reset,
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Reset layout'),
        ),
      ],
    );
  }

  static IconData _presetIcon(String id) => switch (id) {
        'beginner' => Icons.school_outlined,
        'lefty' => Icons.swap_horiz_rounded,
        'focus' => Icons.fullscreen_rounded,
        'painter' => Icons.brush_rounded,
        'lineart' => Icons.draw_outlined,
        _ => Icons.dashboard_outlined,
      };

  Future<void> _saveCurrent(BuildContext context, WidgetRef ref, WorkspaceLayout layout) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save this layout'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 24,
          decoration: const InputDecoration(hintText: 'e.g. My painting setup'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    final ok = await ref.read(savedLayoutsProvider.notifier).save(name, layout);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can keep up to 8 layouts. Delete one first.')),
      );
    }
  }

  Widget _toolRow(BuildContext context, WorkspaceLayout layout, WorkspaceLayoutController ctl, int i) {
    final tool = layout.toolOrder[i];
    final hidden = layout.hiddenTools.contains(tool);
    void move(int delta) {
      final order = [...layout.toolOrder];
      final j = i + delta;
      if (j < 0 || j >= order.length) return;
      final t = order.removeAt(i);
      order.insert(j, t);
      ctl.update(layout.copyWith(toolOrder: order));
    }

    return Row(children: [
      Checkbox(
        value: !hidden,
        onChanged: (v) {
          final next = {...layout.hiddenTools};
          if (v == true) {
            next.remove(tool);
          } else {
            next.add(tool);
          }
          ctl.update(layout.copyWith(hiddenTools: next));
        },
      ),
      Expanded(child: Text(tool.label)),
      IconButton(tooltip: 'Move up', onPressed: i == 0 ? null : () => move(-1), icon: const Icon(Icons.arrow_upward_rounded)),
      IconButton(
        tooltip: 'Move down',
        onPressed: i == layout.toolOrder.length - 1 ? null : () => move(1),
        icon: const Icon(Icons.arrow_downward_rounded),
      ),
    ]);
  }
}
