import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ads/rewarded_ad_service.dart';
import '../core/diagnostics/app_log.dart';
import '../core/theme/theme_catalog.dart';

/// Which look is active and which premium themes this device has unlocked.
class AppThemeState {
  const AppThemeState({this.themeId = AppThemes.defaultId, this.unlocked = const {}});

  final String themeId;
  final Set<String> unlocked;

  AppThemeSpec get spec => AppThemes.byId(themeId);

  bool isUnlocked(AppThemeSpec spec) => !spec.premium || unlocked.contains(spec.id);

  AppThemeState copyWith({String? themeId, Set<String>? unlocked}) =>
      AppThemeState(themeId: themeId ?? this.themeId, unlocked: unlocked ?? this.unlocked);
}

class AppThemeController extends StateNotifier<AppThemeState> {
  AppThemeController(this._preferences) : super(const AppThemeState()) {
    _load();
  }

  final Future<SharedPreferences> _preferences;
  static const themeKey = 'app_theme_id_v1';
  static const unlockedKey = 'app_theme_unlocked_v1';

  Future<void> _load() async {
    try {
      final prefs = await _preferences;
      final id = prefs.getString(themeKey);
      final raw = prefs.getString(unlockedKey);
      final unlocked = <String>{};
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && AppThemes.all.any((t) => t.id == item)) unlocked.add(item);
          }
        }
      }
      var next = AppThemeState(themeId: AppThemes.byId(id).id, unlocked: unlocked);
      // A premium theme that is somehow not unlocked falls back to Classic.
      if (!next.isUnlocked(next.spec)) next = next.copyWith(themeId: AppThemes.defaultId);
      if (mounted) state = next;
    } catch (error, stack) {
      AppLog.error('Theme load failed', error: error, stackTrace: stack);
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await _preferences;
      await prefs.setString(themeKey, state.themeId);
      await prefs.setString(unlockedKey, jsonEncode(state.unlocked.toList()..sort()));
    } catch (error, stack) {
      AppLog.error('Theme save failed', error: error, stackTrace: stack);
    }
  }

  /// Applies a theme. Returns false for a premium theme that is still locked.
  Future<bool> select(String id) async {
    final spec = AppThemes.byId(id);
    if (!state.isUnlocked(spec)) return false;
    state = state.copyWith(themeId: spec.id);
    await _save();
    return true;
  }

  /// Marks a premium theme as unlocked (after a completed rewarded ad).
  Future<void> unlock(String id) async {
    final spec = AppThemes.byId(id);
    state = state.copyWith(unlocked: {...state.unlocked, spec.id});
    await _save();
  }
}

final appThemeProvider = StateNotifierProvider<AppThemeController, AppThemeState>(
  (ref) => AppThemeController(SharedPreferences.getInstance()),
);

/// Override this with a real ad-network implementation for release builds.
final rewardedAdServiceProvider = Provider<RewardedAdService>(
  (ref) => const SimulatedRewardedAdService(),
);
