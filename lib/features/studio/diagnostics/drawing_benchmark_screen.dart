import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../application/sketch_controller.dart';
import 'drawing_benchmark.dart';
import 'drawing_probe.dart';

/// Diagnostics screen for the Step A baseline. It never opens or changes a
/// saved project: every scenario draws into a throw-away in-memory document.
class DrawingBenchmarkScreen extends StatefulWidget {
  const DrawingBenchmarkScreen({super.key});

  @override
  State<DrawingBenchmarkScreen> createState() => _DrawingBenchmarkScreenState();
}

class _View {
  const _View(this.controller, this.zoom, this.rotation);
  final SketchController? controller;
  final double zoom, rotation;
}

class _DrawingBenchmarkScreenState extends State<DrawingBenchmarkScreen> {
  final ValueNotifier<_View> _view = ValueNotifier(const _View(null, 1, 0));
  final List<ScenarioResult> _results = [];
  bool _running = false;
  bool _quick = true;
  bool _recording = DrawingProbe.instance.enabled;
  String _status = 'Ready';
  String? _realUseReport;

  late final BenchRunner _runner = BenchRunner(
    BenchHost(
      attach: (c) => _view.value = _View(c, _view.value.zoom, _view.value.rotation),
      pump: _pump,
      setView: (zoom, rotation) =>
          _view.value = _View(_view.value.controller, zoom, rotation),
    ),
  );

  Future<void> _pump() async {
    SchedulerBinding.instance.scheduleFrame();
    await SchedulerBinding.instance.endOfFrame;
  }

  Future<void> _run(List<BenchScenario> scenarios) async {
    if (_running) return;
    setState(() {
      _running = true;
      _status = 'Warming up…';
    });
    try {
      await _runner.warmUp();
      for (final scenario in scenarios) {
        if (!mounted) return;
        setState(() => _status = 'Running ${scenario.id}…');
        final result = await _runner.run(scenario, lengthScale: _quick ? 0.25 : 1);
        _results.removeWhere((r) => r.id == result.id);
        _results.add(result);
        if (mounted) setState(() {});
      }
      if (mounted) setState(() => _status = 'Done: ${scenarios.length} scenario(s)');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$what copied')));
  }

  void _toggleRecording() {
    final probe = DrawingProbe.instance;
    if (!_recording) {
      probe.enable();
      setState(() {
        _recording = true;
        _realUseReport = null;
      });
    } else {
      final report = const JsonEncoder.withIndent(' ').convert({
        'schema': 1,
        'step': 'A-real-use',
        'device': BenchReport.device(),
        ...probe.snapshot(),
      });
      probe.disable();
      setState(() {
        _recording = false;
        _realUseReport = report;
      });
      _copy(report, 'Real-use report');
    }
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug');
    return Scaffold(
      appBar: AppBar(title: const Text('Drawing diagnostics')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: mode == 'debug' ? theme.colorScheme.errorContainer : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                mode == 'debug'
                    ? 'Debug build: numbers are NOT representative. Use a release or profile build.'
                    : 'Build mode: $mode. Measurement only; drawing behaviour is unchanged. '
                        'Benchmarks draw into temporary in-memory documents and never touch your projects.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text('Scripted baseline', style: theme.textTheme.titleMedium),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Quick run (about a quarter of the strokes)'),
            value: _quick,
            onChanged: _running ? null : (v) => setState(() => _quick = v),
          ),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _running ? null : () => _run(BenchScenarios.all),
                icon: const Icon(Icons.speed),
                label: const Text('Run all'),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(_status, overflow: TextOverflow.ellipsis)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                color: Colors.white,
              ),
              child: ClipRect(
                child: ValueListenableBuilder<_View>(
                  valueListenable: _view,
                  builder: (context, view, _) => CustomPaint(
                    painter: _BenchPainter(view),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final s in BenchScenarios.all)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(s.title),
              subtitle: Text(_resultLine(s.id)),
              trailing: IconButton(
                icon: const Icon(Icons.play_arrow),
                onPressed: _running ? null : () => _run([s]),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton(
                onPressed: _results.isEmpty
                    ? null
                    : () => _copy(BenchReport.summary(_results, quick: _quick), 'Summary'),
                child: const Text('Copy summary'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _results.isEmpty
                    ? null
                    : () => _copy(BenchReport.pretty(_results, quick: _quick), 'Full JSON'),
                child: const Text('Copy full JSON'),
              ),
            ],
          ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(
              BenchReport.summary(_results, quick: _quick),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ],
          const Divider(height: 32),
          Text('Real-use recording', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Start recording, go to Sketch Studio and draw normally with your finger or '
            'stylus (brush, smudge, undo, layer switches), then come back here and press '
            'Stop. The report is copied to your clipboard.',
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: _running ? null : _toggleRecording,
            icon: Icon(_recording ? Icons.stop : Icons.fiber_manual_record),
            label: Text(_recording ? 'Stop and copy report' : 'Start recording'),
          ),
          if (_realUseReport != null) ...[
            const SizedBox(height: 8),
            SelectableText(
              _realUseReport!,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  String _resultLine(String id) {
    final r = _results.where((r) => r.id == id).firstOrNull;
    if (r == null) return 'not run';
    final jank = (r.snapshot['frames'] as Map?)?['jankPercent'];
    final err = r.errors.isEmpty ? '' : '  errors: ${r.errors.length}';
    return '${r.wallMs} ms, jank $jank %$err';
  }
}

class _BenchPainter extends CustomPainter {
  _BenchPainter(this.view) : super(repaint: view.controller?.repaint);
  final _View view;

  @override
  void paint(Canvas canvas, Size size) {
    final c = view.controller;
    if (c == null) return;
    final w = c.data.width.toDouble();
    final h = c.data.height.toDouble();
    final fit = math.min(size.width / w, size.height / h);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(view.rotation);
    canvas.scale(fit * view.zoom);
    canvas.translate(-w / 2, -h / 2);
    canvas.saveLayer(Rect.fromLTWH(0, 0, w, h), Paint());
    c.paintArtwork(canvas);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BenchPainter old) =>
      old.view.controller != view.controller ||
      old.view.zoom != view.zoom ||
      old.view.rotation != view.rotation;
}
