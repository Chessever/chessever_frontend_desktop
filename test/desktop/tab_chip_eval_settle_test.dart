import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';

/// Positions a held arrow key steps through: knights out and back, so every
/// FEN differs by its move counters.
List<String> _steppedFens(int count) {
  const cycle = ['g1f3', 'g8f6', 'f3g1', 'f6g8'];
  Position position = Chess.initial;
  return [
    for (var i = 0; i < count; i++)
      (position = position.play(Move.parse(cycle[i % cycle.length])!)).fen,
  ];
}

void main() {
  testWidgets('holding an arrow key reads the tab strip eval once per pause, '
      'and a lone step still reads at once', (tester) async {
    final requested = <String>[];
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineSettingsProviderNew.overrideWith(_TestEngineSettings.new),
          gameCardEvalCacheOnlyProvider.overrideWith((ref, fen) async {
            requested.add(fen);
            return CloudEval(
              fen: fen,
              knodes: 0,
              depth: 12,
              pvs: [Pv(moves: 'e7e5', cp: 30)],
              requestedMultiPv: 1,
            );
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Consumer(
                  builder: (context, r, _) {
                    ref = r;
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(width: 600, height: 46, child: DesktopTabBar()),
              ],
            ),
          ),
        ),
      ),
    );

    openBoardGameTab(
      ref,
      const BoardTabGameArgs(
        gameId: 'held-arrow',
        pgn: '1. e4 e5 *',
        label: 'White vs Black',
        whiteName: 'White',
        blackName: 'Black',
        whiteFederation: '',
        blackFederation: '',
        whiteTitle: '',
        blackTitle: '',
      ),
      reuseExisting: false,
    );
    final tabId = ref.read(desktopTabsProvider).activeId!;
    await tester.pump(const Duration(seconds: 1));

    final fens = _steppedFens(61);
    final fenWriter = ref.read(boardTabFenProvider.notifier);

    // A lone step after a pause shows its eval on the next frame.
    requested.clear();
    fenWriter.setFen(tabId, fens.first);
    await tester.pump();
    expect(requested, [fens.first]);
    await tester.pump(const Duration(seconds: 1));

    // A held key: one step every 30 ms through 60 plies.
    requested.clear();
    for (final fen in fens.skip(1)) {
      fenWriter.setFen(tabId, fen);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(seconds: 1));
    final heldReads = requested.toSet().length;
    // ignore: avoid_print
    print('tab strip eval reads while holding through 60 plies: $heldReads');

    expect(requested.last, fens.last, reason: 'the strip ends on the board');
    expect(heldReads, lessThanOrEqualTo(2));

    // Let the settings store's open timeout run out before teardown.
    await tester.pump(const Duration(seconds: 5));
  });
}

class _TestEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}
