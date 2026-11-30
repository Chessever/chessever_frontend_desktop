import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/providers/player_backfill_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/responsive_helper.dart';

const _side = 'GM Nihal Sarin & Etan IIfeld';

PlayerCard _card(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

final _game = GamesTourModel(
  gameId: 'probiz-1',
  whitePlayer: _card(_side),
  blackPlayer: _card('GM Luke McShane & Yuri Bedny'),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'round-1',
  tourId: 'y4zMp0Kj',
);

class _Tours implements TourRepository {
  @override
  Future<List<Tour>> getTourByGroupId(String id) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Games implements GameRepository {
  @override
  Future<Games> getGameWithPGN(String id) async => throw StateError('offline');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends EventPlayerGamesNotifier {
  @override
  Future<List<GamesTourModel>> build(EventPlayerGamesKey key) async => [_game];
}

/// This harness draws the plain card with a 9 px bottom overflow in the test
/// font, before and without this change. A pair card may carry exactly that
/// one and nothing else.
void _expectOnlyHarnessOverflow(Object? error) {
  if (error == null) return;
  expect('$error', contains('overflowed by 9.0 pixels on the bottom'));
}

void main() {
  /// The names the card asked the by-name backfill and ratings lookups for.
  final backfilled = <String>[];
  final rated = <String>[];
  setUp(() {
    backfilled.clear();
    rated.clear();
  });

  Future<ProviderContainer> pump(WidgetTester tester, {Object? pairs}) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        // The real lookups search by name: a pair string contains "Nihal
        // Sarin", so a hit would hand the side Sarin's FIDE id and ratings.
        backfilledStandingPlayerProvider.overrideWith((ref, player) async {
          backfilled.add(player.name);
          return player.copyWith(fideId: 25092340, title: 'GM');
        }),
        allRatingsProvider.overrideWith((ref, request) async {
          rated.add(request.playerName);
          return const AllRatingsResult(standard: 2700);
        }),
        eventPlayerGamesProvider.overrideWith(_History.new),
        tourRepositoryProvider.overrideWithValue(_Tours()),
        gameRepositoryProvider.overrideWithValue(_Games()),
        consultationPairsSourceProvider.overrideWithValue((_) async => pairs),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: PlayerScoreCardView(
                  player: const PlayerStandingModel(
                    name: _side,
                    countryCode: '',
                    score: 0,
                    scoreChange: 0,
                    matchScore: '1 / 1',
                  ),
                  tabContext: PlayerScoreCardTabContext(
                    hasEventContext: true,
                    profileDataSource: PlayerProfileDataSource.supabase,
                    gamesContext: [_game],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a pair card names each member and offers each profile', (
    tester,
  ) async {
    final container = await pump(
      tester,
      pairs: jsonDecode(
        File(
          'test/fixtures/consultation_pairs_y4zMp0Kj.json',
        ).readAsStringSync(),
      ),
    );
    _expectOnlyHarnessOverflow(tester.takeException());
    expect(
      find.byKey(const ValueKey('score-card-header-pair')),
      findsOneWidget,
    );
    final header = find.byKey(const ValueKey('score-card-header-pair'));
    for (final name in ['Nihal Sarin', 'Etan Ilfeld', 'GM']) {
      expect(
        find.descendant(of: header, matching: find.text(name)),
        findsOneWidget,
      );
    }
    expect(
      find.byKey(const ValueKey('score-card-pair-second-avatar')),
      findsOneWidget,
    );
    final labels =
        tester
            .widgetList<DesktopHeaderActionButton>(
              find.byType(DesktopHeaderActionButton),
            )
            .map((button) => button.label)
            .toList();
    expect(labels, containsAll(<String>['Sarin', 'Ilfeld']));
    expect(labels, containsAll(<String>['GM Nihal Sarin', 'Etan Ilfeld']));
    expect(labels, isNot(contains('Open profile')));
    expect(labels, isNot(contains('Open player profile')));
    // The pair string is never looked up as a player, so no member's FIDE id
    // or rating can attach itself to the side.
    expect(backfilled, isEmpty);
    expect(rated, isEmpty);
    expect(find.text('2700'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('score-card-member-profile-2803470')),
    );
    await tester.pump();
    final tabs = container.read(desktopTabsProvider);
    expect(tabs.active?.kind, TabKind.playerProfile);
    final args = container.read(playerProfileByTabIdProvider)[tabs.activeId]!;
    expect(args.fideId, 2803470);
    expect(args.playerName, 'Etan Ilfeld');
    // Opening a tab schedules its own persistence work; let it run out.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('without the tour key the card is the plain one', (tester) async {
    await pump(tester);
    _expectOnlyHarnessOverflow(tester.takeException());
    expect(find.byKey(const ValueKey('score-card-header-pair')), findsNothing);
    expect(find.text(_side), findsOneWidget);
    final labels =
        tester
            .widgetList<DesktopHeaderActionButton>(
              find.byType(DesktopHeaderActionButton),
            )
            .map((button) => button.label)
            .toList();
    expect(
      labels,
      containsAll(<String>['Open profile', 'Open player profile']),
    );
    // Without the key the card looks the side up as it always has.
    expect(backfilled, contains(_side));
    expect(rated, isNotEmpty);
  });
}
