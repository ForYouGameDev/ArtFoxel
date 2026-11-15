import 'package:flutter/material.dart' show Brightness;
import 'package:artfoxel/app/theme_providers.dart';
import 'package:artfoxel/core/theme/theme_catalog.dart';
import 'package:artfoxel/features/studio/application/studio_settings.dart';
import 'package:artfoxel/features/studio/application/workspace_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('theme catalogue', () {
    test('ids are unique and there are free + premium themes in every group', () {
      final ids = AppThemes.all.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final g in ThemeGroup.values) {
        expect(AppThemes.inGroup(g), isNotEmpty, reason: g.label);
      }
      expect(AppThemes.all.where((t) => t.premium).length, greaterThanOrEqualTo(5));
      expect(AppThemes.all.where((t) => !t.premium).length, greaterThanOrEqualTo(10));
      expect(AppThemes.byId('nope').id, AppThemes.classicId);
    });

    test('every theme is readable (text, accents and buttons have enough contrast)', () {
      for (final spec in AppThemes.all) {
        final cs = spec.colorScheme;
        expect(AppThemeSpec.contrast(cs.onSurface, cs.surface), greaterThan(7), reason: spec.name);
        expect(AppThemeSpec.contrast(cs.primary, cs.surface), greaterThan(3), reason: '${spec.name} primary');
        expect(AppThemeSpec.contrast(cs.onPrimary, cs.primary), greaterThan(3.5), reason: '${spec.name} button');
      }
    });

    test('building a theme works for all of them', () {
      for (final spec in AppThemes.all) {
        final data = spec.build();
        expect(data.colorScheme.brightness, spec.dark ? Brightness.dark : Brightness.light);
      }
    });
  });

  group('theme unlock', () {
    test('premium stays locked until unlocked, and the unlock persists', () async {
      final c = AppThemeController(SharedPreferences.getInstance());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await c.select('neon'), isFalse);
      expect(c.state.themeId, AppThemes.classicId);
      expect(await c.select('ocean'), isTrue);
      await c.unlock('neon');
      expect(await c.select('neon'), isTrue);

      final reopened = AppThemeController(SharedPreferences.getInstance());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reopened.state.themeId, 'neon');
      expect(reopened.state.unlocked, {'neon'});
    });

    test('a premium theme saved without an unlock falls back to Classic', () async {
      SharedPreferences.setMockInitialValues({AppThemeController.themeKey: 'galaxy'});
      final c = AppThemeController(SharedPreferences.getInstance());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.themeId, AppThemes.classicId);
    });
  });

  group('layouts', () {
    test('built-in presets are valid and survive JSON', () {
      for (final preset in LayoutPresets.builtIn) {
        final back = WorkspaceLayout.fromJson(preset.layout.toJson());
        expect(back.mode, preset.layout.mode, reason: preset.name);
        expect(back.side, preset.layout.side);
        expect(back.toolOrder.toSet().length, SideTool.values.length);
        expect(back.hiddenTools, preset.layout.hiddenTools);
      }
    });

    test('fill tool is in the toolbar by default', () {
      expect(const WorkspaceLayout().visibleTools, contains(SideTool.fill));
      // An older saved layout without "fill" still gets it appended.
      final old = WorkspaceLayout.fromJson({
        'toolOrder': ['brush', 'eraser'],
      });
      expect(old.toolOrder, contains(SideTool.fill));
    });

    test('saved layouts persist, replace by name and are capped', () async {
      final c = SavedLayoutsController(SharedPreferences.getInstance());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await c.save('  ', const WorkspaceLayout()), isFalse);
      expect(await c.save('Mine', const WorkspaceLayout(side: ToolbarSide.right)), isTrue);
      expect(await c.save('Mine', const WorkspaceLayout()), isTrue);
      expect(c.state.length, 1);
      for (var i = 0; i < 10; i++) {
        await c.save('L$i', const WorkspaceLayout());
      }
      expect(c.state.length, SavedLayoutsController.maxSaved);

      final reopened = SavedLayoutsController(SharedPreferences.getInstance());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reopened.state.first.name, 'Mine');
      await reopened.remove('Mine');
      expect(reopened.state.any((l) => l.name == 'Mine'), isFalse);
    });
  });

  group('auto-save setting', () {
    test('defaults on at 8 s and round trips', () {
      const s = StudioSettings();
      expect(s.autosave, isTrue);
      expect(s.autosaveSeconds, 8);
      final back = StudioSettings.fromJson(
        s.copyWith(autosave: false, autosaveSeconds: 30).toJson().cast<String, dynamic>(),
      );
      expect(back.autosave, isFalse);
      expect(back.autosaveSeconds, 30);
    });

    test('older saved settings without the keys keep the defaults', () {
      final back = StudioSettings.fromJson({'lowLatency': true});
      expect(back.autosave, isTrue);
      expect(back.autosaveSeconds, 8);
    });
  });
}
