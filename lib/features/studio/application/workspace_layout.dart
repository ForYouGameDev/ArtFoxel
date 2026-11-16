import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/diagnostics/app_log.dart';

/// Beginner keeps only the essentials in reach; Professional shows every tool
/// and every control. Nothing is removed in either mode: hidden tools stay in
/// the menus.
enum UiMode {
  beginner('Beginner'),
  professional('Professional');

  const UiMode(this.label);
  final String label;
}

enum ToolbarSide {
  left('Left'),
  right('Right');

  const ToolbarSide(this.label);
  final String label;
}

/// Tools that can sit in the floating side toolbar.
enum SideTool {
  brush('Brush', beginner: true),
  pencil('Pencil', beginner: true),
  eraser('Eraser', beginner: true),
  smudge('Smudge', beginner: false),
  selection('Selection', beginner: false),
  shapes('Shapes and fills', beginner: false),
  eyedropper('Eyedropper', beginner: true),
  fill('Colour fill', beginner: true),
  move('Move / resize', beginner: true),
  image('Add image', beginner: true),
  rulers('Rulers and symmetry', beginner: false),
  references('References', beginner: false),
  filters('Filters', beginner: false);

  const SideTool(this.label, {required this.beginner});
  final String label;
  final bool beginner;
}

/// Persisted workspace layout, shared by Sketch and Animation Studio.
class WorkspaceLayout {
  const WorkspaceLayout({
    this.mode = UiMode.professional,
    this.side = ToolbarSide.left,
    this.showSideBar = true,
    this.showBottomPanel = true,
    this.showQuickStrip = true,
    this.bottomCollapsed = false,
    this.toolOrder = _defaultOrder,
    this.hiddenTools = const {},
  });

  static const List<SideTool> _defaultOrder = SideTool.values;

  /// The layout used on first launch and by "Reset": big canvas, toolbar
  /// only (same as the "Focus canvas" preset).
  static const WorkspaceLayout focusDefault = WorkspaceLayout(
    mode: UiMode.beginner,
    showBottomPanel: false,
    bottomCollapsed: true,
    showQuickStrip: false,
  );

  final UiMode mode;

  /// Which screen edge the floating toolbar hugs. Right-handed artists
  /// normally keep it on the left.
  final ToolbarSide side;
  final bool showSideBar;
  final bool showBottomPanel;
  final bool showQuickStrip;
  final bool bottomCollapsed;
  final List<SideTool> toolOrder;
  final Set<SideTool> hiddenTools;

  /// Tools shown in the side toolbar for the current mode and settings.
  List<SideTool> get visibleTools => [
        for (final tool in toolOrder)
          if (!hiddenTools.contains(tool) &&
              (mode == UiMode.professional || tool.beginner))
            tool,
      ];

  WorkspaceLayout copyWith({
    UiMode? mode,
    ToolbarSide? side,
    bool? showSideBar,
    bool? showBottomPanel,
    bool? showQuickStrip,
    bool? bottomCollapsed,
    List<SideTool>? toolOrder,
    Set<SideTool>? hiddenTools,
  }) =>
      WorkspaceLayout(
        mode: mode ?? this.mode,
        side: side ?? this.side,
        showSideBar: showSideBar ?? this.showSideBar,
        showBottomPanel: showBottomPanel ?? this.showBottomPanel,
        showQuickStrip: showQuickStrip ?? this.showQuickStrip,
        bottomCollapsed: bottomCollapsed ?? this.bottomCollapsed,
        toolOrder: toolOrder ?? this.toolOrder,
        hiddenTools: hiddenTools ?? this.hiddenTools,
      );

  Map<String, Object> toJson() => {
        'mode': mode.name,
        'side': side.name,
        'showSideBar': showSideBar,
        'showBottomPanel': showBottomPanel,
        'showQuickStrip': showQuickStrip,
        'bottomCollapsed': bottomCollapsed,
        'toolOrder': [for (final t in toolOrder) t.name],
        'hiddenTools': [for (final t in hiddenTools) t.name],
      };

  /// Tolerant: unknown or malformed values fall back to defaults, and tools
  /// added in later versions are appended so they never disappear.
  factory WorkspaceLayout.fromJson(Object? raw) {
    if (raw is! Map) return const WorkspaceLayout();
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    bool flag(String key, bool fallback) {
      final v = raw[key];
      return v is bool ? v : fallback;
    }

    List<SideTool> tools(Object? list) {
      if (list is! List) return const [];
      return [
        for (final name in list)
          for (final t in SideTool.values)
            if (t.name == name) t,
      ];
    }

    final order = <SideTool>[];
    for (final t in tools(raw['toolOrder'])) {
      if (!order.contains(t)) order.add(t);
    }
    for (final t in SideTool.values) {
      if (!order.contains(t)) order.add(t);
    }
    return WorkspaceLayout(
      mode: pick(UiMode.values, raw['mode'], UiMode.professional),
      side: pick(ToolbarSide.values, raw['side'], ToolbarSide.left),
      showSideBar: flag('showSideBar', true),
      showBottomPanel: flag('showBottomPanel', true),
      showQuickStrip: flag('showQuickStrip', true),
      bottomCollapsed: flag('bottomCollapsed', false),
      toolOrder: order,
      hiddenTools: tools(raw['hiddenTools']).toSet(),
    );
  }
}

class WorkspaceLayoutController extends StateNotifier<WorkspaceLayout> {
  WorkspaceLayoutController(this._preferences) : super(WorkspaceLayout.focusDefault) {
    _load();
  }

  final Future<SharedPreferences> _preferences;
  static const storageKey = 'workspace_layout_v1';

