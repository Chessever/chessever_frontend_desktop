import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Card view (the toolbar's "Card view", `DesktopCardLayout.compact`).
///
/// Pins what the For You strip showed broken on app.chessever.com: results
/// floating at a different x for every name length (a Flexible name beside
/// a Spacer split the free space), a 3 px eval rail whose dark half vanished
/// into the card and left a stray white sliver on the edge, and text set
/// closer to the left edge than the right.
void main() {
  testWidgets(
    'phone pairing names, ratings and result stay legible when switching themes',
    (tester) async {
      final card = _finishedCards.first;
      final content = PhoneTournamentCards(
        child: SizedBox(
          width: 355,
          height: PhoneCardMetrics.pairingHeight,
          child: DesktopGameCard(
            data: card,
            layout: DesktopCardLayout.compact,
            onTap: () {},
          ),
        ),
      );
      for (final theme in [
        AppTheme.darkTheme,
        AppTheme.lightTheme,
        AppTheme.darkTheme,
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              boardSettingsProviderNew.overrideWith(_BoardSettings.new),
              engineSettingsProviderNew.overrideWith(_EngineSettings.new),
            ],
            child: MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(body: content),
            ),
          ),
        );
        await tester.pump();
        final backgrounds =
            tester
                .widgetList<Container>(
                  find.ancestor(
                    of: find.text(card.whiteName),
                    matching: find.byType(Container),
                  ),
                )
                .map((c) => c.decoration)
                .whereType<BoxDecoration>()
                .map((d) => d.color)
                .whereType<Color>();
        final surface = Color.alphaBlend(
          backgrounds.first,
          theme.colorScheme.surface,
        );
        for (final label in [
          card.whiteName,
          card.blackName,
          'GM 2700',
          'GM 2650',
          '0–1',
        ]) {
          final ink = tester.widget<Text>(find.text(label)).style!.color!;
          final a = Color.alphaBlend(ink, surface).computeLuminance() + .05;
          final b = surface.computeLuminance() + .05;
          expect(
            a > b ? a / b : b / a,
            greaterThanOrEqualTo(4.5),
            reason: label,
          );
        }
      }
    },
  );

  testWidgets(
    'desktop card and list keep the losing player readable in light mode',
    (tester) async {
      final card = _finishedCards.first;
      for (final layout in [
        DesktopCardLayout.compact,
        DesktopCardLayout.list,
      ]) {
        await _pumpCards(
          tester,
          [card],
          600,
          layout: layout,
          theme: AppTheme.lightTheme,
        );
        final name = _inCard(card.id, find.textContaining('Xiong'));
        final ink = tester.widget<Text>(name).style!.color!;
        for (final fill in [ChessColors.light.panel, ChessColors.light.hover]) {
          final foreground = Color.alphaBlend(ink, fill);
          expect(
            (fill.computeLuminance() + .05) /
                (foreground.computeLuminance() + .05),
            greaterThanOrEqualTo(4.5),
            reason: layout.name,
          );
        }
      }
    },
  );

  const cardWidth = 395.0;
  const inset = 14.0;

  testWidgets('every result in a column of cards shares one right edge', (
    tester,
  ) async {
    await _pumpCards(tester, _finishedCards, cardWidth);

    final rights = <String, double>{};
    for (final card in _finishedCards) {
      final cardRect = tester.getRect(find.byKey(ValueKey(card.id)));
      expect(cardRect.height, closeTo(84, 0.001), reason: '${card.id} height');
      for (final result in _resultsOf(card)) {
        final rect = tester.getRect(_inCard(card.id, find.text(result)).first);
        rights['${card.id} $result'] = rect.right - cardRect.left;
      }
    }
    for (final entry in rights.entries) {
      expect(
        entry.value,
        closeTo(cardWidth - inset, 0.001),
        reason: '${entry.key}: $rights',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('both player lines of a card end on the same x', (tester) async {
    // A short and a long name in one card: the draw shows "½" twice.
    await _pumpCards(tester, [_shortVsLong], cardWidth);
    final halves = _inCard(_shortVsLong.id, find.text('½'));
    expect(halves, findsNWidgets(2));
    expect(
      tester.getRect(halves.at(0)).right,
      closeTo(tester.getRect(halves.at(1)).right, 0.001),
    );
  });

  testWidgets('card view draws no eval bar, even with an eval to show', (
    tester,
  ) async {
    await _pumpCards(
      tester,
      [_withEval],
      cardWidth,
      overrides: [
        gameCardEvalCacheOnlyProvider(_evalFen).overrideWith(
          (ref) async => CloudEval(
            fen: _evalFen,
            knodes: 1,
            depth: 12,
            pvs: [Pv(moves: 'e2e4', cp: 130)],
          ),
        ),
      ],
    );
    await tester.pump();

    expect(
      _inCard(_withEval.id, find.byType(EvaluationBarWidgetForGames)),
      findsNothing,
    );
    // The first thing inside the card's left inset is the flag, not a rail.
    final cardRect = tester.getRect(find.byKey(ValueKey(_withEval.id)));
    final flag = _inCard(_withEval.id, find.byType(BackfilledFederationFlag));
    expect(
      tester.getRect(flag.first).left - cardRect.left,
      closeTo(inset, 0.001),
    );
  });

  testWidgets('a live card pins its clocks to the right edge', (tester) async {
    await _pumpCards(tester, [_live], cardWidth);
    final cardRect = tester.getRect(find.byKey(ValueKey(_live.id)));
    final clocks = _inCard(_live.id, find.textContaining(':'));
    expect(clocks, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      expect(
        tester.getRect(clocks.at(i)).right - cardRect.left,
        closeTo(cardWidth - inset, 0.001),
        reason: 'clock $i',
      );
    }
    expect(_inCard(_live.id, find.text('Live')), findsOneWidget);
  });

  for (final layout in DesktopCardLayout.values) {
    testWidgets('${layout.name} omits each missing clock', (tester) async {
      final lastMove = DateTime.now();
      final noClocks = _card(
        id: 'no-clocks',
        whiteName: 'White',
        blackName: 'Black',
        status: GameStatus.ongoing,
        activePlayer: Side.black,
        lastMoveTime: lastMove,
      );
      final oneClock = _card(
        id: 'one-clock',
        whiteName: 'White',
        blackName: 'Black',
        status: GameStatus.ongoing,
        whiteClockSeconds: 0,
        activePlayer: Side.black,
        lastMoveTime: lastMove,
      );
      await _pumpCards(tester, [noClocks, oneClock], cardWidth, layout: layout);

      expect(find.text('--:--'), findsNothing);
      expect(find.byType(AtomicCountdownText), findsOneWidget);
      expect(_inCard(oneClock.id, find.text('00:00')), findsOneWidget);
    });
  }

  testWidgets('a narrow card keeps its text inside an even inset', (
    tester,
  ) async {
    // Phone-width browsers lay the flow out a single card wide.
    const narrow = 220.0;
    await _pumpCards(tester, [_shortVsLong, _live], narrow);
    expect(tester.takeException(), isNull);
    for (final card in [_shortVsLong, _live]) {
      final cardRect = tester.getRect(find.byKey(ValueKey(card.id)));
      for (final element
          in _inCard(card.id, find.byType(RichText)).evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(
          rect.left,
          greaterThanOrEqualTo(cardRect.left + inset - 0.001),
          reason: '${card.id} text at $rect',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(cardRect.right - inset + 0.001),
          reason: '${card.id} text at $rect',
        );
      }
    }
  });
}

Iterable<String> _resultsOf(GameCardData card) => switch (card.status) {
  GameStatus.whiteWins || GameStatus.blackWins => const ['1', '0'],
  GameStatus.draw => const ['½'],
  _ => const <String>[],
};

Finder _inCard(String id, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey(id)), matching: matching);

Future<void> _pumpCards(
  WidgetTester tester,
  List<GameCardData> cards,
  double width, {
  DesktopCardLayout layout = DesktopCardLayout.compact,
  ThemeData? theme,
  List<Override> overrides = const [],
}) async {
  await tester.binding.setSurfaceSize(Size(width + 40, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        ...overrides,
      ],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final card in cards) ...[
                    SizedBox(
                      height: layout == DesktopCardLayout.grid ? 380 : null,
                      child: DesktopGameCard(
                        key: ValueKey(card.id),
                        data: card,
                        layout: layout,
                        onTap: () {},
                        allowStockfishFallback: false,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

GameCardData _card({
  required String id,
  required String whiteName,
  required String blackName,
  required GameStatus status,
  String whiteTitle = 'GM',
  String blackTitle = 'GM',
  int whiteRating = 2700,
  int blackRating = 2650,
  bool hasStarted = true,
  String openingName = 'Sicilian defence',
  int? whiteClockSeconds,
  int? blackClockSeconds,
  Side? activePlayer,
  DateTime? lastMoveTime,
  String? fen,
}) => GameCardData(
  id: id,
  title: '$whiteName vs $blackName',
  whiteName: whiteName,
  blackName: blackName,
  whiteFederation: 'USA',
  blackFederation: 'KAZ',
  whiteTitle: whiteTitle,
  blackTitle: blackTitle,
  whiteRating: whiteRating,
  blackRating: blackRating,
  fen: fen,
  status: status,
  hasStarted: hasStarted,
  openingName: openingName,
  whiteClockSeconds: whiteClockSeconds,
  blackClockSeconds: blackClockSeconds,
  activePlayer: activePlayer,
  lastMoveTime: lastMoveTime,
);

// Names from the reported screenshot: short, long, titled and untitled.
final _finishedCards = [
  _card(
    id: 'xiong-nakamura',
    whiteName: 'Xiong, J.',
    blackName: 'Nakamura, H.',
    status: GameStatus.blackWins,
  ),
  _card(
    id: 'caruana-yoo',
    whiteName: 'Caruana, F.',
    blackName: 'Yoo, C.',
    status: GameStatus.draw,
  ),
  _card(
    id: 'grischuk-bortnyk',
    whiteName: 'Grischuk, A.',
    blackName: 'Bortnyk, O.',
    status: GameStatus.whiteWins,
    openingName: "Sicilian, Alapin's variation (2.c3)",
  ),
  _card(
    id: 'fedoseev-spence',
    whiteName: 'Fedoseev, V.',
    blackName: 'Spence, I.',
    blackTitle: '',
    status: GameStatus.whiteWins,
  ),
];

final _shortVsLong = _card(
  id: 'short-long',
  whiteName: 'So, W.',
  blackName: 'Praggnanandhaa, Rameshbabu',
  status: GameStatus.draw,
  openingName: 'Nimzo-Indian Defense: Reshevsky Variation',
);

final _live = _card(
  id: 'live',
  whiteName: 'Makhnev, D.',
  blackName: 'Esipenko, A.',
  status: GameStatus.ongoing,
  whiteClockSeconds: 663,
  blackClockSeconds: 1179,
  activePlayer: Side.white,
);

const _evalFen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

final _withEval = _card(
  id: 'with-eval',
  whiteName: 'Ansat, A.',
  blackName: 'Sarana, A.',
  status: GameStatus.blackWins,
  fen: _evalFen,
);

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}
