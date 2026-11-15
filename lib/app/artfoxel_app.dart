import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/theme_catalog.dart';
import 'providers.dart';
import 'theme_providers.dart';
import 'router.dart';

class ArtFoxelApp extends ConsumerWidget {
  const ArtFoxelApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePreference = ref.watch(themePreferenceProvider);
    final preference = themePreference.valueOrNull ?? ThemePreference.system;
    final spec = ref.watch(appThemeProvider).spec;
    return MaterialApp.router(
      title: 'ARTFOXEL',
      debugShowCheckedModeBanner: false,
      theme: spec.isClassic ? AppTheme.light() : AppThemes.themeData(spec),
      darkTheme: spec.isClassic ? AppTheme.dark() : AppThemes.themeData(spec),
      themeMode: !spec.isClassic
          ? (spec.dark ? ThemeMode.dark : ThemeMode.light)
          : switch (preference) {
              ThemePreference.system => ThemeMode.system,
              ThemePreference.light => ThemeMode.light,
              ThemePreference.dark => ThemeMode.dark,
            },
      routerConfig: ref.watch(routerProvider),
    );
  }
}
