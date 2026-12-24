import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' show Chess, Move, Position;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/setup/visitor_page.dart';
import 'package:chessever/desktop/setup/web_setup_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

/// What the list opens with, most played first. The search has the rest.
final List<OpeningSearchSelection> _starters = [
  for (final code in const [
    'B9', // Sicilian: Najdorf
    'D30-D42', // Queen's Gambit Declined
    'C60-C99', // Ruy Lopez
    'B10-B19', // Caro-Kann
    'C50', // Italian Game
    'E6+E7+E8+E9', // King's Indian
    'C00-C19', // French
    'E01-E09', // Catalan
    '', // London System
    'E20-E59', // Nimzo-Indian
    'D10-D15', // Slav
    'A10-A39', // English
    'B7', // Sicilian: Dragon
    'B46', // Sicilian, Taimanov
    'B22', // Sicilian, Alapin
    'C42-C43', // Petrov
    'C45', // Scotch
    'C65', // Berlin
    'C89', // Marshall
    'C15', // Winawer
    'B01', // Scandinavian
    'B07-B09', // Pirc
    'D20-D29', // Queen's Gambit Accepted
    'D80-D99', // Grünfeld
    'D43-D49', // Semi-Slav
    'E12-E19', // Queen's Indian
    'A60-A79', // Benoni
    'A80-A99', // Dutch
    'A04-A09', // Réti
    'C30-C39', // King's Gambit
    'C25-C29', // Vienna
    'A57-A59', // Benko
  ])
    code.isEmpty
        // A line of its own in a code it shares with others.
        ? OpeningSearchSelection(
          filter: GameEcoFilter.forCode('D02'),
          hierarchyLabel: 'London System',
          movePath: const ['d4', 'd5', 'Nf3', 'Nf6', 'Bf4'],
          isAggregate: false,
        )
        : OpeningSearchSelection.forFilter(GameEcoFilter.forCode(code)),
];

/// "1.e4 c5 2.Nf3"
String _numbered(List<String> moves) => [
  for (final (i, move) in moves.indexed)
    i.isEven ? '${i ~/ 2 + 1}.$move' : move,
].join(' ');

/// Repertoire for a visitor: up to four openings to follow, the last one
/// played out on the board.
///
/// They are the browser's own signed-out Repertoire, which an account takes
/// over when it signs in here (`keepVisitorOpenings`).
class RepertoireVisitorPage extends ConsumerStatefulWidget {
  const RepertoireVisitorPage({super.key});

  @override
  ConsumerState<RepertoireVisitorPage> createState() =>
      _RepertoireVisitorPageState();
}

class _RepertoireVisitorPageState extends ConsumerState<RepertoireVisitorPage>
    with VisitorSignIn {
  final _search = TextEditingController();
  final _scroll = DesktopScrollController();
  Timer? _typing;
  String _query = '';

  /// The opening that was just picked: the board plays it once.
  String? _playing;

  @override
  VisitorGateAction get gate => VisitorGateAction.openRepertoire;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _type(String value) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _query = value.trim());
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _toggle(RepertoireOpening opening) async {
    final has = ref
        .read(myRepertoireProvider(null))
        .openings
        .any((o) => o.id == opening.id);
    // Before the change: it is what mounts the board.
    _playing = has ? null : opening.id;
    final edit = await ref
        .read(myRepertoireProvider(null).notifier)
        .applyEdits(
          add: has ? const [] : [opening.selection],
          removeIds: has ? {opening.id} : const {},
          premium: false,
        );
    if (!mounted) return;
    setState(
      () =>
          signInProblem =
              edit.failed
                  ? 'This browser could not keep that line. Sign in to add it.'
                  : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = ref.watch(myRepertoireProvider(null)).openings;
    final none = picked.isEmpty;
    final full = picked.length >= freeRepertoireEntries;
    final last = picked.lastOrNull;
    return VisitorPicksPage(
      art: PaywallArt.night,
      picture:
          (wide) => _LineBoard(
            last,
            key: ValueKey(last?.id),
            play: last != null && last.id == _playing,
            wide: wide,
          ),
      pictureRoom: 330,
      pictureMost: 390,
      words:
          full
              ? (
                'Your openings',
                'are set.',
                'New games in these lines gather here.',
              )
              : (
                'Follow the lines',
                'you play.',
                'New games in your openings gather here.',
              ),
      under: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final opening in picked)
                _Chip(
                  opening.selection.hierarchyLabel,
                  onRemove:
                      signingIn ? null : () => unawaited(_toggle(opening)),
                ),
            ],
          ),
        ),
      ),
      list: _list(picked, full),
      keep:
          (wide) => VisitorKeep(
            picked: math.min(picked.length, freeRepertoireEntries),
            of: freeRepertoireEntries,
            count:
                full
                    ? 'All $freeRepertoireEntries free lines used. '
                        'Premium has no limit.'
                    : '${picked.length} of $freeRepertoireEntries free lines',
            title:
                none
                    ? 'Been here before?'
                    : picked.length == 1
                    ? 'Keep this line, free'
                    : 'Keep them, free',
            line:
                none
                    ? 'Sign in and your lines are back.'
                    : 'A free account keeps your lines on every device.',
            busy: signingIn,
            problem: signInProblem,
            bars: wide,
            onSignIn: signIn,
          ),
    );
  }

  Widget _list(List<RepertoireOpening> picked, bool full) {
    final rows =
        _query.isEmpty
            ? _starters
            : [
              for (final found in searchOpeningSuggestions(_query, limit: 40))
                found.selection,
            ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WebSetupSearch(
          controller: _search,
          hint: 'Search any opening',
          inset: 18,
          onChanged: _type,
        ),
        Expanded(
          child:
              rows.isEmpty
                  ? WebSetupNothing('No opening called “$_query”')
                  : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final opening = RepertoireOpening(rows[i]);
                      final on = picked.any((o) => o.id == opening.id);
                      return _OpeningLine(
                        opening,
                        picked: on,
                        onTap:
                            signingIn || full && !on
                                ? null
                                : () => unawaited(_toggle(opening)),
                      );
                    },
                  ),
        ),
      ],
    );
  }
}

