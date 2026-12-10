import 'package:chessever/desktop/services/game_video_source.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/providers/game_video_sources_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VideoSource.parse', () {
    test('reads YouTube watch, short and live links', () {
      for (final url in [
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ',
        'https://www.youtube.com/live/dQw4w9WgXcQ',
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=42',
      ]) {
        final source = VideoSource.parse(url, strict: true);
        expect(source.platform, VideoPlatform.youtube, reason: url);
        expect(source.id, 'dQw4w9WgXcQ', reason: url);
      }
    });

    test('reads Twitch and Kick channels, lowercased', () {
      final twitch = VideoSource.parse(
        'https://www.twitch.tv/SomeChannel',
        strict: true,
      );
      expect(twitch.platform, VideoPlatform.twitch);
      expect(twitch.id, 'somechannel');
      expect(twitch.url.toString(), 'https://www.twitch.tv/somechannel');

      final kick = VideoSource.parse('https://kick.com/SomeChannel');
      expect(kick.platform, VideoPlatform.kick);
      expect(kick.id, 'somechannel');
    });

    test('rejects reserved paths, other hosts and http', () {
      for (final url in [
        'https://www.twitch.tv/directory',
        'https://kick.com/categories',
        'https://vimeo.com/12345',
        'http://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://www.youtube.com/watch?v=short',
      ]) {
        expect(
          () => VideoSource.parse(url, strict: true),
          throwsFormatException,
          reason: url,
        );
      }
    });
  });

  group('videoLinkIn', () {
    test('finds a bare link and a link inside share text', () {
      expect(
        videoLinkIn('youtu.be/dQw4w9WgXcQ')?.platform,
        VideoPlatform.youtube,
      );
      expect(
        videoLinkIn('Watch this game: twitch.tv/SomeChannelog')?.id,
        'somechannelog',
      );
      expect(
        videoLinkIn('see (https://kick.com/PlayerOne).')?.id,
        'playerone',
      );
    });

    test('does not take a lookalike host or plain words', () {
      expect(videoLinkIn('https://fakeyoutube.com/watch?v=dQw4w9WgXcQ'), isNull);
      expect(videoLinkIn('no link here'), isNull);
      expect(videoLinkIn(''), isNull);
    });
  });

  group('local video keys and lookup', () {
    const pgn =
        '[White "Carlsen, Magnus"]\n[Black "Nepomniachtchi, Ian"]\n\n'
        '1. e4 {a note} e5 (1... c5) 2. Nf3 Nc6 3. Bb5 a6 *';

    test('a private game key ignores notes and variations', () {
      final withNotes =
          '[White "Carlsen, Magnus"]\n[Black "Nepomniachtchi, Ian"]\n\n'
          '1. e4 e5 2. Nf3 {different note} Nc6 3. Bb5 a6 *';
      expect(privateGameVideoKey(pgn), privateGameVideoKey(withNotes));
      expect(privateGameVideoKey(pgn), startsWith('pgn:'));
    });

    test('public games keep their id, private games hash their moves', () {
      expect(
        desktopLocalGameVideoKey(sendsForReview: true, gameId: 'g1', pgn: pgn),
        'g1',
      );
      expect(
        desktopLocalGameVideoKey(sendsForReview: false, gameId: 'g1', pgn: pgn),
        privateGameVideoKey(pgn),
      );
      // No moves yet: the id is all there is.
      expect(
        desktopLocalGameVideoKey(
          sendsForReview: false,
          gameId: 'g1',
          pgn: '[White "A"]\n\n*',
        ),
        'g1',
      );
    });

    test('sends-for-review follows the phone rule per source', () {
      bool sends({
        bool collection = false,
        String gameId = 'g1',
        GameSource? source,
      }) => desktopGameVideoSendsForReview(
        isCollectionContent: collection,
        gameId: gameId,
        source: source,
      );
      expect(sends(collection: true), isTrue);
      expect(sends(collection: true, gameId: ''), isFalse);
      expect(sends(source: GameSource.supabase), isTrue);
      expect(sends(source: GameSource.supabase, gameId: ''), isFalse);
      expect(sends(source: GameSource.gamebase), isTrue);
      expect(sends(source: GameSource.twic, gameId: ''), isTrue);
      expect(sends(source: GameSource.savedAnalysis), isFalse);
      expect(sends(source: GameSource.boardEditor), isFalse);
      expect(sends(), isFalse);
    });

    test('remote lookup sends PGN only where the phone does', () {
      // Public, finished: id and PGN.
      expect(
        desktopGameVideoRemoteLookup(
          sendsForReview: true,
          gameId: 'g1',
          pgn: pgn,
          finished: true,
          source: GameSource.supabase,
        ),
        (gameId: 'g1', pgn: pgn),
      );
      // Public broadcast, still live: id only, never the live PGN.
      expect(
        desktopGameVideoRemoteLookup(
          sendsForReview: true,
          gameId: 'g1',
          pgn: pgn,
          finished: false,
          source: GameSource.supabase,
        ),
        (gameId: 'g1', pgn: null),
      );
      // Private: nothing leaves the device.
      expect(
        desktopGameVideoRemoteLookup(
          sendsForReview: false,
          gameId: 'g1',
          pgn: pgn,
          finished: true,
          source: GameSource.localAnalysis,
        ),
        (gameId: '', pgn: null),
      );
      // A saved copy of a ChessEver game asks by its public id only.
      expect(
        desktopGameVideoRemoteLookup(
          sendsForReview: false,
          gameId: '',
          pgn: pgn,
          finished: true,
          source: GameSource.savedAnalysis,
          sourceGameId: 'pub1',
        ),
        (gameId: 'pub1', pgn: null),
      );
    });
  });

  group('withLocalGameVideos', () {
    test('local additions come first and dedupe the remote copy', () {
      final local = LocalGameVideo(
        videoId: 'dQw4w9WgXcQ',
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        authorName: 'Mine',
        addedAt: DateTime.utc(2026),
      );
      final merged = withLocalGameVideos([
        {
          'id': 'remote-1',
          'url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          'label': 'Theirs',
        },
        {
          'id': 'remote-2',
          'url': 'https://www.youtube.com/watch?v=abcdefghijk',
          'label': 'Other',
        },
      ], [local]);

      expect(merged, hasLength(2));
      expect(merged.first['id'], 'local-dQw4w9WgXcQ');
      expect(merged.first['authorName'], 'Mine');
      expect(merged.last['id'], 'remote-2');
    });

    test('a local stream reads as an analysis stream for the panel', () {
      final local = LocalGameVideo(
        videoId: 'twitch-somechannel',
        url: 'https://www.twitch.tv/somechannel',
        authorName: 'somechannel',
        addedAt: DateTime.utc(2026),
      );
      final stream = local.toStream();
      expect(stream['provider'], 'twitch');
      expect(stream['kind'], 'analysis');
      expect(stream['sourceId'], 'twitch-somechannel');
      expect(isLocalGameVideoId(stream['id'] as String), isTrue);
    });
  });

  test('the attach offer needs an id or a PGN, nothing more', () {
    expect(gameVideoAddOffered((gameId: 'g1', pgn: null)), isTrue);
    expect(gameVideoAddOffered((gameId: '', pgn: '1. e4 *')), isTrue);
    expect(gameVideoAddOffered((gameId: '', pgn: null)), isFalse);
    expect(gameVideoAddOffered((gameId: '', pgn: '')), isFalse);
  });
}
