import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_picker_dialog.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';

const _carlsen = VersusSide.player(
  fideId: 1503014,
  name: 'Carlsen, Magnus',
  title: 'GM',
  rating: 2837,
  federation: 'NOR',
);
const _caruana = VersusSide.player(
  fideId: 2020009,
  name: 'Caruana, Fabiano',
  title: 'GM',
  rating: 2795,
  federation: 'USA',
);

/// Broadcast games between the two: Carlsen wins as White, a draw, and
/// Caruana wins as White. Records every page it is asked for.
class _Broadcasts extends Fake implements GameRepository {
  final requests = <List<int>?>[];

  @override
  Future<({List<Games> games, Map<String, String> lichessIds, int rawFetched})>
  getHeadToHeadGamesPage({
    List<int>? fideIds,
    List<String>? federations,
    required int limit,
    required int offset,
  }) async {
    requests.add(fideIds);
    Player p(VersusSide side) => Player(
      name: side.name,
      fideId: side.fideId!,
      title: 'GM',
      fed: side.federation!,
      rating: side.rating!,
      clock: 0,
      team: '',
    );
    Games game(String id, String status, {required bool carlsenWhite}) => Games(
      id: id,
      roundId: 'r',
      roundSlug: 'round-1',
      tourId: 't',
      tourSlug: 'norway-chess',
      status: status,
      lastMove: 'e2e4',
      players:
          carlsenWhite
              ? [p(_carlsen), p(_caruana)]
              : [p(_caruana), p(_carlsen)],
    );
    final games = [
      game('g1', '1-0', carlsenWhite: true),
      game('g2', '½-½', carlsenWhite: true),
      game('g3', '1-0', carlsenWhite: false),
    ];
    return (
      games: games,
      lichessIds: const <String, String>{},
      rawFetched: games.length,
    );
  }
}

class _NoEvalBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    final settings = BoardSettingsNew(
      showEvaluationBar: false,
      gamesListViewModeIndex: GamesListViewMode.gamesCard.index,
    );
    state = AsyncValue.data(settings);
    return settings;
  }
}

class _NoGaugeEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings(showEngineGauge: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _FakeGameStream extends GameStreamRepository {
  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      const Stream.empty();

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) =>
      const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => const Stream.empty();
}

/// The archive is unreachable, so the broadcasts carry the matchup.
GamebaseRepository _offlineArchive() {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest:
          (request, handler) =>
              handler.reject(DioException(requestOptions: request)),
    ),
  );
  return GamebaseRepository(dio, baseUrl: 'https://example.invalid');
}

