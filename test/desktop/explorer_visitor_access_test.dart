// Signed-out browser visitors read the free Explorer (statistics and the
// position's games up to move 10) instead of a sign-in wall; past move 10 the
// Premium notice is top-aligned with its action in view; at phone width the
// standalone Explorer is one column instead of the 880 px three-pane split.
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_explorer_access.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/panes/opening_explorer_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_opening_explorer.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/screens/gamebase/providers/explorer_eval_provider.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// A signed-out visitor: no subscription, no account.
List<Override> _visitorOverrides() => [
  webVisitorProvider.overrideWithValue(true),
  subscriptionProvider.overrideWith(
    (ref) => SubscriptionNotifier.stub(SubscriptionState()),
  ),
  desktopEntitlementProvider.overrideWithValue(
    DesktopEntitlementSnapshot.guest,
  ),
];

/// The explorer notifier exactly as the shell and Board build it.
Override _shellExplorer() => gamebaseExplorerProvider.overrideWith(
  (ref) => GamebaseExplorerNotifier(
    ref,
    accessCheck:
        (state, advance) =>
            desktopExplorerFetchAllowed(ref.read, state, advance),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a visitor sees free Explorer statistics and position games, '
      'not a sign-in wall', (tester) async {
    final repository = _FakeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._visitorOverrides(),
          gamebaseRepositoryProvider.overrideWithValue(repository),
          _shellExplorer(),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: Column(
              children: [
                const SizedBox(
                  height: 300,
                  child: DesktopOpeningExplorer(onMove: _noop),
                ),
                const Expanded(
                  child: DesktopPositionGamesTable(
                    fen: _initialFen,
                    moves: <String>[],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DesktopOpeningExplorer)),
    );
    await container.read(gamebaseExplorerProvider.notifier).refresh();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.byType(WebAccountButton), findsNothing);
    expect(find.textContaining('Sign in to'), findsNothing);
    expect(repository.moveAggregateCalls, greaterThan(0));
    expect(repository.positionGameCalls, greaterThan(0));
    expect(container.read(gamebaseExplorerProvider).moveAggregates, isNotEmpty);
    expect(find.textContaining('Visitor'), findsWidgets);
  });

  testWidgets('past move 10 a visitor gets the Premium notice, top-aligned '
      'with its action in view on a phone', (tester) async {
    final repository = _FakeRepository();
    // 22 plies: beyond the free depth.
    const deepLine = <String>[
      'g1f3', 'g8f6', 'f3g1', 'f6g8', 'g1f3', 'g8f6', 'f3g1', 'f6g8', //
      'g1f3', 'g8f6', 'f3g1', 'f6g8', 'g1f3', 'g8f6', 'f3g1', 'f6g8', //
      'g1f3', 'g8f6', 'f3g1', 'f6g8', 'g1f3', 'g8f6',
    ];
    const deepFen =
        'rnbqkb1r/pppppppp/5n2/8/8/5N2/PPPPPPPP/RNBQKB1R w KQkq - 10 12';
    tester.view.physicalSize = const Size(390, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._visitorOverrides(),
          gamebaseRepositoryProvider.overrideWithValue(repository),
          _shellExplorer(),
        ],
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: DesktopPositionGamesTable(fen: deepFen, moves: deepLine),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.positionGameCalls, 0);
    expect(find.byType(ExplorerAccessNotice), findsOneWidget);
    final title = find.text('Explorer statistics past move 10 are Premium');
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(title).dy, lessThan(40));
    final button = find.text('See Premium');
    expect(button, findsOneWidget);
    expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(260));
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notice wraps its copy in full in a narrow panel', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _visitorOverrides(),
        child: const MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: SizedBox(
              width: 300,
              height: 400,
              child: ExplorerAccessNotice(
                decision: DesktopAccessDecision(
                  DesktopAccess.premiumRequired,
                  DesktopAccessReason.premiumExplorerDepth,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final texts = tester.widgetList<Text>(
      find.descendant(
        of: find.byType(ExplorerAccessNotice),
        matching: find.byType(Text),
      ),
    );
    for (final text in texts) {
      if (text.data == 'See Premium') continue;
      expect(text.maxLines, isNull, reason: '"${text.data}" must not clip');
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(find.text('See Premium').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('standalone Opening Explorer layout', () {
    Widget pane({required Size size, required bool compactWeb}) {
      return ProviderScope(
        overrides: [
          ..._visitorOverrides(),
          gamebaseRepositoryProvider.overrideWithValue(_FakeRepository()),
          _shellExplorer(),
          explorerEvalProvider.overrideWith((ref) => _NoEngineEval(ref)),
          boardSettingsProviderNew.overrideWith(_TestBoardSettings.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: CompactWebLayout(
              enabled: compactWeb,
              child: const OpeningExplorerPane(tabId: 'explorer-test'),
            ),
          ),
        ),
      );
    }

    testWidgets('phone width is one column: board, then Moves / Games', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        pane(size: const Size(390, 844), compactWeb: true),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ResizableSplitView), findsNothing);
      expect(
        find.byKey(const ValueKey('opening-explorer-compact-tabs')),
        findsOneWidget,
      );
      expect(find.byType(DesktopOpeningExplorer), findsOneWidget);
      expect(find.byType(DesktopPositionGamesTable), findsNothing);
      expect(find.byType(WebAccountButton), findsNothing);

      await tester.tap(find.text('Games'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopPositionGamesTable), findsOneWidget);
      expect(find.byType(DesktopOpeningExplorer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('desktop width keeps the three-pane split', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        pane(size: const Size(1400, 900), compactWeb: false),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.byType(ResizableSplitView), findsWidgets);
      expect(
        find.byKey(const ValueKey('opening-explorer-compact-tabs')),
        findsNothing,
      );
      expect(find.byType(DesktopOpeningExplorer), findsOneWidget);
      expect(find.byType(DesktopPositionGamesTable), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

void _noop(String _) {}

class _NoEngineEval extends ExplorerEvalNotifier {
  _NoEngineEval(super.ref);

  @override
  void setEngineEnabled({
    required bool enabled,
    required String fen,
    bool force = false,
  }) {}
}

class _TestBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew(useFigurine: false);
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _FakeRepository extends GamebaseRepository {
  _FakeRepository() : super(Dio(), baseUrl: 'http://localhost');

  int moveAggregateCalls = 0;
  int positionGameCalls = 0;

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async {
    moveAggregateCalls++;
    return GamebaseResponse(
      status: 'success',
      data: GamebaseData(
        moves: [
          MoveAggregate(
            uci: 'e2e4',
            white: 40,
            black: 25,
            draws: 35,
            total: 100,
            lastPlayed: DateTime(2025, 1, 1),
          ),
          MoveAggregate(
            uci: 'd2d4',
            white: 38,
            black: 24,
            draws: 30,
            total: 92,
            lastPlayed: DateTime(2025, 1, 2),
          ),
        ],
      ),
    );
  }

  @override
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 20,
    int notationPlies = 0,
  }) async {
    positionGameCalls++;
    return GamebaseSearchQueryResponse(
      status: 'success',
      data: [
        for (var i = 0; i < 5; i++)
          {
            'id': 'visitor-$i',
            'white': 'VisitorWhite$i',
            'black': 'VisitorBlack$i',
            'whiteElo': 2700,
            'blackElo': 2650,
            'result': '1-0',
            'date': '2025-02-0${i + 1}',
            'event': 'Visitor Test',
            'site': 'Test Site',
            'timeControl': 'BLITZ',
            'opening': 'King Pawn',
            'eco': 'B00',
            'continuation': const ['e2e4'],
          },
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        hasMoreValue: false,
      ),
    );
  }
}
