import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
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

/// Names a position to save. [fen] and [moves] arrive filled when the
/// position comes from a board; otherwise the reader types a FEN or a line
/// of moves and the board follows. Resolves to the position to save.
Future<RepertoirePosition?> showRepertoirePositionDialog(
  BuildContext context, {
  String? fen,
  List<String> moves = const [],
  String? suggestedTitle,
}) {
  final compact = isCompactWebLayout(context);
  return showDesktopDialog<RepertoirePosition>(
    context,
    builder:
        (_) =>
            compact
                ? _PhonePositionDialog(
                  fen: fen,
                  moves: moves,
                  suggestedTitle: suggestedTitle,
                )
                : _PositionDialog(
                  fen: fen,
                  moves: moves,
                  suggestedTitle: suggestedTitle,
                ),
  );
}

class _PhonePositionDialog extends HookWidget {
  const _PhonePositionDialog({
    required this.fen,
    required this.moves,
    required this.suggestedTitle,
  });

  final String? fen;
  final List<String> moves;
  final String? suggestedTitle;

  @override
  Widget build(BuildContext context) {
    final fixed = fen != null;
    final line = useMemoized(
      () => PhoneRepertoireLine()..load(moves, fen: fen),
    );
    final revision = useState(0);
    final title = useTextEditingController(text: suggestedTitle ?? '');
    final input = useTextEditingController();
    final entering = useState(false);
    final error = useState<String?>(null);
    final label = line.label?.hierarchyLabel;
    final ready = error.value == null && (fixed || !line.atStart);

    void save() {
      if (!ready || ModalRoute.of(context)?.isCurrent == false) return;
      final name = title.text.trim();
      final result = RepertoirePosition.fromJson({
        'fen': fen ?? line.position.fen,
        'moves': fixed ? moves : line.moves,
        'title': name.isEmpty ? label ?? 'Saved position' : name,
      });
      if (result != null) Navigator.of(context).pop(result);
    }

    void changed() {
      error.value = null;
      input.clear();
      entering.value = false;
      revision.value++;
    }

    void typed(String value) {
      final read = readRepertoirePositionInput(value);
      error.value = read.error;
      line.load(read.moves, fen: read.fen);
      revision.value++;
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
      note: const Text(
        'Games that reach it show up, live ones too.',
        textAlign: TextAlign.center,
        style: RepertoireType.note,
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
                    Text(label, style: RepertoireType.heading),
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
                          const Icon(
                            Icons.content_paste_rounded,
                            color: kWhiteColor70,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Paste FEN or moves',
                              style: RepertoireType.body,
                            ),
                          ),
                          Icon(
                            entering.value
                                ? Icons.expand_less
                                : Icons.expand_more,
                            color: kWhiteColor70,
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
                      style: RepertoireType.note.copyWith(color: kRedColor),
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

class _PositionDialog extends HookConsumerWidget {
  const _PositionDialog({
    required this.fen,
    required this.moves,
    required this.suggestedTitle,
  });

  final String? fen;
  final List<String> moves;
  final String? suggestedTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fen != null;
    final title = useTextEditingController(text: suggestedTitle ?? '');
    final input = useTextEditingController();
    final typed = useState('');
    final attempted = useState(false);
    useListenable(title);
    final read =
        fixed
            ? (fen: fen, moves: moves, error: null)
            : readRepertoirePositionInput(typed.value);
    final board = repertoireLineBoard(moves: read.moves, fen: read.fen);
    final name = title.text.trim();
    final ready = read.fen != null && name.isNotEmpty;
    final after = repertoireAfterLine(read.moves);

    void save() {
      attempted.value = true;
      if (!ready) return;
      final position = RepertoirePosition.fromJson({
        'fen': read.fen,
        'title': name,
        'moves': read.moves,
      });
      if (position != null) Navigator.of(context).pop(position);
    }

    String? problem;
    if (attempted.value) {
      if (read.fen == null) {
        problem = read.error ?? 'Enter a FEN or a line of moves.';
      } else if (name.isEmpty) {
        problem = 'Give the position a name.';
      }
    } else if (read.error != null && typed.value.trim().isNotEmpty) {
      problem = read.error;
    }

    return RepertoireDialogFrame(
      width: 600,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            fixed ? 'Save position to Repertoire' : 'Add a position',
            style: RepertoireType.heading,
          ),
          const SizedBox(height: 4),
          const Text(
            'Every game that reaches it, whatever the move order, gathers '
            'here. Its games are free.',
            style: RepertoireType.meta,
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RepertoireBoard(
                fen: board.fen ?? read.fen ?? _startFen,
                lastMove: board.lastMove,
                size: 208,
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RepertoireField(
                      controller: title,
                      autofocus: fixed,
                      hint: 'Name, like "My Najdorf with 6.Be3"',
                      onSubmitted: (_) => save(),
                    ),
                    if (!fixed) ...[
                      const SizedBox(height: 10),
                      RepertoireField(
                        controller: input,
                        autofocus: true,
                        monospace: true,
                        maxLines: 4,
                        hint: 'FEN, or moves: 1.e4 c5 2.Nf3 d6',
                        onChanged: (value) => typed.value = value,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (after != null)
                      Text(after, style: RepertoireType.meta)
                    else if (read.fen != null && read.moves.isEmpty)
                      const Text(
                        'A set-up position, without the moves to it.',
                        style: RepertoireType.meta,
                      ),
                    if (problem != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        problem,
                        style: RepertoireType.meta.copyWith(color: kRedColor),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              DesktopDialogButton(
                label: 'Cancel',
                onPress: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              DesktopDialogButton(
                label: 'Save position',
                tone: DesktopDialogButtonTone.primary,
                onPress: save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// The key a saved position is known by, for a FEN from anywhere.
String repertoireKeyOfFen(String fen) {
  try {
    return repertoirePositionKey(Chess.fromSetup(Setup.parseFen(fen)).fen);
  } catch (_) {
    return repertoirePositionKey(fen);
  }
}