Future<(_Broadcasts, ProviderContainer)> _pump(
  WidgetTester tester, {
  required bool premium,
  Size size = const Size(1440, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final broadcasts = _Broadcasts();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(SubscriptionState(isSubscribed: premium)),
        ),
        gameRepositoryProvider.overrideWithValue(broadcasts),
        gamebaseRepositoryProvider.overrideWithValue(_offlineArchive()),
        gameStreamRepositoryProvider.overrideWithValue(_FakeGameStream()),
        boardSettingsProviderNew.overrideWith(_NoEvalBoardSettings.new),
        engineSettingsProviderNew.overrideWith(_NoGaugeEngineSettings.new),
        playerPhotoProvider.overrideWith((ref, fideId) async => null),
        versusSideProvider((
          VersusKind.players,
          0,
        )).overrideWith((ref) => _carlsen),
        versusSideProvider((
          VersusKind.players,
          1,
        )).overrideWith((ref) => _caruana),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const Scaffold(
              body: DesktopHeadToHeadPane(tabId: 'head-to-head-1'),
            );
          },
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DesktopHeadToHeadPane)),
  );
  return (broadcasts, container);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  group('access', () {
    DesktopAccessDecision decide(DesktopAction action, {required bool web}) =>
        evaluateDesktopAccess(
          context: DesktopAccessContext(
            feature: DesktopFeature.headToHead,
            action: action,
            origin: DesktopDiscoveryOrigin.gamebase,
          ),
          subscription: SubscriptionState(),
          entitlement: DesktopEntitlementSnapshot.guest,
          isWebApp: web,
        );

    for (final web in [false, true]) {
      test('${web ? 'web' : 'native'}: picking is free, the score is '
          'Premium', () {
        expect(decide(DesktopAction.view, web: web).isAllowed, isTrue);
        final open = decide(DesktopAction.openContent, web: web);
        expect(open.outcome, DesktopAccess.premiumRequired);
        expect(open.reason, DesktopAccessReason.premiumHeadToHead);
        expect(
          decide(DesktopAction.previewNavigate, web: web).outcome,
          DesktopAccess.premiumRequired,
        );
      });
    }

    test('Premium opens it', () {
      expect(
        evaluateDesktopAccess(
          context: kHeadToHeadAccessContext,
          subscription: SubscriptionState(isSubscribed: true),
          entitlement: DesktopEntitlementSnapshot.guest,
        ).isAllowed,
        isTrue,
      );
    });
  });

  test('web routes do not open the hidden tab', () {
    // Head to Head is hidden for now; its routes are commented out.
    expect(desktopWebListKind(Uri.parse('/app/head-to-head')), isNull);
    expect(desktopWebListKind(Uri.parse('/head-to-head')), isNull);
    expect(TabKind.headToHead.defaultTitle, 'Head to Head');
  });

  testWidgets('Premium: the score and every game of the matchup', (
    tester,
  ) async {
    final (broadcasts, _) = await _pump(tester, premium: true);
    expect(tester.takeException(), isNull);
    expect(broadcasts.requests, [
      [1503014, 2020009],
    ]);
    // One win each and a draw: 1.5 – 1.5, from Carlsen's side.
    final total = tester.widget<Text>(
      find.byKey(const ValueKey('versus_total')),
    );
    expect(total.textSpan!.toPlainText(), '1.5  –  1.5');
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(3));
    expect(find.text('3 games'), findsOneWidget);
    expect(find.byKey(const ValueKey('versus_unlock')), findsNothing);

    // Details splits the score by format and by colour, from side A.
    await tester.tap(find.byKey(const ValueKey('versus_details')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('As White'), findsOneWidget);
    expect(find.text('As Black'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('Premium: the search narrows the score with the list', (
    tester,
  ) async {
    final (_, container) = await _pump(tester, premium: true);
    container.read(versusQueryProvider.notifier).state = 'no such event';
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LiveDesktopGameCard), findsNothing);
    expect(find.text('No games match'), findsOneWidget);
    expect(find.text('0 of 3 games'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('versus_clear_narrowing')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LiveDesktopGameCard), findsNWidgets(3));
    await _settle(tester);
  });

  testWidgets('free: the sides show, nothing is read, Unlock is offered', (
    tester,
  ) async {
    final (broadcasts, _) = await _pump(tester, premium: false);
    expect(tester.takeException(), isNull);
    expect(find.text('Carlsen'), findsOneWidget);
    expect(find.text('Caruana'), findsOneWidget);
    expect(find.byKey(const ValueKey('versus_unlock')), findsOneWidget);
    expect(find.byKey(const ValueKey('versus_total')), findsNothing);
    expect(find.byType(LiveDesktopGameCard), findsNothing);
    expect(broadcasts.requests, isEmpty);
    await _settle(tester);
  });

  testWidgets('swap puts side B on the left', (tester) async {
    final (_, container) = await _pump(tester, premium: true);
    await tester.tap(find.byKey(const ValueKey('versus_swap')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      container.read(versusSideProvider((VersusKind.players, 0))),
      _caruana,
    );
    expect(
      container.read(versusSideProvider((VersusKind.players, 1))),
      _carlsen,
    );
    await _settle(tester);
  });

  for (final size in const [Size(1440, 900), Size(760, 900), Size(390, 844)]) {
    testWidgets('lays out without overflow at ${size.width.toInt()} px', (
      tester,
    ) async {
      await _pump(tester, premium: true, size: size);
      expect(tester.takeException(), isNull);
      await _settle(tester);
    });
  }

  testWidgets('the picker walks countries with the keyboard', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    VersusSide? picked;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () async {
                        picked = await showVersusSidePicker(
                          context,
                          kind: VersusKind.countries,
                          exclude: VersusSide.country('AFG'),
                        );
                      },
                      child: const Text('open'),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(EditableText), 'nor');
    await tester.pump(const Duration(milliseconds: 50));
    // "nor" matches Norway and North Macedonia (and the exact code NOR).
    final countries =
        versusCountries()
            .where(
              (c) =>
                  c.id != 'AFG' &&
                  (c.name.toLowerCase().contains('nor') || c.id == 'NOR'),
            )
            .toList();
    expect(countries.length, greaterThan(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
    expect(picked, countries[1]);
  });
}