class _OpeningLine extends StatelessWidget {
  const _OpeningLine(this.opening, {required this.picked, required this.onTap});

  final RepertoireOpening opening;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final entry = RepertoireEntry.opening(opening);
    final selection = opening.selection;
    return VisitorBoardLine(
      label: '${picked ? 'Remove' : 'Follow'} ${entry.title}',
      title: entry.title,
      line: '${selection.codeLabel} · ${_numbered(selection.movePath)}',
      board: RepertoireBoard(
        fen: entry.boardFen,
        lastMove: entry.lastMove,
        size: 50,
        radius: 4,
      ),
      icon:
          picked
              ? Icons.check_circle_rounded
              : Icons.add_circle_outline_rounded,
      picked: picked,
      onTap: onTap,
    );
  }
}

/// A picked opening under the words, taken out again with a press.
class _Chip extends StatelessWidget {
  const _Chip(this.name, {required this.onRemove});

  final String name;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    semanticsLabel: 'Remove $name',
    onPress: onRemove,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      height: 32,
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.fromLTRB(13, 0, 9, 0),
      decoration: BoxDecoration(
        color: const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const Icon(Icons.close_rounded, size: 15, color: Colors.white),
        ],
      ),
    ),
  );
}

/// An opening on a board, with its name and moves. [play] shows it move by
/// move; a reader who wants less motion gets the final position.
class _LineBoard extends StatefulWidget {
  const _LineBoard(
    this.opening, {
    super.key,
    required this.play,
    required this.wide,
  });

  final RepertoireOpening? opening;
  final bool play;
  final bool wide;

  @override
  State<_LineBoard> createState() => _LineBoardState();
}

class _LineBoardState extends State<_LineBoard> {
  late final List<({String fen, Move? move})> _steps = _read();
  late int _at = widget.play ? 0 : _steps.length - 1;
  Timer? _timer;

  List<({String fen, Move? move})> _read() {
    Position position = Chess.initial;
    final steps = <({String fen, Move? move})>[(fen: position.fen, move: null)];
    for (final san in widget.opening?.selection.movePath ?? const <String>[]) {
      final move = position.parseSan(san);
      if (move == null) break;
      position = position.play(move);
      steps.add((fen: position.fen, move: move));
    }
    return steps;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_at == _steps.length - 1) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _at = _steps.length - 1;
      return;
    }
    _timer ??= Timer.periodic(const Duration(milliseconds: 340), (timer) {
      setState(() => _at++);
      if (_at == _steps.length - 1) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    final selection = widget.opening?.selection;
    final name = SizedBox(
      height: wide ? 44 : 20,
      child:
          selection == null
              ? null
              : Text.rich(
                TextSpan(
                  text: selection.hierarchyLabel,
                  children: [
                    TextSpan(
                      text: '   ${_numbered(selection.movePath)}',
                      style: TextStyle(
                        color: const Color(0xFFC9D8E0),
                        fontSize: wide ? 14 : 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                maxLines: wide ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: wide ? 15 : 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
    );
    final step = _steps[_at];
    final edge = wide ? 9.0 : 5.0;
    return MediaQuery.withNoTextScaling(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, wide ? 0 : 12, 16, 0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder:
                    (context, room) => Center(
                      child: PaywallCard(
                        padding: EdgeInsets.all(edge),
                        child: RepertoireBoard(
                          fen: step.fen,
                          lastMove: step.move,
                          size: room.biggest.shortestSide - edge * 2,
                          radius: 5,
                        ),
                      ),
                    ),
              ),
            ),
            SizedBox(height: wide ? 12 : 6),
            name,
          ],
        ),
      ),
    );
  }
}
