import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

/// Shares an in-flight load across panes and lets later tabs open immediately.
class DeferredWorkspaceModule {
  DeferredWorkspaceModule(this._loadLibrary);

  final Future<void> Function() _loadLibrary;
  Future<void>? _load;
  bool _loaded = false;

  Future<void> load() =>
      _load ??= Future<void>.sync(_loadLibrary).then(
        (_) {
          _loaded = true;
        },
        onError: (Object error, StackTrace stackTrace) {
          _load = null;
          Error.throwWithStackTrace(error, stackTrace);
        },
      );
}

class DeferredWorkspacePane extends StatefulWidget {
  const DeferredWorkspacePane({
    super.key,
    required this.label,
    required this.module,
    required this.builder,
  });

  final String label;
  final DeferredWorkspaceModule module;
  final WidgetBuilder builder;

  @override
  State<DeferredWorkspacePane> createState() => _DeferredWorkspacePaneState();
}

class _DeferredWorkspacePaneState extends State<DeferredWorkspacePane> {
  _PaneLoadState _state = _PaneLoadState.idle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Both the workspace tabs and the nested profile sections mute their
    // background panes. Once opened, keep the subtree mounted as before.
    if (_state == _PaneLoadState.idle && TickerMode.valuesOf(context).enabled) {
      _start();
    }
  }

  void _start() {
    if (widget.module._loaded) {
      _state = _PaneLoadState.ready;
      return;
    }
    _state = _PaneLoadState.loading;
    widget.module.load().then(
      (_) {
        if (mounted) setState(() => _state = _PaneLoadState.ready);
      },
      onError: (Object _) {
        if (mounted) setState(() => _state = _PaneLoadState.failed);
      },
    );
  }

  @override
  Widget build(BuildContext context) => switch (_state) {
    _PaneLoadState.idle => const SizedBox.shrink(),
    _PaneLoadState.ready => widget.builder(context),
    _PaneLoadState.loading => Center(
      child: SizedBox.square(
        dimension: 24,
        child: DesktopSpinner(semanticsLabel: 'Loading ${widget.label}'),
      ),
    ),
    _PaneLoadState.failed => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Could not load ${widget.label}.'),
          const SizedBox(height: 12),
          DesktopDialogButton(label: 'Retry', onPress: () => setState(_start)),
        ],
      ),
    ),
  };
}

enum _PaneLoadState { idle, loading, ready, failed }
