import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/collections_fakes.dart';

const _videoA = 'https://www.youtube.com/watch?v=aaaaaaaaaaa';
const _videoC = 'https://www.youtube.com/watch?v=ccccccccccc&start=90';
const CollectionVideoViewer _member = (accountId: 'reader', premium: true);

CollectionGameCard _card(int index, {String? videoUrl, bool pgn = true}) {
  final base = sampleCard(index);
  return CollectionGameCard(
    id: base.id,
    white: base.white,
    black: base.black,
    result: base.result,
    annotator: 'Sample Author',
    videoUrl: videoUrl,
    pgn: pgn ? base.pgn : null,
  );
}

/// g0 and g2 have a video, g1 has none.
final _cards = [
  _card(0, videoUrl: _videoA),
  _card(1),
  _card(2, videoUrl: _videoC),
];

CollectionGameVideos? _videos({
  Collection collection = premiumBook,
  CollectionVideoViewer viewer = _member,
  bool owned = false,
}) => CollectionGameVideos.of(
  _cards,
  gameIds: {'g0', 'g1', 'g2'},
  collection: collection,
  viewer: viewer,
  owned: owned,
);

class _Identity extends DesktopAccountIdentityNotifier {
  @override
  DesktopAccountIdentity build() =>
      const DesktopAccountIdentity(userId: 'reader');

  void supersede() =>
      state = const DesktopAccountIdentity(
        userId: 'reader',
        generation: 1,
        staleSession: true,
      );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('CollectionGameVideo.fromCard', () {
    test('reads the video the entitled response carries', () {
      final video = CollectionGameVideo.fromCard(_cards[2])!;
      expect(video.gameId, 'g2');
      expect(video.url, _videoC);
      expect(video.author, 'Sample Author');
      expect(video.toStream()['sourceId'], 'ccccccccccc');
      expect(isLocalGameVideoId(video.streamId), isFalse);
    });

    test('a game without one, a preview card and other hosts have none', () {
      expect(CollectionGameVideo.fromCard(_cards[1]), isNull);
      expect(
        CollectionGameVideo.fromCard(_card(0, videoUrl: _videoA, pgn: false)),
        isNull,
      );
      for (final url in [
        'https://vimeo.com/1',
        'http://youtu.be/aaaaaaaaaaa',
      ]) {
        expect(CollectionGameVideo.fromCard(_card(0, videoUrl: url)), isNull);
      }
    });
  });

  group('videoFor', () {
    test('each game reads its own video or none', () {
      final videos = _videos()!;
      expect(videos.videoFor('g0', _member)!.url, _videoA);
      expect(videos.videoFor('g1', _member), isNull);
      expect(videos.videoFor('g2', _member)!.url, _videoC);
      expect(videos.videoFor('other', _member), isNull);
      expect(videos.videoFor(null, _member), isNull);
      expect(
        videos.videoFor('g0', _member)!.streamId,
        isNot(videos.videoFor('g2', _member)!.streamId),
      );
    });

    test('sign-out, another account and Premium loss hide it', () {
      final videos = _videos()!;
      expect(videos.videoFor('g0', (accountId: null, premium: false)), isNull);
      expect(
        videos.videoFor('g0', (accountId: 'other', premium: true)),
        isNull,
      );
      expect(
        videos.videoFor('g0', (accountId: 'reader', premium: false)),
        isNull,
      );
    });

    test('a purchase survives Premium loss but not sign-out', () {
      final videos = _videos(owned: true)!;
      expect(
        videos.videoFor('g0', (accountId: 'reader', premium: false)),
        isNotNull,
      );
      expect(videos.videoFor('g0', (accountId: null, premium: false)), isNull);
    });

    test('a free collection plays for everyone', () {
      const guest = (accountId: null, premium: false);
      final videos = _videos(collection: freeBook, viewer: guest)!;
      expect(videos.videoFor('g0', guest), isNotNull);
      expect(videos.videoFor('g0', _member), isNotNull);
    });
  });

