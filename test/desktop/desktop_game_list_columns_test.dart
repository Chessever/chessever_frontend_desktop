import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The list row's fixed column grid: two halves mirrored about the result.
/// Finished, live and not-started rows, with short, long, titled and
/// untitled names, all land the inner edge of both players, their ratings,
/// result and opening on the same x. Pins the grid the
/// Home sections showed broken: a variable-width score pill pushing the
/// black side around, live clocks appearing between name and rating, and
/// titles lengthening or vanishing from row to row.
void main() {
  testWidgets('wide list rows share one column grid in every state', (
    tester,
  ) async {
    await _pumpRows(tester, _wideRows, 1400);

    // Flags: each comes first in its player, so the right column of them
    // lines up and the left one sits just before its own title or name.
    for (final row in _wideRows) {
      final flags = _inRow(row.id, find.byType(BackfilledFederationFlag));
      final whiteStart =
          row.whiteTitle.isEmpty
              ? _nameLeft(tester, row.id, _whiteNameFragment[row.id]!)
              : tester
                  .getRect(_inRow(row.id, find.text(row.whiteTitle)).first)
                  .left;
      expect(
        tester.getRect(flags.at(0)).right + 8,
        closeTo(whiteStart, 0.001),
        reason: '${row.id} white flag',
      );
      expect(
        tester.getRect(flags.at(1)).left,
        closeTo(_flagLeft(tester, _wideRows.first.id, 1), 0.001),
        reason: '${row.id} black flag',
      );
      expect(
        tester.getRect(find.byKey(ValueKey(row.id))).height,
        closeTo(40, 0.001),
        reason: '${row.id} row height',
      );
    }

    // The halves mirror about the result: the left name is right-aligned
    // so it ends against its rating on every row, titled or not, live or
    // finished, and a long name truncates inside its slot instead of
    // pushing anything.
    final whiteNameRights = {
      for (final row in _wideRows)
        row.id: _nameRight(tester, row.id, _whiteNameFragment[row.id]!),
    };
    expect(
      whiteNameRights.values.toSet(),
      hasLength(1),
      reason: '$whiteNameRights',
    );
    // The right half starts at one x on every row: the title where there
    // is one, else the name itself.
    final blackStarts = {
      for (final row in _wideRows)
        row.id:
            row.blackTitle.isEmpty
                ? _nameLeft(tester, row.id, _blackNameFragment[row.id]!)
                : tester
                    .getRect(_inRow(row.id, find.text(row.blackTitle)).last)
                    .left,
    };
    expect(blackStarts.values.toSet(), hasLength(1), reason: '$blackStarts');
    final blackNameLefts = {
      for (final row in _wideRows.where((r) => r.blackTitle.isNotEmpty))
        row.id: _nameLeft(tester, row.id, _blackNameFragment[row.id]!),
    };
    expect(
      blackNameLefts.values.toSet(),
      hasLength(1),
      reason: '$blackNameLefts',
    );

    // Ratings hug the result from both sides in fixed columns, on
    // finished and live rows alike (the not-started row is unrated).
    for (final (row, whiteRating, blackRating) in _ratedWideRows) {
      expect(
        _textRight(tester, row, whiteRating),
        closeTo(_textRight(tester, 'draw', '2800'), 0.001),
        reason: '$row white rating',
      );
      expect(
        _textLeft(tester, row, blackRating),
        closeTo(_textLeft(tester, 'draw', '2579'), 0.001),
        reason: '$row black rating',
      );
    }

    // The result sits centred in one fixed slot: the draw, the decisive
    // scores and the live and not-started labels share a centre x, and
    // the score plate is a compact plate, not a row-high slab.
    final centres = [
      _textCentreX(tester, 'draw', '½–½'),
      _textCentreX(tester, 'decisive', '1–0'),
      _textCentreX(tester, 'long-name', '0–1'),
      // The shared Live indicator (dot + word), centred as a whole.
      tester.getRect(_inRow('live', find.byType(LiveIndicator))).center.dx,
      _textCentreX(tester, 'not-started', 'vs'),
    ];
    for (final centre in centres) {
      expect(centre, closeTo(centres.first, 0.001));
    }
    final plate = tester.getRect(
      find
          .ancestor(
            of: _inRow('draw', find.text('½–½')),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(plate.height, closeTo(22, 0.001));
    expect(
      plate.center.dy,
      closeTo(
        tester.getRect(find.byKey(const ValueKey('draw'))).center.dy,
        0.001,
      ),
    );

    // Each clock rides on its own name's outer side, clear of the rating,
    // without moving the name's inner edge.
    final whiteClock = tester.getRect(_inRow('live', find.text('11:03')));
    final blackClock = tester.getRect(_inRow('live', find.text('19:39')));
    expect(whiteClock.right + 12, closeTo(_flagLeft(tester, 'live', 0), 0.001));
    expect(
      blackClock.left - 12,
      closeTo(_nameRight(tester, 'live', 'Esi'), 0.001),
    );

    // The opening column opens at the same x on every row.
    final openingLefts = {
      for (final row in _wideRows)
        row.id: _textLeft(tester, row.id, row.openingName!),
    };
    expect(openingLefts.values.toSet(), hasLength(1), reason: '$openingLefts');

    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow list rows keep the same columns without opening', (
    tester,
  ) async {
    final rows = [_draw, _live, _decisive];
    await _pumpRows(tester, rows, 700);

    // No opening column at this width, on any row.
    for (final row in rows) {
      expect(
        _inRow(row.id, find.text(row.openingName!)),
        findsNothing,
        reason: row.id,
      );
    }
    final blackFlags = {
      for (final row in rows) row.id: _flagLeft(tester, row.id, 1),
    };
    expect(blackFlags.values.toSet(), hasLength(1), reason: '$blackFlags');
    expect(
      _textRight(tester, 'live', '2588'),
      closeTo(_textRight(tester, 'draw', '2800'), 0.001),
    );
    expect(
      _textLeft(tester, 'live', '2684'),
      closeTo(_textLeft(tester, 'draw', '2579'), 0.001),
    );
    expect(
      _nameRight(tester, 'live', 'Mak'),
      closeTo(_nameRight(tester, 'draw', 'Nak'), 0.001),
    );
    expect(
      _nameLeft(tester, 'live', 'Esi'),
      closeTo(_nameLeft(tester, 'draw', 'Erd'), 0.001),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone-width list rows do not overflow the fixed slots', (
    tester,
  ) async {
    await _pumpRows(tester, [_draw, _live], 380);

    expect(
      _flagLeft(tester, 'live', 1),
      closeTo(_flagLeft(tester, 'draw', 1), 0.001),
    );
    // One-letter fragments: a running clock leaves the test font's wide
    // glyphs little room at this width. The right half's names still
    // start on one x.
    expect(
      _nameLeft(tester, 'live', 'E'),
      closeTo(_nameLeft(tester, 'draw', 'E'), 0.001),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the eval bar carries its signed score', (tester) async {
    const fenCp = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    const fenMate =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    final rows = [
      _row(
        id: 'eval-cp',
        whiteName: 'Alpha, A.',
        blackName: 'Beta, B.',
        whiteRating: 2600,
        blackRating: 2500,
        status: GameStatus.whiteWins,
        hasStarted: true,
        openingName: 'English opening',
        fen: fenCp,
      ),
      _row(
        id: 'eval-mate',
        whiteName: 'Gamma, G.',
        blackName: 'Delta, D.',
        whiteRating: 2400,
        blackRating: 2300,
        status: GameStatus.blackWins,
        hasStarted: true,
        openingName: 'Sicilian Defense',
        fen: fenMate,
      ),
    ];
    await _pumpRows(tester, rows, 1400, [
      gameCardEvalCacheOnlyProvider(fenCp).overrideWith(
        (ref) async => CloudEval(
          fen: fenCp,
          knodes: 1,
          depth: 12,
          pvs: [Pv(moves: 'e2e4', cp: 130)],
        ),
      ),
      gameCardEvalCacheOnlyProvider(fenMate).overrideWith(
        (ref) async => CloudEval(
          fen: fenMate,
          knodes: 1,
          depth: 12,
          pvs: [Pv(moves: 'e7e5', cp: 0, isMate: true, mate: -3)],
        ),
      ),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(_inRow('eval-cp', find.text('+1.3')), findsOneWidget);
    expect(_inRow('eval-mate', find.text('#-3')), findsOneWidget);

    // The eval closes the row: its score right-aligns at one x on every
    // row, a 40px bar and an 8px gap in from the row's 20px edge, after
    // the opening.
    for (final (id, score, opening) in [
      ('eval-cp', '+1.3', 'English opening'),
      ('eval-mate', '#-3', 'Sicilian Defense'),
    ]) {
      final rowRect = tester.getRect(find.byKey(ValueKey(id)));
      expect(
        _textRight(tester, id, score),
        closeTo(rowRect.right - 20 - 40 - 8, 0.001),
        reason: '$id score',
      );
      expect(
        _textRight(tester, id, opening),
        lessThan(_textLeft(tester, id, score)),
        reason: '$id opening before eval',
      );
    }

    // The bar fills for the eval it reads: White leads at +1.3, and a
    // forced mate for Black leaves White no share (a mate line's
    // centipawns are 0, which once drew it level at half).
    double whiteShare(String id) =>
        tester
            .getSize(
              find
                  .descendant(
                    of: _inRow(id, find.byType(EvaluationBarWidgetForGames)),
                    matching: find.byWidgetPredicate(
                      (w) => w is Container && w.color == kWhiteColor,
                    ),
                  )
                  .first,
            )
            .height /
        40;
    expect(whiteShare('eval-cp'), inExclusiveRange(0.5, 1.0));
    expect(whiteShare('eval-mate'), lessThan(0.2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a one-game embedded list panel collapses to its row', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (count, panelHeight) in [
      (1, 40.0 + kGameListPanelPadding * 2),
      (2, 80.0 + kGameListPanelPadding * 2),
      (5, 200.0 + kGameListPanelPadding * 2),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            boardSettingsProviderNew.overrideWith(_BoardSettings.new),
            engineSettingsProviderNew.overrideWith(_EngineSettings.new),
          ],
          child: MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 1200,
                // Home's event row: always sized for five list rows.
                height: 208,
                child: DesktopGameCardsFlow(
                  layout: DesktopCardLayout.list,
                  embedded: true,
                  itemCount: count,
                  itemBuilder:
                      (context, index) => DesktopGameCard(
                        key: ValueKey('game-$index'),
                        data: _draw,
                        layout: DesktopCardLayout.list,
                        onTap: () {},
                        allowStockfishFallback: false,
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final panel = tester.getRect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration == kDesktopGameListPanelDecoration,
        ),
      );
      expect(panel.height, closeTo(panelHeight, 0.001), reason: 'count $count');
      expect(panel.width, closeTo(1200, 0.001), reason: 'count $count');
      final firstCard = tester.getRect(find.byKey(const ValueKey('game-0')));
      expect(firstCard.height, closeTo(40, 0.001));
      expect(firstCard.top, closeTo(panel.top + kGameListPanelPadding, 0.001));
      expect(tester.takeException(), isNull, reason: 'count $count');
    }
  });
}

double _flagLeft(WidgetTester tester, String rowId, int side) =>
    tester
        .getRect(_inRow(rowId, find.byType(BackfilledFederationFlag)).at(side))
        .left;

double _textLeft(WidgetTester tester, String rowId, String text) =>
    tester.getRect(_inRow(rowId, find.text(text))).left;

/// Left edge of a player name, found by a surname fragment that survives
/// the surname-first clipping at narrow widths.
double _nameLeft(WidgetTester tester, String rowId, String fragment) =>
    tester.getRect(_inRow(rowId, find.textContaining(fragment))).left;

const _whiteNameFragment = {
  'draw': 'Nak',
  'decisive': 'So',
  'live': 'Mak',
  'not-started': 'Sol',
  'long-name': 'Vac',
};

const _blackNameFragment = {
  'draw': 'Erd',
  'decisive': 'Pra',
  'live': 'Esi',
  'not-started': 'Duo',
  'long-name': 'Li',
};

/// Right edge of a player name, found by a surname fragment.
double _nameRight(WidgetTester tester, String rowId, String fragment) =>
    tester.getRect(_inRow(rowId, find.textContaining(fragment))).right;

double _textRight(WidgetTester tester, String rowId, String text) =>
    tester.getRect(_inRow(rowId, find.text(text))).right;

double _textCentreX(WidgetTester tester, String rowId, String text) =>
    tester.getRect(_inRow(rowId, find.text(text))).center.dx;

Finder _inRow(String rowId, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey(rowId)), matching: matching);

Future<void> _pumpRows(
  WidgetTester tester,
  List<GameCardData> rows,
  double width, [
  List<Override> extraOverrides = const [],
]) async {
  await tester.binding.setSurfaceSize(Size(width + 40, 600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        ...extraOverrides,
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in rows)
                    DesktopGameCard(
                      key: ValueKey(row.id),
                      data: row,
                      layout: DesktopCardLayout.list,
                      onTap: () {},
                      allowStockfishFallback: false,
                    ),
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

GameCardData _row({
  required String id,
  required String whiteName,
  required String blackName,
  String whiteTitle = 'GM',
  String blackTitle = 'GM',
  required int whiteRating,
  required int blackRating,
  required GameStatus status,
  required bool hasStarted,
  required String openingName,
  String whiteFederation = 'USA',
  String blackFederation = 'TUR',
  int? whiteClockSeconds,
  int? blackClockSeconds,
  Side? activePlayer,
  String? fen,
}) => GameCardData(
  id: id,
  title: '$whiteName vs $blackName',
  whiteName: whiteName,
  blackName: blackName,
  whiteFederation: whiteFederation,
  blackFederation: blackFederation,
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
);

final _draw = _row(
  id: 'draw',
  whiteName: 'Nakamura, H.',
  blackName: 'Erdogmus, Y.',
  whiteRating: 2800,
  blackRating: 2579,
  status: GameStatus.draw,
  hasStarted: true,
  openingName: 'English opening, Agincourt variation',
);

final _decisive = _row(
  id: 'decisive',
  whiteName: 'So, W.',
  blackName: 'Praggnanandhaa, R.',
  whiteRating: 2700,
  blackRating: 2692,
  status: GameStatus.whiteWins,
  hasStarted: true,
  openingName: 'Caro-Kann defence',
  blackFederation: 'IND',
);

final _live = _row(
  id: 'live',
  whiteName: 'Makhnev, D.',
  blackName: 'Esipenko, A.',
  whiteRating: 2588,
  blackRating: 2684,
  status: GameStatus.ongoing,
  hasStarted: true,
  openingName: 'Nimzo-Indian Defense: Normal Variation',
  whiteFederation: 'KAZ',
  blackFederation: 'RUS',
  whiteClockSeconds: 663,
  blackClockSeconds: 1179,
  activePlayer: Side.white,
);

final _notStarted = _row(
  id: 'not-started',
  whiteName: 'Solo, A.',
  blackName: 'Duo, B.',
  whiteTitle: '',
  blackTitle: '',
  whiteRating: 0,
  blackRating: 0,
  status: GameStatus.unknown,
  hasStarted: false,
  openingName: 'Sicilian Defense: Four Knights Variation',
  whiteFederation: 'GER',
  blackFederation: 'FRA',
);

final _longName = _row(
  id: 'long-name',
  whiteName: 'Vachier-Lagrave, M.',
  blackName: 'Li, C.',
  whiteRating: 2720,
  blackRating: 2601,
  status: GameStatus.blackWins,
  hasStarted: true,
  openingName: "Queen's Gambit Declined Slav, exchange variation",
  whiteFederation: 'FRA',
  blackFederation: 'CHN',
);

final _wideRows = [_draw, _decisive, _live, _notStarted, _longName];

/// (row id, white rating text, black rating text) for the rated wide rows.
final _ratedWideRows = [
  ('decisive', '2700', '2692'),
  ('live', '2588', '2684'),
  ('long-name', '2720', '2601'),
];

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}
