import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/diagnostics/app_log.dart';
import '../../../core/widgets/artfoxel_components.dart';
import '../../../core/widgets/unsaved_work_guard.dart';
import '../../imaging/data/timelapse_store.dart';
import '../../project/application/project_providers.dart';
import '../../project/data/project_files.dart';
import '../../project/domain/artfoxel_package.dart';
import '../../projects/data/project_repository.dart';
import '../../projects/domain/art_project.dart';
import '../application/new_sketch.dart';
import '../application/sketch_controller.dart';
import '../application/sketch_providers.dart';
import '../application/studio_settings.dart';
import '../data/sketch_storage.dart';
import '../domain/canvas_document.dart';
import '../domain/sketch_document_data.dart';
import 'canvas_size_dialog.dart';
import 'layer_panel.dart';
import 'selection_sheet.dart';
import 'sketch_canvas_stage.dart';
import 'sketch_io_sheets.dart';
import 'workspace_shell.dart';
import 'studio_settings_sheet.dart';

/// The Sketch Studio screen: canvas, tools, undo/redo and save state.
///
/// With a [projectId] the drawing is loaded from and autosaved to local
/// storage (with crash recovery). Without one it is an unsaved scratch canvas.
class SketchWorkspace extends ConsumerStatefulWidget {
  const SketchWorkspace({this.projectId, this.canvasDocument, super.key});

  final String? projectId;
  final CanvasDocument? canvasDocument;

  @override
  ConsumerState<SketchWorkspace> createState() => _SketchWorkspaceState();
}

