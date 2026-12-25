import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/desktop_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/theme/app_theme.dart';

/// What the reader typed into the position dialog, read either way.
({String? fen, List<String> moves, String? error}) readRepertoirePositionInput(
  String raw,
) {
  final text = raw.trim();
  if (text.isEmpty) return (fen: null, moves: const [], error: null);
  // A FEN has its eight ranks separated by slashes.
  if (text.split(' ').first.split('/').length == 8) {
    try {
      final fen = Chess.fromSetup(Setup.parseFen(text)).fen;
      return (fen: fen, moves: const [], error: null);
    } catch (_) {
      return (
        fen: null,
        moves: const [],
        error: 'That FEN is not a legal position.',
      );
    }
  }
  final tokens = [
    for (final token in text.split(RegExp(r'\s+')))
      if (token.replaceAll(RegExp(r'^\d+\.+'), '') case final san
          when san.isNotEmpty && !RegExp(r'^\d+\.*$').hasMatch(san))
        san,
  ];
  final end = repertoireLineEnd(tokens);
  if (end == null) {
    return (
      fen: null,
      moves: const [],
      error: 'Those moves do not play from the start position.',
    );
  }
  return (fen: end.fen, moves: tokens, error: null);
}

/// A board's position, ready to save under the last named opening on its way.
RepertoirePosition? boardRepertoirePosition(String fen, List<String> moves) {
  final opening = (PhoneRepertoireLine()..load(moves, fen: fen)).label;
  return RepertoirePosition.fromJson({
    'fen': fen,
    'moves': moves,
    'title': opening?.hierarchyLabel ?? 'Saved position',
  });
}

/// A position from an existing game stays fixed. From Repertoire the reader
/// can play a line or paste moves or a FEN, then continue from that position.
/// With [onSave] the dialog stays open for the next position: [isSaved] marks
/// one that is in Repertoire already, and [onUndo] takes the last save back.
Future<RepertoirePosition?> showRepertoirePositionDialog(
  BuildContext context, {
  String? fen,
  List<String> moves = const [],
  Future<bool> Function(RepertoirePosition)? onSave,
  required Future<bool> Function(String id) onUndo,
  required bool Function(String id) isSaved,
}) {
  final compact = isCompactWebLayout(context);
  return showDesktopDialog<RepertoirePosition>(
    context,
    builder:
        (_) => _PositionDialog(
          compact: compact,
          fen: fen,
          moves: moves,
          onSave: onSave,
          onUndo: onUndo,
          isSaved: isSaved,
        ),
  );
}

class _PositionDialog extends HookWidget {
  const _PositionDialog({
    required this.compact,
    required this.fen,
    required this.moves,
    required this.onSave,
    required this.onUndo,
    required this.isSaved,
  });

  final bool compact;
  final String? fen;
  final List<String> moves;
  final Future<bool> Function(RepertoirePosition)? onSave;
  final Future<bool> Function(String id) onUndo;
  final bool Function(String id) isSaved;

