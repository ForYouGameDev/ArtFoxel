import 'package:flutter/material.dart';

import 'app_theme.dart';

enum ThemeGroup {
  classic('Classic'),
  boys('Boys'),
  girls('Girls'),
  everyone('For everyone'),
  premium('Premium');

  const ThemeGroup(this.label);
  final String label;
}

/// One selectable look for the whole app (home, studio, animation...).
class AppThemeSpec {
  const AppThemeSpec({
    required this.id,
    required this.name,
    required this.group,
    required this.dark,
    required this.background,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    this.tagline = '',
  });

  final String id;
  final String name;
  final ThemeGroup group;
  final bool dark;
  final Color background;
  final Color primary;
  final Color secondary;
  final Color tertiary;
  final String tagline;

  /// Premium themes are unlocked once by watching a rewarded ad.
  bool get premium => group == ThemeGroup.premium;

  /// "Classic" is the original ARTFOXEL look and follows the System / Light /
  /// Dark preference instead of forcing one brightness.
  bool get isClassic => id == AppThemes.classicId;

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

  /// WCAG contrast ratio between two colours (1..21).
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + .05) / (lo + .05);
  }

  /// Text colour (near-black or white) that reads best on [c].
  static Color _on(Color c) {
    const dark = Color(0xFF111111), light = Color(0xFFFFFFFF);
    return contrast(c, dark) >= contrast(c, light) ? dark : light;
  }

  /// Foreground used on top of [c]; exposed for tests.
  static Color onColor(Color c) => _on(c);

  ColorScheme get colorScheme {
    final white = const Color(0xFFFFFFFF);
    final black = const Color(0xFF000000);
    final onSurface = dark ? _mix(background, white, .94) : _mix(background, black, .88);
    final base = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    return base.copyWith(
      primary: primary,
      onPrimary: _on(primary),
      secondary: secondary,
      onSecondary: _on(secondary),
      tertiary: tertiary,
      onTertiary: _on(tertiary),
      surface: background,
      surfaceContainerLow: dark ? _mix(background, white, .04) : white,
      surfaceContainer: dark ? _mix(background, white, .08) : _mix(background, black, .04),
      surfaceContainerHigh: dark ? _mix(background, white, .12) : _mix(background, black, .07),
      onSurface: onSurface,
      onSurfaceVariant: _mix(onSurface, background, .38),
      outline: _mix(onSurface, background, .55),
      outlineVariant: _mix(background, onSurface, .16),
    );
  }

  ThemeData build() => AppTheme.fromScheme(colorScheme);
}

/// All themes. Free ones are always available; premium ones unlock by ad.
abstract final class AppThemes {
  static const String classicId = 'classic';
  static const String defaultId = classicId;

