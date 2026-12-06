# Drawing baseline (Step A: measurement only)

Nothing here changes how ARTFOXEL draws. Step A adds measurement so Steps B-I
can be judged with numbers instead of guesses.

## What was added
- `DrawingProbe` (`lib/features/studio/diagnostics/drawing_probe.dart`): off by
  default; when off, every hook is a single boolean check. When on it records
  frame build/raster time, jank (frames over budget), stroke commit time, live
  paint and smudge planning time, input-to-paint latency, GPU image
  allocations and process memory (RSS).
- Hooks (read-only) in `SketchController.extendStroke/endStroke`,
  `LayerCompositor.paint` and live smudge, `SketchRaster._compose/commit/rebuild`,
  `SmudgeEngine` image allocations.
- Scripted benchmark (`drawing_benchmark.dart`) with 19 scenarios and a screen at
  Settings -> Diagnostics -> Drawing diagnostics.
- "Real-use recording": start, draw normally in Sketch Studio, stop; the report
  is copied to the clipboard.

## How to get the "before" numbers (on your phone)
1. Build a **release** APK (CI already does). Debug builds are not meaningful.
2. Settings -> Drawing diagnostics. Leave "Quick run" on for the first try.
3. Press **Run all**, wait until it says Done (a few minutes), then
   **Copy summary** and paste it into the chat. **Copy full JSON** gives the
   detailed data.
4. Then **Start recording**, draw for 2-3 minutes in Sketch Studio (long brush
   strokes, long smudge strokes, undo/redo, layer switches), come back, **Stop
   and copy report**, paste it into the chat.

## Reading the numbers
- `frames.jankPercent`: frames slower than 16.67 ms (60 Hz). `severeJank` is
  over 2x.
- `stroke.commit`: time the UI thread is busy when a stroke ends.
- `smudge.planLive` / `smudge.liveGpu`: per-frame planner and GPU cost of the
  live smudge preview.
- `live.brushPointsPainted`: grows with stroke length if the live stroke is
  re-painted from point 0 every frame.
- `input.toPaint`: pointer event to the end of UI-thread paint recording (raster
  thread time is in `frames.rasterMs`).
- `image.allocBytes`: GPU image memory allocated during the scenario.

## Limits (honest)
- The scripted benchmark paints through the real compositor but not through the
  Studio's widget tree or real pointer hardware; use the real-use recording
  for that.
- Pointer-to-document mapping at zoom/rotation is covered by existing unit tests
  (`canvas_viewport_test.dart`), not by the benchmark, which only renders at
  zoom/rotation.
- Numbers in debug builds, emulators and CI machines are not phone numbers.