  test('a detached window keeps the videos and their rules', () {
    final args = BoardTabGameArgs(
      pgn: '1. e4 *',
      label: 'A vs B',
      whiteName: 'A',
      blackName: 'B',
      accessContext: collectionAccessContext,
      gameListSelectedId: 'g0',
      collectionVideos: _videos(),
    );
    final back =
        DesktopBoardWindowPayload.decode(
          DesktopBoardWindowPayload.fromArgs(args).encode(),
        ).args!.collectionVideos!;
    expect(back.byGameId, args.collectionVideos!.byGameId);
    expect(back.videoFor('g2', _member)!.url, _videoC);
    expect(back.videoFor('g1', _member), isNull);
    expect(back.videoFor('g0', (accountId: 'reader', premium: false)), isNull);
    expect(back.videoFor('g0', (accountId: null, premium: true)), isNull);
    expect(CollectionGameVideos.fromJson(null), isNull);
  });

  group('the live viewer', () {
    late FakeSubscription subscription;
    ProviderContainer container({
      DesktopWindowRole role = DesktopWindowRole.main,
    }) {
      subscription = FakeSubscription(premiumSubscription);
      final account = StateProvider<String?>((_) => 'reader');
      _account = account;
      final c = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith((_) => subscription),
          desktopEntitlementProvider.overrideWith(
            (ref) => DesktopEntitlementSnapshot(accountId: ref.watch(account)),
          ),
          desktopWindowRoleProvider.overrideWithValue(role),
          desktopAccountIdentityProvider.overrideWith(_Identity.new),
        ],
      );
      addTearDown(c.dispose);
      c.listen(collectionVideoViewerProvider, (_, _) {});
      return c;
    }

    test('follows Premium loss and sign-out', () {
      final c = container();
      expect(c.read(collectionVideoViewerProvider), _member);
      // A re-check keeps what is open; its answer decides.
      subscription.set(SubscriptionState(isLoading: true));
      expect(c.read(collectionVideoViewerProvider).premium, isTrue);
      subscription.set(SubscriptionState(error: 'offline'));
      expect(c.read(collectionVideoViewerProvider).premium, isTrue);
      subscription.set(freeSubscription);
      expect(c.read(collectionVideoViewerProvider), (
        accountId: 'reader',
        premium: false,
      ));
      c.read(_account.notifier).state = null;
      expect(c.read(collectionVideoViewerProvider).accountId, isNull);
    });

    test('a detached window stops when the main window signs out', () {
      final c = container(role: DesktopWindowRole.detached);
      expect(c.read(collectionVideoViewerProvider), _member);
      (c.read(desktopAccountIdentityProvider.notifier) as _Identity)
          .supersede();
      expect(c.read(collectionVideoViewerProvider), (
        accountId: null,
        premium: false,
      ));
    });

    test('losing Premium reads the games again, not from memory', () async {
      final reader = FakeCollectionsReader(lockedSlugs: const {});
      final sub = FakeSubscription(premiumSubscription);
      final c = ProviderContainer(
        overrides: [
          collectionsReaderProvider.overrideWithValue(reader),
          subscriptionProvider.overrideWith((_) => sub),
        ],
      );
      addTearDown(c.dispose);
      final games = collectionGamesProvider(premiumBook.slug);
      c.listen(games, (_, _) {});
      expect(await c.read(games.future), isNotEmpty);
      sub.set(SubscriptionState(isLoading: true));
      sub.set(premiumSubscription);
      await c.pump();
      expect(reader.gameReads, hasLength(1), reason: 'a renewal reads nothing');

      reader.lockedSlugs = {premiumBook.slug};
      sub.set(freeSubscription);
      await expectLater(
        c.read(games.future),
        throwsA(isA<CollectionsRequestException>()),
      );
      expect(reader.gameReads, hasLength(2));
    });
  });

  test('a collection game with a video is still never looked up', () {
    expect(collectionAccessContext.origin, DesktopDiscoveryOrigin.collection);
    expect(
      desktopGameVideoRemoteLookup(
        sendsForReview: desktopGameVideoSendsForReview(
          isCollectionContent: collectionAccessContext.isCollectionContent,
          gameId: 'g0',
          source: GameSource.savedAnalysis,
        ),
        gameId: 'g0',
        pgn: samplePgn(),
        finished: true,
        source: GameSource.savedAnalysis,
        sourceGameId: 'public-game',
        isCollectionContent: collectionAccessContext.isCollectionContent,
      ),
      (gameId: '', pgn: null),
    );
  });
}

late StateProvider<String?> _account;