  static const List<AppThemeSpec> all = [
    AppThemeSpec(
      id: classicId,
      name: 'ARTFOXEL',
      group: ThemeGroup.classic,
      dark: true,
      background: Color(0xFF101321),
      primary: Color(0xFFA38CFF),
      secondary: Color(0xFF35D5E8),
      tertiary: Color(0xFFE45AD7),
      tagline: 'The original look. Follows System / Light / Dark.',
    ),
    // ---- Boys ---------------------------------------------------------------
    AppThemeSpec(
      id: 'ocean', name: 'Ocean Blue', group: ThemeGroup.boys, dark: true,
      background: Color(0xFF0B1626), primary: Color(0xFF3DA5FF),
      secondary: Color(0xFF22D3C5), tertiary: Color(0xFFFFB347), tagline: 'Deep sea calm',
    ),
    AppThemeSpec(
      id: 'racer', name: 'Racing Red', group: ThemeGroup.boys, dark: true,
      background: Color(0xFF14090B), primary: Color(0xFFFF4D4D),
      secondary: Color(0xFFFFB020), tertiary: Color(0xFF4DA3FF), tagline: 'Fast and bold',
    ),
    AppThemeSpec(
      id: 'jungle', name: 'Jungle Green', group: ThemeGroup.boys, dark: true,
      background: Color(0xFF0A1710), primary: Color(0xFF3ED598),
      secondary: Color(0xFFC6F135), tertiary: Color(0xFFFF9F43), tagline: 'Wild and fresh',
    ),
    AppThemeSpec(
      id: 'steel', name: 'Steel Gray', group: ThemeGroup.boys, dark: true,
      background: Color(0xFF111418), primary: Color(0xFF8FA3B8),
      secondary: Color(0xFF5EC8E5), tertiary: Color(0xFFF5A623), tagline: 'Cool metal',
    ),
    // ---- Girls --------------------------------------------------------------
    AppThemeSpec(
      id: 'candy', name: 'Cotton Candy', group: ThemeGroup.girls, dark: false,
      background: Color(0xFFFFF3F8), primary: Color(0xFFD63D8E),
      secondary: Color(0xFF6C5CE7), tertiary: Color(0xFFFF7BA5), tagline: 'Sweet and bright',
    ),
    AppThemeSpec(
      id: 'lavender', name: 'Lavender Dream', group: ThemeGroup.girls, dark: false,
      background: Color(0xFFF6F2FF), primary: Color(0xFF7D58E0),
      secondary: Color(0xFFD1469F), tertiary: Color(0xFF2E9BC0), tagline: 'Soft and dreamy',
    ),
    AppThemeSpec(
      id: 'rose', name: 'Rose Gold', group: ThemeGroup.girls, dark: false,
      background: Color(0xFFFFF4F0), primary: Color(0xFFB9575F),
      secondary: Color(0xFFC0814F), tertiary: Color(0xFF8A56A8), tagline: 'Warm and elegant',
    ),
    AppThemeSpec(
      id: 'peach', name: 'Peach Blossom', group: ThemeGroup.girls, dark: false,
      background: Color(0xFFFFF6EF), primary: Color(0xFFE5623F),
      secondary: Color(0xFFE08A2E), tertiary: Color(0xFFD1488F), tagline: 'Sunny and gentle',
    ),
    // ---- For everyone -------------------------------------------------------
    AppThemeSpec(
      id: 'mint', name: 'Mint Fresh', group: ThemeGroup.everyone, dark: false,
      background: Color(0xFFF0FBF7), primary: Color(0xFF14906A),
      secondary: Color(0xFF1F86B5), tertiary: Color(0xFFD9791F), tagline: 'Clean daylight',
    ),
    AppThemeSpec(
      id: 'sunset', name: 'Sunset', group: ThemeGroup.everyone, dark: true,
      background: Color(0xFF1A0F14), primary: Color(0xFFFF7A45),
      secondary: Color(0xFFFFC145), tertiary: Color(0xFFE85D9B), tagline: 'Golden dusk',
    ),
    AppThemeSpec(
      id: 'ink', name: 'Monochrome Ink', group: ThemeGroup.everyone, dark: true,
      background: Color(0xFF0D0D0F), primary: Color(0xFFE6E6EA),
      secondary: Color(0xFF9A9AA6), tertiary: Color(0xFF6AA8FF), tagline: 'Pure focus',
    ),
    AppThemeSpec(
      id: 'paper', name: 'Paper Sketch', group: ThemeGroup.everyone, dark: false,
      background: Color(0xFFFAF7F0), primary: Color(0xFF5B4B3A),
      secondary: Color(0xFF2F7563), tertiary: Color(0xFFA8581B), tagline: 'Like a sketchbook',
    ),
    // ---- Premium (unlocked by watching an ad) -------------------------------
    AppThemeSpec(
      id: 'neon', name: 'Neon Cyber', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF08060F), primary: Color(0xFF00F0FF),
      secondary: Color(0xFFFF2BD6), tertiary: Color(0xFFB6FF00), tagline: 'Electric city night',
    ),
    AppThemeSpec(
      id: 'galaxy', name: 'Galaxy', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF0A0720), primary: Color(0xFF9B7BFF),
      secondary: Color(0xFF4FD1FF), tertiary: Color(0xFFFF6BD6), tagline: 'Stars and nebula',
    ),
    AppThemeSpec(
      id: 'aurora', name: 'Aurora', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF06141A), primary: Color(0xFF4DFFB8),
      secondary: Color(0xFF6B9BFF), tertiary: Color(0xFFC77DFF), tagline: 'Northern lights',
    ),
    AppThemeSpec(
      id: 'sakura', name: 'Sakura Night', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF1A0E18), primary: Color(0xFFFF9CC2),
      secondary: Color(0xFFFFD1E3), tertiary: Color(0xFFA8C7FF), tagline: 'Petals after dark',
    ),
    AppThemeSpec(
      id: 'gold', name: 'Golden Hour', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF15110A), primary: Color(0xFFF5C451),
      secondary: Color(0xFFFF9F5A), tertiary: Color(0xFF7AD1C9), tagline: 'Rich and warm',
    ),
    AppThemeSpec(
      id: 'ember', name: 'Ember', group: ThemeGroup.premium, dark: true,
      background: Color(0xFF140A08), primary: Color(0xFFFF6B3D),
      secondary: Color(0xFFFFB347), tertiary: Color(0xFFFF4D8D), tagline: 'Glowing coals',
    ),
  ];

  static AppThemeSpec byId(String? id) {
    for (final spec in all) {
      if (spec.id == id) return spec;
    }
    return all.first;
  }

  static List<AppThemeSpec> inGroup(ThemeGroup group) =>
      [for (final spec in all) if (spec.group == group) spec];

  static final Map<String, ThemeData> _cache = {};

  /// Built once per theme (building a ThemeData is not free).
  static ThemeData themeData(AppThemeSpec spec) =>
      _cache.putIfAbsent(spec.id, spec.build);
}
