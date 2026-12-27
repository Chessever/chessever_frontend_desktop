import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart' show PieceShiftMethod;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_notation.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/editable_aware_shortcut_activator.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_add_dialogs.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/variation_fork_chooser.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/theme/app_theme.dart';

/// Add Position in Repertoire: a board with its whole notation, from which
/// the reader saves as many positions as they want. It stays open, and as it
/// was, after every save, and opens again with the [notation] it was left
/// with.
Future<void> showRepertoireNotationDialog(
  BuildContext context, {
  required String? scope,
  required RepertoireNotation notation,
  required Future<bool> Function(RepertoirePosition) onSave,
  required Future<bool> Function(String id) onUndo,
}) {
  final compact = isCompactWebLayout(context);
  return showDesktopDialog<void>(
    context,
    builder:
        (_) => _NotationDialog(
          compact: compact,
          scope: scope,
          notation: notation,
          onSave: onSave,
          onUndo: onUndo,
        ),
  );
}

class _NotationDialog extends HookConsumerWidget {
  const _NotationDialog({
    required this.compact,
    required this.scope,
    required this.notation,
    required this.onSave,
    required this.onUndo,
  });

  final bool compact;
  final String? scope;
  final RepertoireNotation notation;
  final Future<bool> Function(RepertoirePosition) onSave;
  final Future<bool> Function(String id) onUndo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revision = useState(0);
    final title = useTextEditingController();
    final input = useTextEditingController();
    final entering = useState(false);
    final error = useState<String?>(null);
    final saving = useState(false);
    final added = useState(false);
    final focus = useFocusNode(debugLabel: 'Repertoire notation');
    final inputFocus = useFocusNode();

    // Read live, so an Undo or a removal on another device takes the mark
    // away and offers the position again.
    final positions = ref.watch(repertoirePositionsProvider(scope));
    final savedKeys = useMemoized(
      () => {for (final position in positions) position.id},
      [positions],
    );
    final id = repertoirePositionKey(notation.position.fen);
    final saved = savedKeys.contains(id);
    final ready =
        !saving.value && !saved && error.value == null && !notation.atStart;

    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final inline = settings.notationInline || compact;
    final layout = useValueNotifier(NotationLayoutMode.ladder);
    useEffect(() {
      layout.value =
          inline ? NotationLayoutMode.inline : NotationLayoutMode.ladder;
      return null;
    }, [inline]);
    final moveOrder = useValueNotifier(const <ChessMovePointer>[]);
    final notationKey = useMemoized(GlobalKey.new);

    // The regular board's question at a fork, over the notation.
    final forkOpen = useRef(false);
    final dismissFork = useValueNotifier(0);
    final acceptFork = useValueNotifier(0);
    useEffect(
      () => () {
        if (forkOpen.value) dismissFork.value++;
      },
      const [],
    );

    void change(VoidCallback update) {
      if (forkOpen.value) dismissFork.value++;
      focus.requestFocus();
      update();
      added.value = false;
      error.value = null;
      input.clear();
      entering.value = false;
      revision.value++;
    }

    void jump(ChessMovePointer target) => change(() => notation.jump(target));

    Future<void> next() async {
      if (forkOpen.value) {
        acceptFork.value++;
        return;
      }
      if (!notation.canGoForward) return;
      final from = notation.pointer;
      final game = notation.game;
      final options = resolveVariationForkOptions(
        game: game,
        current: from,
        next: notation.nextPointer!,
      );
      if (options == null) return change(notation.forward);
      forkOpen.value = true;
      final picked = await showVariationForkChooser(
        context: context,
        options: options,
        targetContext: notationKey.currentContext,
        dismissSignal: dismissFork,
        acceptSignal: acceptFork,
      ).whenComplete(() => forkOpen.value = false);
      if (!context.mounted) return;
      focus.requestFocus();
      if (picked == null ||
          !identical(game, notation.game) ||
          !identical(from, notation.pointer)) {
        return;
      }
      jump(picked);
    }

    void row(NotationVerticalDirection direction) {
      final target =
          inline
              ? notationVerticalPointer(
                game: notation.game,
                activePointer: notation.pointer,
                direction: direction,
                visibleMoveOrder: moveOrder.value,
              )
              : notationLadderVerticalPointer(
                game: notation.game,
                activePointer: notation.pointer,
                direction: direction,
              );
      if (target != null) jump(target);
    }

