import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

/// Picks an opening to save: the bundled ECO catalogue searched by name,
/// code or moves, each result drawn as the board its line ends on. The
/// phone's `RepertoireOpeningPicker`, as a desktop dialog.
Future<OpeningSearchSelection?> showRepertoireOpeningPicker(
  BuildContext context,
) => showDesktopDialog<OpeningSearchSelection>(
  context,
  builder: (_) => const _OpeningPicker(),
);

class _OpeningPicker extends HookWidget {
  const _OpeningPicker();

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    final query = useState('');
    final highlighted = useState(0);
    final results = useMemoized(
      () => searchOpeningSuggestions(query.value, limit: 24),
      [query.value],
    );
    final tooShort =
        results.isEmpty &&
        query.value.trim().length < minimumOpeningSearchCharacters;
    void pick(OpeningSearchSuggestion suggestion) =>
        Navigator.of(context).pop(suggestion.selection);

    KeyEventResult onKey(FocusNode _, KeyEvent event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      if (results.isEmpty) return KeyEventResult.ignored;
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        highlighted.value = (highlighted.value + 1) % results.length;
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        highlighted.value =
            (highlighted.value - 1 + results.length) % results.length;
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    return RepertoireDialogFrame(
      width: 560,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Focus(
        onKeyEvent: onKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Add an opening', style: RepertoireType.heading),
            const SizedBox(height: 4),
            const Text(
              'Every game that reaches it gathers in Repertoire.',
              style: RepertoireType.meta,
            ),
            const SizedBox(height: 14),
            RepertoireField(
              controller: controller,
              autofocus: true,
              hint: 'Najdorf, B90 or 1.e4 c5 2.Nf3',
              onChanged: (value) {
                query.value = value;
                highlighted.value = 0;
              },
              onSubmitted: (_) {
                if (results.isNotEmpty) {
                  pick(results[highlighted.value.clamp(0, results.length - 1)]);
                }
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 380,
              child:
                  results.isEmpty
                      ? Center(
                        child: Text(
                          tooShort
                              ? 'Type at least $minimumOpeningSearchCharacters '
                                  'characters, or an ECO code.'
                              : 'No opening matches "${query.value.trim()}".',
                          style: RepertoireType.note,
                          textAlign: TextAlign.center,
                        ),
                      )
                      : ListView.builder(
                        physics: const DesktopScrollPhysics(),
                        itemCount: results.length,
                        itemExtent: 64,
                        itemBuilder:
                            (context, index) => _OpeningResult(
                              suggestion: results[index],
                              highlighted: index == highlighted.value,
                              onPick: () => pick(results[index]),
                            ),
                      ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                DesktopDialogButton(
                  label: 'Cancel',
                  onPress: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OpeningResult extends StatelessWidget {
  const _OpeningResult({
    required this.suggestion,
    required this.highlighted,
    required this.onPick,
  });

  final OpeningSearchSuggestion suggestion;
  final bool highlighted;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final line = repertoireLineBoard(moves: suggestion.movePath);
    final board =
        line.fen == null
            ? repertoireLineBoard(
              moves: repertoireEcoLine(suggestion.codeLabel),
            )
            : line;
    final after = repertoireAfterLine(suggestion.movePath);
    return DesktopTappable(
      onPress: onPick,
      semanticsLabel: suggestion.hierarchyLabel,
      borderRadius: BorderRadius.circular(8),
      hoverColor: kBlack3Color,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: highlighted ? kBlack3Color : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            RepertoireBoard(
              fen: board.fen,
              lastMove: board.lastMove,
              size: 48,
              radius: 4,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    suggestion.hierarchyLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RepertoireType.body,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      suggestion.codeLabel,
                      if (after != null) after,
                      if (suggestion.isAggregate) 'every line',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RepertoireType.meta,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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
}) => showDesktopDialog<RepertoirePosition>(
  context,
  builder:
      (_) => _PositionDialog(
        fen: fen,
        moves: moves,
        suggestedTitle: suggestedTitle,
      ),
);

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
