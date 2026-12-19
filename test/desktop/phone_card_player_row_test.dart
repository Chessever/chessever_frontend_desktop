import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/match_play_color_mark.dart';
import 'package:chessever/desktop/widgets/phone_card_player_row.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';

final _anchor = DateTime.utc(2026, 3, 1, 9);

GameCardData _game({
  GameStatus status = GameStatus.ongoing,
  bool started = true,
  bool clocks = true,
  String name = 'Carlsen, Magnus',
  double? points,
  bool match = false,
}) => GameCardData(
  id: 'g1',
  title: 'Round 1',
  whiteName: name,
  blackName: 'Ding Liren',
  whiteFederation: 'NOR',
  blackFederation: 'CHN',
  whiteTitle: 'GM',
  blackTitle: 'GM',
  whiteRating: 2830,
  blackRating: 2730,
  fen: null,
  status: status,
  hasStarted: started,
  whiteCustomPoints: points,
  whiteClockSeconds: clocks ? 130 : null,
  blackClockCentiseconds: clocks ? 360100 : 0,
  lastMoveTime: _anchor,
  activePlayer: Side.white,
  matchPlayAnchorIsWhite: match ? false : null,
);

Future<void> _pump(
  WidgetTester tester,
  GameCardData data, {
  bool grid = false,
  bool white = true,
  bool pinned = false,
  bool locked = false,
  bool gauge = true,
  bool listPreview = false,
  bool webFont = false,
  double width = 350,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dateTimeProvider.overrideWith(
          (ref) => Stream.value(_anchor.add(const Duration(seconds: 3))),
        ),
      ],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Center(
            child: SizedBox(
              width: width,
              child: DefaultTextStyle(
                style: TextStyle(
                  fontFamily: webFont ? 'packages/forui/Inter' : 'Ahem',
                ),
                child: PhoneCardPlayerRow(
                  data: data,
                  isWhite: white,
                  grid: grid,
                  showEvaluationBar: gauge,
                  pinned: pinned,
                  locked: locked,
                  listPreview: listPreview,
                  labelBuilder:
                      listPreview
                          ? (child) => KeyedSubtree(
                            key: const ValueKey('player-link'),
                            child: child,
                          )
                          : null,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(tester.takeException(), isNull);
}

void main() {
  final row = find.byType(PhoneCardPlayerRow);
  final flag = find.byType(BackfilledFederationFlag);
  final clock = find.byType(AtomicCountdownText);

  TestWidgetsFlutterBinding.ensureInitialized();
  // Only the VM test runner bundles the actual font files. The browser
  // runner supplies a synthetic typeface for layout tests.
  group(
    'bundled Inter',
    () {
      setUpAll(() async {
        final font = FontLoader('packages/forui/Inter');
        for (final weight in ['Regular', 'SemiBold']) {
          font.addFont(
            rootBundle.load(
              'packages/forui/assets/fonts/inter/Inter-$weight.ttf',
            ),
          );
        }
        await font.load();
      });

      testWidgets(
        'web font fits the native grid labels at a 390px phone width',
        (tester) async {
          for (final (full, short) in [
            ('Carlsen, Magnus', 'Carlsen, M.'),
            ('Nakamura, Hikaru', 'Nakamura, H.'),
          ]) {
            final data = _game(name: full);
            await _pump(tester, data, grid: true, width: 176, webFont: true);
            expect(find.text('GM $short', findRichText: true), findsOneWidget);
            expect(find.text(' 2830'), findsOneWidget);
            await _pump(tester, data, width: 320, webFont: true);
            expect(find.text('GM $full', findRichText: true), findsOneWidget);
          }
        },
      );
    },
    skip:
        kIsWeb
            ? 'The browser widget runner omits the Inter asset bundle.'
            : false,
  );

  testWidgets('list previews separate rating from name and enlarge the link', (
    tester,
  ) async {
    for (final width in [142.0, 177.0, 204.0]) {
      await _pump(tester, _game(), grid: true, width: width, listPreview: true);
      final link = find.byKey(const ValueKey('player-link'));
      final detail = find.text('GM 2830', findRichText: true);
      expect(detail, findsOneWidget);
      expect(tester.getSize(link).height, 34);
      expect(
        tester.getRect(link).right,
        lessThanOrEqualTo(tester.getRect(clock).left),
      );
      expect(tester.getSize(row).height, PhoneCardPlayerRow.listHeight(true));
    }
  });

  testWidgets('full row aligns flag, name, rating and moving clock', (
    tester,
  ) async {
    await _pump(tester, _game());
    expect(tester.getSize(row).height, PhoneCardPlayerRow.fullHeight);
    expect(tester.getSize(flag), const Size(12, 10));
    expect(
      tester.getTopLeft(flag).dx - tester.getTopLeft(row).dx,
      PhoneCardPlayerRow.fullGaugeWidth,
    );
    final name = find.text('GM Carlsen, Magnus', findRichText: true);
    final rating = find.text(' 2830');
    expect(tester.getCenter(name).dy, tester.getCenter(rating).dy);
    expect(tester.getCenter(clock).dy, tester.getCenter(name).dy);
    expect(
      tester.getTopLeft(rating).dx,
      greaterThan(tester.getTopLeft(name).dx),
    );
    expect(tester.widget<AtomicCountdownText>(clock).isActive, isTrue);
    expect(find.text('02:07'), findsOneWidget);
    expect(find.byType(SvgPicture), findsNothing);
  });

  testWidgets('list previews skip parenthetical aliases in initials', (
    tester,
  ) async {
    final data = _game(name: 'Yang, Jingyun (ryan)', clocks: false);
    await _pump(tester, data, grid: true, width: 177, listPreview: true);
    expect(find.text('Yang, J.', findRichText: true), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Yang, Jingyun \(ryan\)')),
      findsOneWidget,
    );
  });

  testWidgets('grid shortens given names before dropping them', (tester) async {
    final data = _game(clocks: false);
    // Ahem and the browser test font have different advances. Verify the
    // order of the transitions as the tile actually narrows.
    await _pump(tester, data, grid: true, width: 320);
    expect(tester.getSize(row).height, PhoneCardPlayerRow.gridHeight);
    expect(tester.getSize(flag), const Size(16, 12));
    expect(
      tester.getTopLeft(flag).dx - tester.getTopLeft(row).dx,
      PhoneCardPlayerRow.gridGaugeWidth,
    );
    final full = find.text('GM Carlsen, Magnus', findRichText: true);
    final abbreviated = find.text('GM Carlsen, M.', findRichText: true);
    final surname = find.text('GM Carlsen', findRichText: true);
    expect(full, findsOneWidget);
    var width = 320.0;
    for (final target in [abbreviated, surname]) {
      while (target.evaluate().isEmpty && width > 92) {
        width -= 4;
        await _pump(tester, data, grid: true, width: width);
      }
      expect(target, findsOneWidget);
    }
    expect(find.text(' 2830'), findsOneWidget);
    expect(clock, findsNothing);
    await _pump(tester, data, grid: true, width: 140, gauge: false);
    expect(tester.getTopLeft(flag).dx, tester.getTopLeft(row).dx);
    expect(find.text(' 2830'), findsOneWidget);
  });

  testWidgets(
    'narrow pinned match preview keeps actual side and static hour clock',
    (tester) async {
      await _pump(
        tester,
        _game(match: true),
        grid: true,
        white: false,
        pinned: true,
        width: 130,
      );
      expect(
        tester
            .widget<MatchPlayColorMark>(find.byType(MatchPlayColorMark))
            .isWhite,
        isFalse,
      );
      expect(find.text('Ding Liren', findRichText: true), findsOneWidget);
      expect(flag, findsNothing);
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(tester.widget<AtomicCountdownText>(clock).isActive, isFalse);
      expect(find.text('01:00:01'), findsOneWidget);
      await _pump(
        tester,
        _game(match: true),
        grid: true,
        white: false,
        pinned: true,
        width: 222,
      );
      expect(tester.widget<BackfilledFederationFlag>(flag).federation, 'CHN');
      expect(find.text('GM Ding Liren', findRichText: true), findsOneWidget);
      await _pump(
        tester,
        _game(match: true, status: GameStatus.whiteWins, points: 1.25),
        grid: true,
        pinned: true,
        width: 124,
      );
      expect(find.text('1.25'), findsOneWidget);
      expect(find.text('Carlsen', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'finished games preserve awarded points and freeze the last clock',
    (tester) async {
      await _pump(
        tester,
        _game(status: GameStatus.whiteWins, points: 1.5),
        grid: true,
        width: 174,
        gauge: false,
      );
      expect(tester.widget<Text>(find.text('1½')).style!.color, kPrimaryColor);
      expect(
        tester.getTopLeft(find.text('1½')).dx,
        lessThan(tester.getTopLeft(flag).dx),
      );
      expect(tester.widget<AtomicCountdownText>(clock).isActive, isFalse);
      expect(find.text('02:10'), findsOneWidget);
      await _pump(tester, _game(status: GameStatus.whiteWins), white: false);
      expect(tester.widget<Text>(find.text('0')).style!.color, kRedColor);
      await _pump(
        tester,
        _game(status: GameStatus.blackWins, points: 1.25),
        locked: true,
      );
      expect(
        tester.widget<Text>(find.text('1.25')).style!.color,
        kWhiteColor70,
      );
      await _pump(tester, _game(status: GameStatus.draw));
      expect(tester.widget<Text>(find.text('½')).style!.color, kWhiteColor70);
    },
  );

  testWidgets('unstarted pairings omit clock, score and gauge spacer', (
    tester,
  ) async {
    await _pump(tester, _game(started: false, name: 'GM Gukesh D'));
    expect(clock, findsNothing);
    expect(tester.getTopLeft(flag).dx, tester.getTopLeft(row).dx);
    expect(find.text('GM Gukesh D', findRichText: true), findsOneWidget);
  });

  testWidgets(
    'compact pairing clock uses the same countdown with a cyan active side',
    (tester) async {
      final data = _game();
      expect(PhoneCardClock.hasClock(data, isWhite: true), isTrue);
      expect(PhoneCardClock.hasClock(data, isWhite: false), isTrue);
      expect(
        PhoneCardClock.hasClock(_game(started: false), isWhite: false),
        isFalse,
      );
      expect(
        PhoneCardClock.hasClock(_game(clocks: false), isWhite: true),
        isFalse,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dateTimeProvider.overrideWith(
              (ref) => Stream.value(_anchor.add(const Duration(seconds: 3))),
            ),
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: Center(
                child: PhoneCardClock(
                  data: data,
                  isWhite: true,
                  compactPairing: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(PhoneCardClock)).height, 22);
      expect(
        tester.widget<AtomicCountdownText>(clock).style.color,
        kPrimaryColor,
      );
      expect(tester.widget<AtomicCountdownText>(clock).style.fontSize, 11);
      expect(find.text('02:07'), findsOneWidget);
    },
  );
}