  @override
  Widget build(BuildContext context) {
    final fixed = fen != null;
    final line = useMemoized(
      () => PhoneRepertoireLine()..load(moves, fen: fen),
    );
    final revision = useState(0);
    final title = useTextEditingController();
    final input = useTextEditingController();
    final entering = useState(false);
    final error = useState<String?>(null);
    final opening = line.label;
    final label = opening?.hierarchyLabel;
    final saving = useState(false);
    final added = useState(false);
    final id = repertoirePositionKey(line.position.fen);
    final saved = isSaved(id);
    final ready =
        !saving.value &&
        !added.value &&
        !saved &&
        error.value == null &&
        (fixed || !line.atStart);

    Future<void> save() async {
      if (saving.value ||
          added.value ||
          !ready ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final name = title.text.trim();
      final result = RepertoirePosition.fromJson({
        'fen': fen ?? line.position.fen,
        'moves': fixed ? moves : line.moves,
        'title': name.isEmpty ? label ?? 'Saved position' : name,
      });
      if (result == null) return;
      final persist = onSave;
      if (persist == null) {
        Navigator.of(context).pop(result);
        return;
      }
      final draft = revision.value;
      saving.value = true;
      try {
        final saved = await persist(result);
        if (!context.mounted || !saved || draft != revision.value) return;
        added.value = true;
        title.clear();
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

    final note =
        added.value
            ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Flexible(child: RepertoireAddedNote('Position added')),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  key: const ValueKey('repertoire-position-undo'),
                  label: 'Undo',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress: saving.value ? null : undo,
                ),
              ],
            )
            : saved && error.value == null
            ? Text('In Repertoire', style: RepertoireType.count(context))
            : null;

    void changed() {
      added.value = false;
      error.value = null;
      input.clear();
      entering.value = false;
      revision.value++;
    }

    void typed(String value) {
      added.value = false;
      final read = readRepertoirePositionInput(value);
      error.value = read.error;
      // Leave the last valid board visible while typing a partial move.
      if (compact || read.error == null) line.load(read.moves, fen: read.fen);
      revision.value++;
    }

    if (!compact) {
      final after = repertoireAfterLine(line.moves);
      final details = [
        if (opening != null) opening.codeLabel,
        if (after != null) after,
      ].join(' · ');
      final fields = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label ??
                (line.atStart && !fixed ? 'Play a line' : 'Custom position'),
            style: RepertoireType.heading(context),
          ),
          const SizedBox(height: 6),
          Text(
            details.isNotEmpty
                ? details
                : line.atStart && !fixed
                ? 'Drag a piece or click two squares to make a move.'
                : 'Games that reach this position will appear in your repertoire.',
            style: RepertoireType.note(context),
          ),
          const SizedBox(height: 18),
          Text('Position name', style: RepertoireType.body(context)),
          const SizedBox(height: 8),
          RepertoireField(
            key: const ValueKey('repertoire-position-title'),
            controller: title,
            autofocus: fixed,
            hint: label ?? 'Optional',
            onSubmitted: (_) => save(),
          ),
          if (!fixed) ...[
            const SizedBox(height: 20),
            Text('Paste FEN or moves', style: RepertoireType.body(context)),
            const SizedBox(height: 8),
            RepertoireField(
              key: const ValueKey('repertoire-position-fen'),
              controller: input,
              monospace: true,
              maxLines: 4,
              hint: '1.e4 c5 2.Nf3 d6',
              onChanged: typed,
            ),
            const SizedBox(height: 8),
            if (error.value case final problem?)
              Text(
                problem,
                style: RepertoireType.meta(
                  context,
                ).copyWith(color: context.chessColors.error),
              )
            else
              Text(
                'You can keep playing from the pasted position.',
                style: RepertoireType.meta(context),
              ),
          ],
        ],
      );
      return RepertoireDialogFrame(
        width: fixed ? 660 : 840,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              fixed ? 'Save position to Repertoire' : 'Add a position',
              style: RepertoireType.title(context),
            ),
            const SizedBox(height: 18),
            Flexible(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final stacked = bounds.maxWidth < 560;
                  final available =
                      stacked ? bounds.maxWidth : bounds.maxWidth - 294;
                  final size = math.min(
                    math.min(available, fixed ? 256.0 : 416.0),
                    math.max(
                      232.0,
                      bounds.maxHeight - DesktopRepertoireEditor.controlsHeight,
                    ),
                  );
                  final editor = DesktopRepertoireEditor(
                    line: line,
                    size: size,
                    fixed: fixed,
                    onChanged: changed,
                  );
                  return SingleChildScrollView(
                    child:
                        stacked
                            ? Column(
                              children: [
                                editor,
                                const SizedBox(height: 16),
                                fields,
                              ],
                            )
                            : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                editor,
                                const SizedBox(width: 24),
                                Expanded(child: fields),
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
                  child: Align(alignment: Alignment.centerLeft, child: note),
                ),
                DesktopDialogButton(
                  label: onSave == null ? 'Cancel' : 'Done',
                  onPress:
                      saving.value ? null : () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  key: const ValueKey('repertoire-save-position'),
                  label: 'Save position',
                  tone: DesktopDialogButtonTone.primary,
                  onPress: ready ? save : null,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return PhoneRepertoireEditor(
      title: 'Add Position',
      saveLabel: 'Add Position',
      saveKey: 'repertoire-save-position',
      line: line,
      fixed: fixed,
      position: true,
      onSave: ready ? save : null,
      onChanged: changed,
      note:
          note != null
              ? Center(child: note)
              : Text(
                'Games that reach it show up, live ones too.',
                textAlign: TextAlign.center,
                style: RepertoireType.note(context),
              ),
      children: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ready) ...[
                  if (label != null) ...[
                    Text(label, style: RepertoireType.heading(context)),
                    const SizedBox(height: 8),
                  ],
                  RepertoireField(
                    key: const ValueKey('repertoire-position-title'),
                    controller: title,
                    hint: 'Position name (optional)',
                    onSubmitted: (_) => save(),
                  ),
                ],
                if (!fixed) ...[
                  DesktopTappable(
                    key: const ValueKey('repertoire-position-input'),
                    onPress: () {
                      if (entering.value && error.value != null) {
                        input.clear();
                        error.value = null;
                      }
                      entering.value = !entering.value;
                    },
                    child: SizedBox(
                      height: 44,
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
                          Icon(
                            entering.value
                                ? Icons.expand_less
                                : Icons.expand_more,
                            color: context.chessColors.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (entering.value)
                    RepertoireField(
                      key: const ValueKey('repertoire-position-fen'),
                      autofocus: true,
                      controller: input,
                      maxLines: 4,
                      hint: 'FEN, or moves: 1.e4 c5 2.Nf3 d6',
                      onChanged: typed,
                    ),
                  if (error.value case final problem?)
                    Text(
                      problem,
                      style: RepertoireType.note(
                        context,
                      ).copyWith(color: context.chessColors.error),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The key a saved position is known by, for a FEN from anywhere.
String repertoireKeyOfFen(String fen) {
  try {
    return repertoirePositionKey(Chess.fromSetup(Setup.parseFen(fen)).fen);
  } catch (_) {
    return repertoirePositionKey(fen);
  }
}
