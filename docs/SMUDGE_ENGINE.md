# Smudge engine

## How it works
1. `SmudgePlanner` (pure, seeded) turns the stroke into steps placed by distance
   (quality: Low 0.5 / Balanced 0.3 / High 0.2 of the brush radius). The strength of a step is raised to stand in for the brush
   dabs it skips. Modes change geometry (lanes, trailing sources, locked direction, neighbour averaging).
2. `SmudgeEngine.render` crops the stroke's WINDOW out of the layer raster and applies the steps in small BATCHES
   (Low 6, Balanced 3, High 2 steps). Each batch reads the window as left by the previous batch, so paint that was pushed
   along is picked up again and carried further. This is the "carried colour".
3. Each step moves a patch with an image shader, masked by a cached soft sprite (no blur filter) and ADDED with
   `BlendMode.plus` (dst*(1-s)+src*s) so alpha never drops (no whitening / transparent holes).
4. The finished window is composited back into the layer. Nothing outside the window is touched or copied.

## Live preview
`SmudgeLiveSession` bakes finished batches into the window image once; every frame draws only the newest steps.
No GPU readback happens anywhere.

## Undo / redo
Strokes stay vector (points + brush). Undo replays through `SketchRaster` with its checkpoints, so only the stroke is stored,
never full-canvas snapshots, and replays give the same result (seeded, deterministic).

## Settings
Size 1-500, Strength, Softness, Spacing, Stabilization, Pickup amount, Pickup mode (Continuous / Initial colour),
Wetness, Colour deposit, Pressure -> size / strength / pickup, Mode, Performance (Low / Balanced / High).

## Limits (honest)
- GPU image approach, not a CPU pixel buffer or tile engine: a per-pixel carried-colour buffer would need an async
  readback and bitmap history entries.
- Within one batch the steps do not see each other (batch of 2-6 steps).
- Smudge only moves brush-stroke pixels; fill / imported image layers use the simple (non-windowed) path.
- Selection clips smudge to the selection's bounding box, not its exact shape.
- Not compiled or run on a device in the build sandbox; tune Low/Balanced/High on real phones.
