import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/desktop/widgets/library/game_video_submission.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(
  ProviderContainer container, {
  required bool sendForReview,
  YoutubeVideoInfoReader? readInfo,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: FTheme(
        data: FThemes.zinc.dark,
        child: Scaffold(
          body: GameVideoSubmissionBody(
            gameKey: 'g1',
            sendForReview: sendForReview,
            gameId: 'g1',
            pgn: '1. e4 e5 *',
            readInfo: readInfo ?? (_) async => null,
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('adding a Twitch link puts it on the game on this device', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(_host(container, sendForReview: false));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'https://twitch.tv/SomeChannel',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Twitch: somechannel'), findsOneWidget);
    expect(
      find.textContaining('stays on this device only'),
      findsOneWidget,
    );

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final videos = container.read(localGameVideosProvider)['g1'];
    expect(videos, hasLength(1));
    expect(videos!.single.videoId, 'twitch-somechannel');
    expect(videos.single.authorName, 'somechannel');
    expect(videos.single.unsent, isFalse);
  });

  testWidgets('a YouTube link is credited to its channel', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _host(
        container,
        sendForReview: false,
        readInfo: (_) async => (title: 'My analysis', channel: 'My Channel'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('My analysis'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final videos = container.read(localGameVideosProvider)['g1'];
    expect(videos, hasLength(1));
    expect(videos!.single.videoId, 'dQw4w9WgXcQ');
    expect(videos.single.authorName, 'My Channel');
  });

  testWidgets('a non-video link is refused with a notice', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(_host(container, sendForReview: false));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'https://example.com/not-a-video',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(
      find.text('That is not a YouTube, Twitch or Kick link.'),
      findsOneWidget,
    );
    expect(container.read(localGameVideosProvider)['g1'], isNull);
  });

  testWidgets('private YouTube addition stays local and returns its stream id', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    String? poppedStreamId;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () async {
                        poppedStreamId = await Navigator.of(context).push<String>(
                          MaterialPageRoute<String>(
                            builder:
                                (_) => Scaffold(
                                  body: GameVideoSubmissionBody(
                                    gameKey: 'pgn:private-study',
                                    sendForReview: false,
                                    gameId: 'collection-game-1',
                                    pgn: '1. e4 c5 *',
                                    readInfo:
                                        (_) async => (
                                          title: 'Private prep review',
                                          channel: 'Coach',
                                        ),
                                  ),
                                ),
                          ),
                        );
                      },
                      child: const Text('Open'),
                    ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://youtu.be/dQw4w9WgXcQ',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('stays on this device only: nothing is sent'),
      findsOneWidget,
    );

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(poppedStreamId, 'local-dQw4w9WgXcQ');
    final videos = container.read(localGameVideosProvider)['pgn:private-study'];
    expect(videos, hasLength(1));
    expect(videos!.single.unsent, isFalse);
  });

  testWidgets('public YouTube addition marks unsent for review, Twitch stays local', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _host(
        container,
        sendForReview: true,
        readInfo:
            (_) async => (title: 'Round 5 recap', channel: 'Chess Channel'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'https://twitch.tv/SomeStreamer',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('on this device only'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).first,
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ChessEver reviews it too'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    final videos = container.read(localGameVideosProvider)['g1'];
    expect(videos, hasLength(1));
    expect(videos!.single.unsent, isTrue);
  });
}