    void typed(String value) {
      final read = readRepertoirePositionInput(value);
      error.value = read.error;
      // An emptied field or a half-typed move leaves the notation alone.
      if (read.error == null && value.trim().isNotEmpty) {
        added.value = false;
        notation.load(read.moves, fen: read.fen);
      }
      revision.value++;
    }

    Future<void> save() async {
      if (!ready || ModalRoute.of(context)?.isCurrent == false) return;
      final name = title.text.trim();
      final position = RepertoirePosition.fromJson({
        'fen': notation.position.fen,
        'moves': notation.moves,
        'title':
            name.isEmpty
                ? notation.opening?.hierarchyLabel ?? 'Saved position'
                : name,
      });
      if (position == null) return;
      final at = revision.value;
      saving.value = true;
      try {
        final done = await onSave(position);
        if (!context.mounted || !done) return;
        title.clear();
        if (at == revision.value) added.value = true;
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    Future<void> undo() async {
      if (saving.value) return;
      saving.value = true;
      try {
        if (await onUndo(id) && context.mounted) added.value = false;
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    void flip() {
      focus.requestFocus();
      PhoneRepertoireLine.orientation =
          PhoneRepertoireLine.orientation.opposite;
      revision.value++;
    }

    final opening = notation.opening;
    final label = opening?.hierarchyLabel;

    Widget board(double size) => Listener(
      onPointerDown: (_) => focus.requestFocus(),
      child: RepertoireLineBoard(
        position: notation.position,
        lastMove: notation.lastMove,
        size: size,
        fixed: false,
        pieceShiftMethod:
            compact ? PieceShiftMethod.tapTwoSquares : PieceShiftMethod.either,
        onMove: (move) => change(() => notation.play(move)),
      ),
    );

    final moves = NotationLadderView(
      key: notationKey,
      game: notation.game,
      activePointer: notation.pointer,
      onJump: jump,
      onPromoteVariation: (head) => change(() => notation.promote(head)),
      onDeleteVariation: (head) => change(() => notation.deleteLine(head)),
      onTrimContinuation: (move) => change(() => notation.deleteAfter(move)),
      movesOnly: true,
      repertoireKeys: savedKeys,
      showHeader: false,
      phoneLayout: compact,
      layoutModeController: layout,
      visibleMoveOrderController: moveOrder,
      useFigurine: settings.useFigurine,
      pieceAssets: settings.pieceAssets,
    );

    Widget note(String message, VoidCallback onUndo) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: RepertoireAddedNote(message)),
        const SizedBox(width: 8),
        DesktopDialogButton(
          key: const ValueKey('repertoire-position-undo'),
          label: 'Undo',
          tone: DesktopDialogButtonTone.ghost,
          onPress: saving.value ? null : onUndo,
        ),
      ],
    );
    final confirmation =
        notation.canUndoReset
            ? note('Board cleared', () => change(notation.undoReset))
            : added.value && saved
            ? note('Position added', undo)
            : null;

    final problem =
        error.value == null
            ? null
            : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error.value!,
                style: RepertoireType.meta(
                  context,
                ).copyWith(color: context.chessColors.error),
              ),
            );

    Widget keys(Widget child) => CallbackShortcuts(
      bindings: {
        for (final MapEntry(:key, :value)
            in <LogicalKeyboardKey, VoidCallback>{
              LogicalKeyboardKey.arrowLeft: () => change(notation.back),
              LogicalKeyboardKey.arrowRight: () => unawaited(next()),
              LogicalKeyboardKey.arrowUp:
                  () => row(NotationVerticalDirection.up),
              LogicalKeyboardKey.arrowDown:
                  () => row(NotationVerticalDirection.down),
              LogicalKeyboardKey.home: () => change(notation.toStart),
              LogicalKeyboardKey.end: () => change(notation.toEnd),
              LogicalKeyboardKey.keyF: flip,
            }.entries)
          EditableAwareShortcutActivator(
                SingleActivator(
                  key,
                  includeRepeats: key != LogicalKeyboardKey.keyF,
                ),
              ):
              value,
      },
      child: Focus(focusNode: focus, autofocus: true, child: child),
    );

    if (compact) {
      return keys(
        _PhoneLayout(
          board: board,
          moves: moves,
          label: label,
          onFlip: flip,
          onReset: notation.canReset ? () => change(notation.reset) : null,
          onBack: notation.canGoBack ? () => change(notation.back) : null,
          onNext: notation.canGoForward ? next : null,
          saveLabel: saved ? 'In Repertoire' : 'Add Position',
          onSave: ready ? save : null,
          problem: problem,
          entry:
              entering.value
                  ? RepertoireField(
                    key: const ValueKey('repertoire-position-fen'),
                    focusNode: inputFocus,
                    controller: input,
                    maxLines: 3,
                    hint: 'FEN, or moves: 1.e4 c5 2.Nf3 d6',
                    onChanged: typed,
                  )
                  : confirmation ??
                      (saved || notation.atStart
                          ? null
                          : RepertoireField(
                            key: const ValueKey('repertoire-position-title'),
                            controller: title,
                            hint: 'Position name (optional)',
                            onSubmitted: (_) => save(),
                          )),
          entering: entering.value,
          onEnter: () {
            input.clear();
            error.value = null;
            entering.value = !entering.value;
            // The board holds the focus, so autofocus would not take it.
            if (entering.value) inputFocus.requestFocus();
          },
        ),
      );
    }

    final after = repertoireAfterLine(notation.moves);
    final details = [
      if (opening != null) opening.codeLabel,
      if (after != null) after,
    ].join(' · ');
    return RepertoireDialogFrame(
      width: 1120,
      child: keys(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add a position', style: RepertoireType.title(context)),
            const SizedBox(height: 18),
            Flexible(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final stacked = bounds.maxWidth < 560;
                  final size =
                      stacked
                          ? math.min(
                            bounds.maxWidth,
                            math.max(160.0, bounds.maxHeight - 360),
                          )
                          : math.min(
                            (bounds.maxWidth - 24) * .54,
                            math.min(
                              580.0,
                              math.max(160.0, bounds.maxHeight - 44),
                            ),
                          );
                  final boardColumn = SizedBox(
                    width: size,
                    child: Column(
                      children: [
                        board(size),
                        SizedBox(
                          height: 44,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  notation.position.isGameOver
                                      ? 'Game over'
                                      : notation.position.turn == Side.white
                                      ? 'White to move'
                                      : 'Black to move',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: RepertoireType.meta(context),
                                ),
                              ),
                              DesktopDialogIconButton(
                                tooltip: 'Previous move',
                                icon: Icons.chevron_left_rounded,
                                onPress:
                                    notation.canGoBack
                                        ? () => change(notation.back)
                                        : null,
                              ),
                              DesktopDialogIconButton(
                                tooltip: 'Next move',
                                icon: Icons.chevron_right_rounded,
                                onPress: notation.canGoForward ? next : null,
                              ),
                              DesktopDialogIconButton(
                                tooltip: 'Reset board',
                                icon: Icons.restart_alt_rounded,
                                onPress:
                                    notation.canReset
                                        ? () => change(notation.reset)
                                        : null,
                              ),
                              DesktopDialogIconButton(
                                tooltip: 'Flip board',
                                icon: Icons.swap_vert_rounded,
                                onPress: flip,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                  final notationColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        label ??
                            (notation.atStart
                                ? 'Play a line'
                                : 'Custom position'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RepertoireType.heading(context),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        details.isNotEmpty
                            ? details
                            : notation.atStart
                            ? 'Drag a piece or click two squares to make a move.'
                            : 'Games that reach this position will appear in your repertoire.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RepertoireType.note(context),
                      ),
                      const SizedBox(height: 10),
                      Expanded(child: moves),
                      const SizedBox(height: 10),
                      RepertoireField(
                        key: const ValueKey('repertoire-position-title'),
                        controller: title,
                        hint: 'Position name (optional)',
                        onSubmitted: (_) => save(),
                      ),
                      const SizedBox(height: 8),
                      RepertoireField(
                        key: const ValueKey('repertoire-position-fen'),
                        controller: input,
                        monospace: true,
                        maxLines: 3,
                        hint: 'Paste FEN or moves: 1.e4 c5 2.Nf3 d6',
                        onChanged: typed,
                      ),
                      if (problem != null) problem,
                    ],
                  );
                  if (stacked) {
                    return Column(
                      children: [
                        boardColumn,
                        const SizedBox(height: 8),
                        Expanded(child: notationColumn),
                      ],
                    );
                  }
                  return SizedBox(
                    height: size + 44,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        boardColumn,
                        const SizedBox(width: 24),
                        Expanded(child: notationColumn),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: confirmation,
                  ),
                ),
                DesktopDialogButton(
                  label: 'Done',
                  onPress:
                      saving.value ? null : () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  key: const ValueKey('repertoire-save-position'),
                  label: saved ? 'In Repertoire' : 'Save position',
                  tone: DesktopDialogButtonTone.primary,
                  onPress: ready ? save : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The board stays put, the notation scrolls under it (beside it when the
/// phone lies on its side), and saving is pinned at the bottom.
class _PhoneLayout extends StatelessWidget {
  const _PhoneLayout({
    required this.board,
    required this.moves,
    required this.label,
    required this.onFlip,
    required this.onReset,
    required this.onBack,
    required this.onNext,
    required this.saveLabel,
    required this.onSave,
    required this.problem,
    required this.entry,
    required this.entering,
    required this.onEnter,
  });

  final Widget Function(double size) board;
  final Widget moves;
  final String? label;
  final VoidCallback onFlip;
  final VoidCallback? onReset;
  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final String saveLabel;
  final VoidCallback? onSave;
  final Widget? problem;

  /// What the row over the button holds; the paste row when null.
  final Widget? entry;
  final bool entering;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    Widget action(String label, IconData icon, VoidCallback? onPress) =>
        onPress == null
            ? SizedBox.square(
              dimension: 44,
              child: Icon(
                icon,
                size: 22,
                color: context.chessColors.foreground.withValues(alpha: .28),
              ),
            )
            : PhoneEventButton(
              label: label,
              icon: Icon(icon),
              onPress: onPress,
            );

    final controls = SizedBox(
      height: 44,
      child: Row(
        children: [
          action('Reset board', Icons.restart_alt_rounded, onReset),
          Expanded(
            child: Text(
              label ?? '',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RepertoireType.note(context),
            ),
          ),
          action('Previous move', Icons.chevron_left_rounded, onBack),
          action('Next move', Icons.chevron_right_rounded, onNext),
        ],
      ),
    );

    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child:
                entry == null
                    ? DesktopTappable(
                      key: const ValueKey('repertoire-position-input'),
                      onPress: onEnter,
                      child: Row(
                        children: [
                          Icon(
                            Icons.content_paste_rounded,
                            color: context.chessColors.secondary,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Paste FEN or moves',
                              style: RepertoireType.body(context),
                            ),
                          ),
                        ],
                      ),
                    )
                    : Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: entry,
                          ),
                        ),
                        PhoneEventButton(
                          key: const ValueKey('repertoire-position-input'),
                          label: entering ? 'Close' : 'Paste FEN or moves',
                          icon: Icon(
                            entering
                                ? Icons.close_rounded
                                : Icons.content_paste_rounded,
                          ),
                          onPress: onEnter,
                        ),
                      ],
                    ),
          ),
          if (problem != null) problem!,
          const SizedBox(height: 6),
          PhoneRepertoireSaveButton(
            key: const ValueKey('repertoire-save-position'),
            label: saveLabel,
            onPress: onSave,
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: context.chessColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final wide =
                bounds.maxWidth >= 560 && bounds.maxWidth > bounds.maxHeight;
            // With the keyboard open little is left: scroll it all then.
            final height = math.max(bounds.maxHeight, wide ? 250.0 : 390.0);
            final header = PhoneRepertoireHeader(
              title: 'Add Position',
              onFlip: onFlip,
            );
            final Widget body;
            if (wide) {
              body = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: board(height - 56),
                  ),
                  Expanded(
                    child: Column(
                      children: [controls, Expanded(child: moves), footer],
                    ),
                  ),
                ],
              );
            } else {
              final size = math.min(
                math.min(440.0, bounds.maxWidth - 32),
                // Header, controls, footer and four lines of moves.
                math.max(120.0, height - 48 - 44 - 112 - 112),
              );
              body = Column(
                children: [
                  board(size),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: controls,
                  ),
                  Expanded(child: moves),
                  footer,
                ],
              );
            }
            return SingleChildScrollView(
              physics:
                  height > bounds.maxHeight
                      ? null
                      : const NeverScrollableScrollPhysics(),
              child: SizedBox(
                height: height,
                child: Column(children: [header, Expanded(child: body)]),
              ),
            );
          },
        ),
      ),
    );
  }
}