class _SketchWorkspaceState extends ConsumerState<SketchWorkspace>
    with WidgetsBindingObserver {
  SketchController? _controller;
  Object? _loadError;
  bool _loading = false;
  ProjectRepository? _projects;
  ProjectFiles? _files;
  String _projectName = 'Sketch';
  DateTime _lastThumb = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _projects = ref.read(projectRepositoryProvider);
    if (widget.projectId == null) {
      final pending = ref.read(pendingImageImportProvider);
      if (pending != null) {
        Future.microtask(() => ref.read(pendingImageImportProvider.notifier).state = null);
      }
      _controller = _buildController(
        SketchDocumentData.blank(
          pending != null
              ? CanvasDocument(width: pending.canvasWidth, height: pending.canvasHeight)
              : (widget.canvasDocument ?? CanvasDocument.defaultPortrait),
        ),
      );
      if (pending != null) {
        final c = _controller!;
        Future.microtask(() => c.importImageAsLayer(pending.bytes, pending.name));
      }
    } else {
      unawaited(_load());
    }
  }

  SketchController _buildController(
    SketchDocumentData document, {
    SketchStorage? storage,
    bool startDirty = false,
  }) {
    final projectId = widget.projectId;
    final controller = SketchController(
      data: document,
      startDirty: startDirty,
      onSave: storage == null || projectId == null
          ? null
          : (doc) async {
              await storage.save(projectId, doc);
              await _touchProject(projectId, doc.updatedAt);
              await _afterSave(projectId);
            },
      onCheckpoint: storage == null || projectId == null
          ? null
          : (doc) => storage.writeCheckpoint(projectId, doc),
    );
    final settings = ref.read(studioSettingsProvider);
    controller.lowLatency = settings.lowLatency;
    controller.applyAutosave(enabled: settings.autosave, seconds: settings.autosaveSeconds);
    controller.notices.addListener(() {
      final message = controller.notices.value;
      if (message != null) _snack(message);
    });
    return controller;
  }

  Future<void> _touchProject(String projectId, DateTime time) async {
    try {
      final repository = _projects;
      if (repository == null) return;
      final projects = await repository.loadProjects();
      final c = _controller;
      await repository.saveProjects([
        for (final project in projects)
          project.id == projectId
              ? project.copyWith(
                  updatedAt: time,
                  width: c?.data.width,
                  height: c?.data.height,
                )
              : project,
      ]);
      if (mounted) ref.invalidate(projectsProvider);
    } catch (error, stack) {
      // The drawing itself was saved; only the gallery timestamp failed.
      AppLog.error('Project timestamp update failed',
          error: error, stackTrace: stack);
    }
  }

  /// Thumbnail refresh and an automatic restore point, at most every 30 s /
  /// 30 min. Failures never affect the save itself.
  Future<void> _afterSave(String projectId) async {
    final files = _files, c = _controller;
    if (files == null || c == null) return;
    try {
      if (DateTime.now().difference(_lastThumb) > const Duration(seconds: 30)) {
        _lastThumb = DateTime.now();
        final png = await c.renderThumbnailPng();
        if (png != null) {
          await files.writeThumbnail(ProjectKind.sketch, projectId, png);
          final repo = _projects;
          if (repo != null) {
            final all = await repo.loadProjects();
            await repo.saveProjects([
              for (final p in all) p.id == projectId ? p.copyWith(thumbnailRevision: p.thumbnailRevision + 1) : p,
            ]);
            if (mounted) ref.invalidate(projectsProvider);
          }
        }
      }
      await files.maybeAutoVersion(ProjectKind.sketch, projectId);
    } catch (error, stack) {
      AppLog.error('Post-save thumbnail/restore point failed', error: error, stackTrace: stack);
    }
  }

  Future<void> _load() async {
    final projectId = widget.projectId!;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final storage = await ref.read(sketchStorageProvider.future);
      _files = await ref.read(projectFilesProvider.future);
      try {
        final all = await _projects?.loadProjects() ?? const <ArtProject>[];
        _projectName = all.firstWhere((p) => p.id == projectId).name;
      } catch (_) {}
      final result = await storage.load(projectId);
      if (!mounted) return;
      final pending = result.document == null ? ref.read(pendingImageImportProvider) : null;
      if (pending != null) ref.read(pendingImageImportProvider.notifier).state = null;
      final document = result.document ??
          SketchDocumentData.blank(
            pending != null
                ? CanvasDocument(width: pending.canvasWidth, height: pending.canvasHeight)
                : (widget.canvasDocument ?? CanvasDocument.defaultPortrait),
          );
      final controller = _buildController(
        document,
        storage: storage,
        // New projects are written immediately; recovered ones must be
        // saved again to become the clean copy.
        startDirty: result.document == null || result.recoveredFromCheckpoint,
      );
      // Create GPU images for masks and image layers before first paint.
      await controller.compositor.prepareAll();
      // Rebuild cached filter results and load the reference board.
      // ignore: unawaited_futures
      controller.rebuildFilterCaches();
      final board = await storage.loadReferences(projectId);
      await controller.setReferences(board, persist: false);
      controller.onReferencesChanged =
          (b) => storage.saveReferences(projectId, b);
      final files = _files;
      if (files != null) {
        // Timelapse frames come from meaningful drawing events only.
        final recorder = TimelapseRecorder(
          TimelapseStore(Directory('${files.dir(ProjectKind.sketch, projectId).path}/timelapse')),
          (side) => controller.renderThumbnailPng(maxSide: side),
        );
        controller.onHistoryEvent = recorder.onHistoryLabel;
      }
      if (!mounted) {
        controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
      if (pending != null) {
        // Open-as-new-canvas: the picture becomes the first image layer.
        await controller.importImageAsLayer(pending.bytes, pending.name);
      }
      if (result.recoveredFromCheckpoint) {
        _snack('Recovered your unsaved work from the last session.');
      } else if (result.usedBackup) {
        _snack('The latest save was damaged, so the previous save was opened.');
      }
    } catch (error, stack) {
      AppLog.error('Sketch load failed', error: error, stackTrace: stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_controller?.saveNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    if (controller != null) {
      // Flush the last edits before the controller goes away.
      unawaited(controller.saveNow().whenComplete(controller.dispose));
    }
    super.dispose();
  }

  Future<void> _leave() async {
    await _controller?.saveNow();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<StudioSettings>(studioSettingsProvider, (previous, next) {
      _controller?.setLowLatency(next.lowLatency);
      _controller?.applyAutosave(enabled: next.autosave, seconds: next.autosaveSeconds);
    });
    final controller = _controller;

    if (controller == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sketch Studio')),
        body: _loadError != null
            ? EmptyState(
                icon: Icons.error_outline_rounded,
                title: 'This project could not be opened',
                message: '$_loadError',
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('Try again'),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final persisted = widget.projectId != null;
    final settings = ref.watch(studioSettingsProvider);

    final scaffold = WorkspaceShell(
      controller: controller,
      title: 'Sketch Studio',
      onBack: () {
        if (persisted) {
          unawaited(_leave());
        } else {
          Navigator.of(context).maybePop();
        }
      },
      saveIndicator: persisted ? _SaveIndicator(controller: controller) : null,
      menuItems: [
        const ShellMenuItem('layers', 'Layers'),
        const ShellMenuItem('selection', 'Selection'),
        const ShellMenuItem('transform', 'Transform layer'),
        const ShellMenuItem('canvas', 'Canvas size'),
        const ShellMenuItem('import', 'Import image…'),
        const ShellMenuItem('export', 'Export…'),
        if (persisted) const ShellMenuItem('versions', 'Restore points'),
        const ShellMenuItem('lab', 'Brush Lab'),
        const ShellMenuItem('settings', 'Brush & gesture settings'),
        if (persisted) const ShellMenuItem('save', 'Save now'),
      ],
      onMenu: (value) {
        switch (value) {
          case 'layers':
            showLayerPanel(context, controller);
          case 'selection':
            showSelectionSheet(context, controller);
          case 'transform':
            controller.setTool(SketchTool.move);
          case 'canvas':
            showCanvasSizeDialog(context, controller);
          case 'lab':
            context.push('/brush-lab');
          case 'settings':
            showStudioSettingsSheet(context, controller);
          case 'import':
            showSketchImportSheet(context, controller);
          case 'export':
            showSketchExportSheet(context, controller,
                projectName: _projectName, projectId: widget.projectId, files: _files);
          case 'versions':
            final f = _files, id = widget.projectId;
            if (f != null && id != null) showVersionsDialog(context, f, id, controller);
          case 'save':
            unawaited(controller.saveNow());
        }
      },
      // The canvas takes every free pixel: no frame, no padding.
      canvas: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => SketchCanvasStage(
          document: controller.data.toCanvasDocument(),
          inputSettings: settings.input,
          controller: controller,
          onColorSampled: (color) {
            if (color == null) {
              _snack('Nothing to pick there (transparent or outside).');
            }
          },
        ),
      ),
    );

    if (persisted) {
      // Saves before leaving instead of asking to discard.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_leave());
        },
        child: scaffold,
      );
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => UnsavedWorkGuard(
        hasUnsavedChanges: controller.canUndo,
        child: scaffold,
      ),
    );
  }
}

class _SaveIndicator extends StatelessWidget {
  const _SaveIndicator({required this.controller});

  final SketchController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final (icon, label, color) = switch (controller.saveState) {
          SaveState.saved => (
              Icons.cloud_done_outlined,
              'Saved',
              scheme.onSurfaceVariant
            ),
          SaveState.dirty => (
              Icons.edit_outlined,
              'Unsaved',
              scheme.onSurfaceVariant
            ),
          SaveState.saving => (
              Icons.sync_rounded,
              'Saving…',
              scheme.onSurfaceVariant
            ),
          SaveState.error => (
              Icons.error_outline_rounded,
              'Save failed · retrying',
              scheme.error
            ),
        };
        return Tooltip(
          message: label,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  key: const ValueKey('save-state'),
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
