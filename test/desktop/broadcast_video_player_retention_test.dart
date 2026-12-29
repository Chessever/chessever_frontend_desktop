import 'package:chessever/desktop/widgets/broadcast_video_player_retention.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveBroadcastVideoPlayerRetention', () {
    test(
      'keeps a loaded player offstage when the Board tab is backgrounded',
      () {
        expect(
          resolveBroadcastVideoPlayerRetention(
            tabActive: false,
            windowVisible: true,
            hasPreservedPlayer: true,
            streamsResolved: true,
            languageReady: true,
            hasPlayableStream: true,
            userHidden: false,
          ),
          BroadcastVideoPlayerRetention.preserveOffstage,
        );
      },
    );

    test('keeps a loaded player offstage when the window is hidden', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: true,
          windowVisible: false,
          hasPreservedPlayer: true,
          streamsResolved: true,
          languageReady: true,
          hasPlayableStream: true,
          userHidden: false,
        ),
        BroadcastVideoPlayerRetention.preserveOffstage,
      );
    });

    test('does not park a player that was never loaded', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: false,
          windowVisible: true,
          hasPreservedPlayer: false,
          streamsResolved: true,
          languageReady: true,
          hasPlayableStream: true,
          userHidden: false,
        ),
        BroadcastVideoPlayerRetention.hide,
      );
    });

    test(
      'keeps showing a loaded player while the streams family is refetching',
      () {
        // Switching away from a later Board tab drops the autoDispose
        // listener. Coming back rebuilds the family at AsyncLoading; that
        // gap used to blank the webview and the broadcast restarted.
        expect(
          resolveBroadcastVideoPlayerRetention(
            tabActive: true,
            windowVisible: true,
            hasPreservedPlayer: true,
            streamsResolved: false,
            languageReady: true,
            hasPlayableStream: false,
            userHidden: false,
          ),
          BroadcastVideoPlayerRetention.show,
        );
      },
    );

    test('keeps showing a loaded player while language prefs are loading', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: true,
          windowVisible: true,
          hasPreservedPlayer: true,
          streamsResolved: true,
          languageReady: false,
          hasPlayableStream: false,
          userHidden: false,
        ),
        BroadcastVideoPlayerRetention.show,
      );
    });

    test('hides the player when the spectator collapsed it', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: true,
          windowVisible: true,
          hasPreservedPlayer: true,
          streamsResolved: true,
          languageReady: true,
          hasPlayableStream: true,
          userHidden: true,
        ),
        BroadcastVideoPlayerRetention.hide,
      );
    });

    test('hides when the scope has no playable stream', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: true,
          windowVisible: true,
          hasPreservedPlayer: true,
          streamsResolved: true,
          languageReady: true,
          hasPlayableStream: false,
          userHidden: false,
        ),
        BroadcastVideoPlayerRetention.hide,
      );
    });

    test('shows the player on a visible tab with a resolved stream', () {
      expect(
        resolveBroadcastVideoPlayerRetention(
          tabActive: true,
          windowVisible: true,
          hasPreservedPlayer: false,
          streamsResolved: true,
          languageReady: true,
          hasPlayableStream: true,
          userHidden: false,
        ),
        BroadcastVideoPlayerRetention.show,
      );
    });
  });

  group('shouldReloadBroadcastVideoEmbed', () {
    test('does not reload the same embed after a tab switch', () {
      const url =
          'https://chessever.com/embed/video/round/r1/twitch-chess?autoplay=1';
      expect(
        shouldReloadBroadcastVideoEmbed(loadedEmbedUrl: url, nextEmbedUrl: url),
        isFalse,
      );
    });

    test('reloads when the selected stream changes', () {
      expect(
        shouldReloadBroadcastVideoEmbed(
          loadedEmbedUrl:
              'https://chessever.com/embed/video/round/r1/a?autoplay=1',
          nextEmbedUrl:
              'https://chessever.com/embed/video/round/r1/b?autoplay=1',
        ),
        isTrue,
      );
    });

    test('loads after the stop-grace blanked the player', () {
      expect(
        shouldReloadBroadcastVideoEmbed(
          loadedEmbedUrl: null,
          nextEmbedUrl:
              'https://chessever.com/embed/video/round/r1/a?autoplay=1',
        ),
        isTrue,
      );
    });

    test(
      'does not reload when round changes but live broadcast stream identity matches',
      () {
        const liveStream = BroadcastVideoStreamIdentity(
          provider: 'kick',
          url: 'https://kick.com/gmhikaru',
          isAnalysis: false,
        );
        expect(
          shouldReloadBroadcastVideoEmbed(
            loadedEmbedUrl:
                'https://chessever.com/embed/video/round/r1/s1?autoplay=1',
            nextEmbedUrl:
                'https://chessever.com/embed/video/round/r2/s1?autoplay=1',
            loadedStreamIdentity: liveStream,
            nextStreamIdentity: liveStream,
          ),
          isFalse,
        );
      },
    );

    test(
      'reloads when switching to a different live stream URL or after frame failure',
      () {
        const streamA = BroadcastVideoStreamIdentity(
          provider: 'kick',
          url: 'https://kick.com/gmhikaru',
          isAnalysis: false,
        );
        const streamB = BroadcastVideoStreamIdentity(
          provider: 'twitch',
          url: 'https://twitch.tv/chess',
          isAnalysis: false,
        );
        expect(
          shouldReloadBroadcastVideoEmbed(
            loadedEmbedUrl:
                'https://chessever.com/embed/video/round/r1/s1?autoplay=1',
            nextEmbedUrl:
                'https://chessever.com/embed/video/round/r2/s2?autoplay=1',
            loadedStreamIdentity: streamA,
            nextStreamIdentity: streamB,
          ),
          isTrue,
        );
        expect(
          shouldReloadBroadcastVideoEmbed(
            loadedEmbedUrl:
                'https://chessever.com/embed/video/round/r1/s1?autoplay=1',
            nextEmbedUrl:
                'https://chessever.com/embed/video/round/r2/s1?autoplay=1',
            loadedStreamIdentity: streamA,
            nextStreamIdentity: streamA,
            frameFailed: true,
          ),
          isTrue,
        );
      },
    );
  });

  test('a stream has sound only while its player says it plays unmuted', () {
    // Twitch says "unmuted" while idle, and YouTube sends only what changed.
    final twitch = StreamSoundReader();
    expect(twitch.read({'playback': 'Idle', 'muted': false}), isNull);
    expect(
      twitch.read({'playback': 'Playing', 'muted': true}),
      StreamSound.muted,
    );
    expect(twitch.read({'playback': 'Buffering'}), StreamSound.muted);
    expect(twitch.read({'muted': false}), StreamSound.audible);
    expect(twitch.read({'playback': 'Ended'}), isNull);

    final youtube = StreamSoundReader();
    expect(youtube.read({'playerState': 1}), isNull);
    expect(youtube.read({'muted': false, 'volume': 100}), StreamSound.audible);
    expect(youtube.read({'volume': 0}), StreamSound.muted);
    youtube.nextStream();
    expect(youtube.read({'volume': 40}), isNull);
    expect(youtube.read({'playerState': 1}), StreamSound.audible);
    expect(youtube.read({'playerState': 2}), isNull);
  });

  test('the remembered volume never takes back what the viewer sets', () {
    final player = StreamVolumeMemory(60);
    expect(player.read(null), (restore: null, remember: null));
    expect(player.read(100), (restore: 60, remember: null));
    expect(player.read(100), (restore: 60, remember: null));
    expect(player.read(60), (restore: null, remember: 60));
    expect(player.read(20), (restore: null, remember: 20));
    expect(player.read(0), (restore: null, remember: null));
    // Also not back to the volume it started with.
    expect(player.read(100), (restore: null, remember: 100));

    // It has the volume already, or was never given one.
    for (final player in [StreamVolumeMemory(100), StreamVolumeMemory()]) {
      expect(player.read(100).restore, isNull);
      expect(player.read(20), (restore: null, remember: 20));
    }

    // One that ignores it is not asked for ever.
    final deaf = StreamVolumeMemory(60);
    expect(
      [for (var i = 0; i < 5; i++) deaf.read(100).restore],
      [60, 60, 60, null, null],
    );
  });

  test('hover borrows sound only from a playing audible stream', () {
    final reader = StreamSoundReader();
    StreamPreviewPlayback preview(Map<String, Object> report) =>
        StreamPreviewPlayback(
          BroadcastVideoProvider.youtube,
          reader.read(report),
          playing: reader.playing,
        );
    final unknown = preview({'playerState': 1});
    expect(unknown.audible, isFalse);
    final audible = preview({'muted': false, 'volume': 80});
    expect(audible.enter.map((c) => c['func']), ['mute', 'pauseVideo']);
    expect(audible.leave(restoreSound: true).map((c) => c['func']), [
      'unMute',
      'playVideo',
    ]);
    expect(audible.leave(restoreSound: false).map((c) => c['func']), [
      'playVideo',
    ]);
    for (final silent in [
      preview({'volume': 0}),
      preview({'volume': 80, 'muted': true}),
    ]) {
      expect(silent.audible, isFalse);
      expect(silent.leave(restoreSound: true).map((c) => c['func']), [
        'playVideo',
      ]);
    }
    final paused = preview({'playerState': 2, 'muted': false});
    expect(paused.enter, isEmpty);
    expect(paused.leave(restoreSound: true), isEmpty);
    final twitch = StreamPreviewPlayback(
      BroadcastVideoProvider.twitch,
      StreamSound.audible,
      playing: true,
    );
    expect(twitch.enter.single, twitchCommand(twitchSetMuted, true));
    expect(
      twitch.leave(restoreSound: true).single,
      twitchCommand(twitchSetMuted, false),
    );
  });

  test('a stream that starts with sound quiets the older one only', () {
    final quieted = <String>[];
    final streams = TabStreamSoundNotifier();
    streams.soundStarted('old', () => quieted.add('old'));
    streams.soundStarted('new', () => quieted.add('new'));
    expect(quieted, ['old']);

    streams.soundStopped('old');
    streams.soundStarted('new', () => quieted.add('new'));
    expect(quieted, ['old']);
  });
}
