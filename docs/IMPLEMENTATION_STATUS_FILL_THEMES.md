# Fill tool, themes, layouts, auto-save (round 3)

Nothing here was compiled, analyzed or run in the authoring sandbox. Run
`flutter analyze --no-pub` and `flutter test --no-pub` first.

## Colour fill (bucket)
- `SketchTool.fill`, side-toolbar button "Colour fill" (tap to arm, tap again for settings).
- Engine: existing `BucketFill` (tolerance, gap closing, contiguous / all matching, soft edge).
- Runs in an isolate (`compute`) at the selection resolution (up to 2048 px), so a large canvas does not freeze the UI.
- Result goes to a "Fill" image layer directly below the active layer; repeated fills under the same layer merge into it. One undo step. Respects the current selection and brush opacity.
- "Grow under lines" (default 1 px) removes the white halo along anti-aliased lines.
- Works in Animation Studio too (per-frame layers).

## Themes
- `core/theme/theme_catalog.dart`: 19 themes (Classic, 4 boys, 4 girls, 4 for everyone, 7 premium). Contrast is unit tested.
- Premium themes unlock once via a rewarded ad (`core/ads/rewarded_ad_service.dart`).
- **The ad is a placeholder (`SimulatedRewardedAdService`, 5 s countdown).** For release, implement `RewardedAdService` with a real SDK (e.g. google_mobile_ads: add the dependency, the AdMob app id in AndroidManifest, a rewarded ad unit) and override `rewardedAdServiceProvider`. Until then premium themes unlock for free.
- Settings > App theme. Classic keeps the System/Light/Dark choice.

## Layouts
- Quick layouts (Pro, Beginner, Left-handed, Focus canvas, Painter, Line art) and up to 8 named custom layouts, in the Layout sheet. Shared by Sketch and Animation.

## Auto-save
- Studio settings sheet: on/off and 3 s / 5 s / 8 s / 15 s / 30 s / 1 min. Applies to Sketch and Animation immediately.

## Known limits
- Fill does not paint into the active layer itself (it is a separate image layer by design, so line art stays editable).
- Fill resolution is capped at 2048 px on the long side, then scaled to the canvas.
- No gradient / pattern fill in the UI yet (the engine supports them).