  Future<void> _load() async {
    try {
      final raw = (await _preferences).getString(storageKey);
      if (raw == null) return;
      final next = WorkspaceLayout.fromJson(jsonDecode(raw));
      if (mounted) state = next;
    } catch (error, stack) {
      AppLog.error('Workspace layout load failed', error: error, stackTrace: stack);
    }
  }

  Future<void> update(WorkspaceLayout next) async {
    state = next;
    try {
      await (await _preferences).setString(storageKey, jsonEncode(next.toJson()));
    } catch (error, stack) {
      AppLog.error('Workspace layout save failed', error: error, stackTrace: stack);
    }
  }

  Future<void> reset() => update(WorkspaceLayout.focusDefault);
}

final workspaceLayoutProvider =
    StateNotifierProvider<WorkspaceLayoutController, WorkspaceLayout>((ref) {
  return WorkspaceLayoutController(SharedPreferences.getInstance());
});

/// A ready-made arrangement the user can apply with one tap.
class LayoutPreset {
  const LayoutPreset(this.id, this.name, this.description, this.layout);

  final String id;
  final String name;
  final String description;
  final WorkspaceLayout layout;
}

List<SideTool> _firstThenRest(List<SideTool> first) => [
      ...first,
      for (final t in SideTool.values)
        if (!first.contains(t)) t,
    ];

abstract final class LayoutPresets {
  static final List<LayoutPreset> builtIn = [
    const LayoutPreset(
      'pro',
      'Pro full',
      'Every tool and control, toolbar on the left.',
      WorkspaceLayout(),
    ),
    const LayoutPreset(
      'beginner',
      'Beginner simple',
      'Only the essential tools. The rest stay in the menus.',
      WorkspaceLayout(mode: UiMode.beginner),
    ),
    const LayoutPreset(
      'lefty',
      'Left-handed',
      'Toolbar on the right edge so your hand never covers it.',
      WorkspaceLayout(side: ToolbarSide.right),
    ),
    const LayoutPreset(
      'focus',
      'Focus canvas',
      'Big canvas: only the toolbar, no bottom panel or brush strip. (Default)',
      WorkspaceLayout.focusDefault,
    ),
    LayoutPreset(
      'painter',
      'Painter',
      'Brushes, smudge, colour and fill first.',
      WorkspaceLayout(
        toolOrder: _firstThenRest(const [
          SideTool.brush,
          SideTool.smudge,
          SideTool.eraser,
          SideTool.fill,
          SideTool.eyedropper,
          SideTool.move,
          SideTool.selection,
          SideTool.image,
        ]),
        hiddenTools: const {SideTool.pencil, SideTool.shapes, SideTool.rulers},
      ),
    ),
    LayoutPreset(
      'lineart',
      'Line art / comic',
      'Pencil, rulers, shapes and fill; smudge tucked away.',
      WorkspaceLayout(
        toolOrder: _firstThenRest(const [
          SideTool.pencil,
          SideTool.brush,
          SideTool.eraser,
          SideTool.rulers,
          SideTool.shapes,
          SideTool.fill,
          SideTool.selection,
          SideTool.move,
        ]),
        hiddenTools: const {SideTool.smudge},
      ),
    ),
  ];
}

/// A layout the user saved under their own name.
class SavedLayout {
  const SavedLayout(this.name, this.layout);

  final String name;
  final WorkspaceLayout layout;

  Map<String, Object> toJson() => {'name': name, 'layout': layout.toJson()};

  static SavedLayout? fromJson(Object? raw) {
    if (raw is! Map || raw['name'] is! String) return null;
    final name = (raw['name'] as String).trim();
    if (name.isEmpty) return null;
    return SavedLayout(name.length > 24 ? name.substring(0, 24) : name, WorkspaceLayout.fromJson(raw['layout']));
  }
}

class SavedLayoutsController extends StateNotifier<List<SavedLayout>> {
  SavedLayoutsController(this._preferences) : super(const []) {
    _load();
  }

  final Future<SharedPreferences> _preferences;
  static const storageKey = 'workspace_layouts_saved_v1';
  static const maxSaved = 8;

  Future<void> _load() async {
    try {
      final raw = (await _preferences).getString(storageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final items = [
        for (final item in decoded)
          if (SavedLayout.fromJson(item) case final layout?) layout,
      ];
      if (mounted) state = items.take(maxSaved).toList();
    } catch (error, stack) {
      AppLog.error('Saved layouts load failed', error: error, stackTrace: stack);
    }
  }

  Future<void> _persist() async {
    try {
      await (await _preferences)
          .setString(storageKey, jsonEncode([for (final l in state) l.toJson()]));
    } catch (error, stack) {
      AppLog.error('Saved layouts save failed', error: error, stackTrace: stack);
    }
  }

  /// Saves (or replaces, by name) a layout. Returns false when the list is full.
  Future<bool> save(String name, WorkspaceLayout layout) async {
    final clean = name.trim();
    if (clean.isEmpty) return false;
    final short = clean.length > 24 ? clean.substring(0, 24) : clean;
    final next = [for (final l in state) if (l.name != short) l];
    if (next.length >= maxSaved) return false;
    state = [...next, SavedLayout(short, layout)];
    await _persist();
    return true;
  }

  Future<void> remove(String name) async {
    state = [for (final l in state) if (l.name != name) l];
    await _persist();
  }
}

final savedLayoutsProvider =
    StateNotifierProvider<SavedLayoutsController, List<SavedLayout>>((ref) {
  return SavedLayoutsController(SharedPreferences.getInstance());
});
