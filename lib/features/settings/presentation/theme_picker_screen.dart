import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme_providers.dart';
import '../../../core/ads/rewarded_ad_service.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/theme/theme_catalog.dart';

/// Pick the look of the whole app. Free themes apply at once; premium ones
/// are unlocked once by watching a rewarded ad.
class ThemePickerScreen extends ConsumerWidget {
  const ThemePickerScreen({super.key});

  Future<void> _choose(BuildContext context, WidgetRef ref, AppThemeSpec spec) async {
    final state = ref.read(appThemeProvider);
    final controller = ref.read(appThemeProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    if (state.isUnlocked(spec)) {
      await controller.select(spec.id);
      return;
    }
    final watch = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unlock ${spec.name}?'),
        content: const Text(
          'Watch one short video to unlock this premium theme. '
          'It stays unlocked on this device.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: const Text('Watch video'),
          ),
        ],
      ),
    );
    if (watch != true || !context.mounted) return;
    final result = await ref
        .read(rewardedAdServiceProvider)
        .show(context, placement: 'theme_${spec.id}');
    switch (result) {
      case RewardedAdResult.rewarded:
        await controller.unlock(spec.id);
        await controller.select(spec.id);
        messenger.showSnackBar(SnackBar(content: Text('${spec.name} unlocked!')));
      case RewardedAdResult.notCompleted:
        messenger.showSnackBar(
          const SnackBar(content: Text('Watch the whole video to unlock the theme.')),
        );
      case RewardedAdResult.unavailable:
        messenger.showSnackBar(
          const SnackBar(content: Text('No video is available right now. Try again later.')),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appThemeProvider);
    final theme = Theme.of(context);
    final slivers = <Widget>[];
    for (final group in ThemeGroup.values) {
      final specs = AppThemes.inGroup(group);
      if (specs.isEmpty) continue;
      slivers.add(SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(ArtFoxelSpacing.lg, ArtFoxelSpacing.lg, ArtFoxelSpacing.lg, ArtFoxelSpacing.xs),
          child: Row(children: [
            Text(group.label, style: theme.textTheme.titleMedium),
            if (group == ThemeGroup.premium) ...[
              const SizedBox(width: 8),
              const Icon(Icons.workspace_premium_rounded, size: 18),
              const SizedBox(width: 4),
              Text('Watch a video to unlock', style: theme.textTheme.bodySmall),
            ],
          ]),
        ),
      ));
      slivers.add(SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: ArtFoxelSpacing.lg),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 190,
            mainAxisSpacing: ArtFoxelSpacing.sm,
            crossAxisSpacing: ArtFoxelSpacing.sm,
            childAspectRatio: .86,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) => _ThemeCard(
              spec: specs[i],
              selected: state.themeId == specs[i].id,
              locked: !state.isUnlocked(specs[i]),
              onTap: () => _choose(context, ref, specs[i]),
            ),
            childCount: specs.length,
          ),
        ),
      ));
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: ArtFoxelSpacing.xxl)));
    return Scaffold(
      appBar: AppBar(title: const Text('Themes')),
      body: CustomScrollView(slivers: slivers),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.spec,
    required this.selected,
    required this.locked,
    required this.onTap,
  });

  final AppThemeSpec spec;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cs = spec.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '${spec.name} theme${locked ? ', locked, watch a video to unlock' : ''}',
      child: InkWell(
        borderRadius: BorderRadius.circular(ArtFoxelRadius.md),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ArtFoxelRadius.md),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 3 : 1,
            ),
            color: scheme.surfaceContainerLow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(children: [
                  Positioned.fill(
                    child: Container(
                      color: spec.background,
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 10,
                            width: 54,
                            decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: .8), borderRadius: BorderRadius.circular(5)),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            height: 7,
                            width: 80,
                            decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: .35), borderRadius: BorderRadius.circular(4)),
                          ),
                          const Spacer(),
                          Row(children: [
                            for (final c in [spec.primary, spec.secondary, spec.tertiary])
                              Container(
                                margin: const EdgeInsets.only(right: 6),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                              ),
                          ]),
                        ],
                      ),
                    ),
                  ),
                  if (locked)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: .45),
                        child: const Center(child: Icon(Icons.lock_rounded, color: Colors.white, size: 30)),
                      ),
                    ),
                  if (selected)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: scheme.primary,
                        child: Icon(Icons.check_rounded, size: 16, color: scheme.onPrimary),
                      ),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(spec.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      locked ? 'Watch video' : spec.tagline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
