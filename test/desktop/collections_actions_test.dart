import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_unsaved_work.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/board_share_dialog.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/collections_fakes.dart';

/// Hands the test a [WidgetRef], for the actions that take one.
Future<(WidgetRef, ProviderContainer)> _ref(
  WidgetTester tester, {
  required FakeCollectionsReader reader,
  FakeFavoriteEvents? favorites,
  Widget? child,
}) async {
  late WidgetRef captured;
  final container = ProviderContainer(
    overrides: [
      collectionsReaderProvider.overrideWithValue(reader),
      favoriteEventsProvider.overrideWith(
        () => favorites ?? FakeFavoriteEvents(),
      ),
      subscriptionProvider.overrideWith(
        (ref) => FakeSubscription(premiumSubscription),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              captured = ref;
              return child ?? const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (captured, container);
}

void main() {
  // A star is queued on disk until the server confirms it.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('starring a collection', () {
    testWidgets('a guest is asked to sign in and nothing is written', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final favorites = FakeFavoriteEvents();
      final (_, container) = await _ref(
        tester,
        reader: reader,
        favorites: favorites,
      );

      final outcome = await toggleCollectionStar(
        container,
        freeBook,
        hasPermanentAccount: () => false,
      );

      expect(outcome, CollectionStarOutcome.needsAccount);
      expect(favorites.toggled, isEmpty);
      expect(reader.stars, isEmpty);
    });

    testWidgets('an account writes the phone\'s favorite row and the count', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final favorites = FakeFavoriteEvents();
      final (_, container) = await _ref(
        tester,
        reader: reader,
        favorites: favorites,
      );

      final starred = await toggleCollectionStar(
        container,
        freeBook,
        hasPermanentAccount: () => true,
      );
      await tester.pump();

      expect(starred, CollectionStarOutcome.starred);
      expect(favorites.toggled, ['collection:my-60-memorable-games']);
      expect(reader.stars, [('my-60-memorable-games', true)]);
      expect(
        container.read(collectionStarredProvider('my-60-memorable-games')),
        isTrue,
      );
      expect(container.read(favoriteCollectionSlugsProvider), {
        'my-60-memorable-games',
      });
      expect(
        container.read(
          collectionEngagementCountsProvider('my-60-memorable-games'),
        )?['starCount'],
        38,
      );

      final unstarred = await toggleCollectionStar(
        container,
        freeBook,
        hasPermanentAccount: () => true,
      );
      await tester.pump();

      expect(unstarred, CollectionStarOutcome.unstarred);
      expect(reader.stars.last, ('my-60-memorable-games', false));
      expect(
        container.read(collectionStarredProvider('my-60-memorable-games')),
        isFalse,
      );
    });
  });

  group('confirming Premium after a purchase', () {
    testWidgets('re-reads fresh until the server opens the collection', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final (_, container) = await _ref(tester, reader: reader);
      var reads = 0;
      // The purchase reaches the server on the third look.
      final confirmed = () async {
        final future = confirmCollectionPremium(
          container,
          'zurich-1953',
          waits: const [Duration.zero, Duration.zero, Duration.zero],
        );
        return future;
      }();
      // Unlock it once two reads have gone by.
      container.listen(collectionDetailProvider('zurich-1953'), (_, next) {
        if (next.hasValue && ++reads == 2) reader.lockedSlugs = {};
      });

      expect(await tester.runAsync(() => confirmed), isTrue);
      expect(reader.detailReads.length, 3);
      expect(reader.freshReads, 3, reason: 'every look asks the server anew');
      expect(reader.isFreshAccess('zurich-1953'), isFalse);
      expect(container.read(collectionConfirmingProvider), isEmpty);
    });

    testWidgets('gives up after its waits when it stays locked', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final (_, container) = await _ref(tester, reader: reader);

      final confirmed = await tester.runAsync(
        () => confirmCollectionPremium(
          container,
          'zurich-1953',
          waits: const [Duration.zero, Duration.zero],
        ),
      );

      expect(confirmed, isFalse);
      expect(reader.detailReads.length, 2);
      expect(container.read(collectionConfirmingProvider), isEmpty);
    });

  });

  group('a collection game is read, not taken', () {
    const collectionArgs = BoardTabGameArgs(
      pgn: '1. e4 e5 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
      accessContext: collectionAccessContext,
    );
    const game = TournamentGameSummary(
      id: 'g1',
      name: 'A vs B',
      whitePlayer: 'A',
      blackPlayer: 'B',
      hasPgn: true,
    );

    test('its provenance is a free surface that marks the content', () {
      expect(collectionAccessContext.isCollectionContent, isTrue);
      expect(collectionArgs.sourceAccessContext.isCollectionContent, isTrue);
      expect(collectionArgs.admissionContext.isCollectionContent, isTrue);

      final decision = evaluateDesktopAccess(
        context: collectionArgs.admissionContext,
        subscription: freeSubscription,
        entitlement: const DesktopEntitlementSnapshot(accountId: 'a'),
      );
      expect(
        decision.isAllowed,
        isTrue,
        reason: 'the server already decided who may read it',
      );
      expect(
        const DesktopAccessContext(
          feature: DesktopFeature.broadcast,
          action: DesktopAction.openContent,
          origin: DesktopDiscoveryOrigin.broadcast,
        ).isCollectionContent,
        isFalse,
      );
    });

    test('the board rail refuses to copy or insert it, for everyone', () {
      for (final subscription in [freeSubscription, premiumSubscription]) {
        final container = ProviderContainer(
          overrides: [
            subscriptionProvider.overrideWith(
              (ref) => FakeSubscription(subscription),
            ),
          ],
        );
        addTearDown(container.dispose);

        for (final action in [DesktopAction.copy, DesktopAction.insertMove]) {
          expect(
            admitEventRailContentAction(
              container,
              activeArgs: collectionArgs,
              games: const [game],
              action: action,
              surface: 'test',
            ),
            isFalse,
            reason:
                '${action.name} with isSubscribed=${subscription.isSubscribed}',
          );
        }
      }
    });

    test('analysis on it is not offered for export when a guest signs up', () {
      BoardPaneSession edited(String id) => BoardPaneSession(
        game: ChessGame.fromPgn(id, '1. d4 d5 *'),
        pointer: const [],
        pgnHeaders: const {},
        flipped: false,
        loadedFrom: null,
        lastAppliedPgn: null,
        lastAppliedGameId: null,
        lastAppliedInitialFenKey: null,
        dirtySinceLoad: true,
        hasUnseenMoves: false,
        undoStack: const [],
      );
      final sessions = {'own': edited('own'), 'book': edited('book')};

      List<String> offered({Set<String> excluded = const {}}) => [
        for (final board in collectDesktopUnsavedBoards(
          retainedSessions: sessions,
          liveReaders: {'book': () => (seed: null, session: sessions['book']!)},
          titlesByTabId: const {'own': 'My analysis', 'book': 'Zurich 1953'},
          excludedTabIds: excluded,
        ))
          board.tabId,
      ];

      expect(offered(), unorderedEquals(['own', 'book']));
      expect(offered(excluded: {'book'}), ['own']);
    });

    test('the share dialog offers the image and the GIF, never the PGN', () {
      List<String> labels({required bool pgn}) => [
        for (final action in boardShareActionDescriptors(
          copyImage: () {},
          generateGif: () {},
          downloadImage: () {},
          copyPgn: pgn ? () {} : null,
        ))
          action.label,
      ];

      expect(labels(pgn: true), contains('Copy PGN'));
      expect(labels(pgn: false), isNot(contains('Copy PGN')));
      expect(labels(pgn: false), [
        'Copy Image',
        'Generate GIF',
        'Download PNG',
      ]);
    });
  });
}
