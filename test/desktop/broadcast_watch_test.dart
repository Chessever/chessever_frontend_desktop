import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/broadcast_watch_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_playback.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/responsive_helper.dart';

const _source = (scope: 'round', id: 'round-123');
const _path = '/watch/round/round-123/main-video';
const _secondPath = '/watch/round/round-123/second-video';

Map<String, Object?> _watchJson({
  BroadcastWatchSource source = _source,
  String? roundId,
  bool sessionMismatch = false,
}) => {
  'source': {'scope': source.scope, 'id': source.id},
  'roundId': roundId,
  'title': 'Open championship',
  'streams': [
    {
      'id': 'main-video',
      'label': 'Main commentary',
      'provider': 'youtube',
      'sourceId': 'abcdefghijk',
      'url': 'https://www.youtube.com/watch?v=abcdefghijk',
      'publication': {
        'title': 'Championship commentary',
        'sessionMismatch': sessionMismatch,
      },
    },
    {
      'id': 'second-video',
      'label': 'Web commentary',
      'provider': 'twitch',
      'sourceId': 'chess',
      'url': 'https://www.twitch.tv/chess',
      'platforms': ['web'],
    },
  ],
  'tours': [
    {
      'tour': {'id': 'event-4', 'slug': 'open-championship', 'name': 'Open'},
      'rounds': [
        {'id': 'round-123', 'name': 'Final', 'ongoing': true},
        {'id': 'round-124', 'name': 'Semi-final'},
      ],
    },
  ],
};

WatchBoardCard _board(String id, String white) {
  final game = GamesTourModel.fromGame(
    Games.fromJson({
      'id': id,
      'tour_id': 'event-4',
      'tour_slug': 'open-championship',
      'round_id': 'round-123',
      'round_slug': 'final',
      'status': '*',
      'fen': 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'players': [
        {'name': white},
        {'name': 'Black Player'},
      ],
    }),
  );
  return (game: game, card: GameCardData.fromGamesTourModel(game));
}

class _TestEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

void main() {
  test(
    'the existing Watch URL selects a stream inside the workspace',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final uri = Uri.parse('https://chessever.com$_path');
      expect(desktopAttachmentLocation(uri), (location: uri, website: false));
      expect(await openDesktopWebLocation(uri, container), isTrue);
      expect(
        container.read(desktopTabsProvider).active?.kind,
        TabKind.sitePage,
      );
      expect(container.read(desktopWebLocationProvider), _path);
      final restore = captureDesktopWebPage(container);
      expect(
        await openDesktopWebLocation(Uri.parse(_secondPath), container),
        isTrue,
      );
      expect(container.read(desktopWebLocationProvider), _secondPath);
      restore();
      expect(container.read(desktopWebLocationProvider), _path);
    },
  );

  test('Watch source URLs are limited to the public contract', () {
    for (final scope in ['group', 'tour', 'round']) {
      final path = '/watch/$scope/event_1/video-12';
      final location = parseBroadcastWatchPath(path)!;
      expect(broadcastWatchPath(location), path);
      expect(
        broadcastWatchEndpoint(
          Uri.parse('https://chessever.com/webapp/_broadcast'),
          location.source,
        ).path,
        '/webapp/_broadcast/api/broadcast/watch/$scope/event_1',
      );
    }
    expect(parseBroadcastWatchPath('/watch/channels/event/video'), isNull);
    expect(parseBroadcastWatchPath('/watch/round/../video'), isNull);
    expect(parseBroadcastWatchPath('/watch/round/event/abc%2fdef'), isNull);
    expect(parseBroadcastWatchPath('/watch/round/event/video/more'), isNull);
  });

  test('boards only bind to a round that the public catalog verifies', () {
    final watch = BroadcastWatchData.fromJson(_watchJson(), _source);
    expect(watch.boundRound?.id, 'round-123');
    expect(watch.boundRound?.tourId, 'event-4');
    expect(watch.eventPath, '/broadcast/open-championship/event-4');
    expect(
      watch.availableStreams(BroadcastVideoClientPlatform.desktop),
      hasLength(1),
    );
    expect(
      watch.availableStreams(BroadcastVideoClientPlatform.web),
      hasLength(2),
    );

    const group = (scope: 'group', id: 'event');
    expect(
      BroadcastWatchData.fromJson(_watchJson(source: group), group).boundRound,
      isNull,
    );
    expect(
      BroadcastWatchData.fromJson(
        _watchJson(source: group, roundId: 'round-124'),
        group,
      ).boundRound?.name,
      'Semi-final',
    );
    expect(
      BroadcastWatchData.fromJson(
        _watchJson(roundId: 'unverified-round'),
        _source,
      ).boundRound,
      isNull,
    );
    expect(
      () => BroadcastWatchData.fromJson(_watchJson(source: group), _source),
      throwsFormatException,
    );
  });

  testWidgets(
    'a public Watch URL mounts the player and its round without sign-in',
    (tester) async {
      final requested = <WatchBoardsRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineSettingsProviderNew.overrideWith(_TestEngineSettings.new),
            broadcastWatchProvider.overrideWith(
              (_, source) async => BroadcastWatchData.fromJson(
                _watchJson(source: source, sessionMismatch: true),
                source,
              ),
            ),
            watchBoardsProvider.overrideWith((_, request) async {
              requested.add(request);
              return (
                boards: [
                  _board('game0001', 'First player'),
                  _board('game0002', 'Second player'),
                ],
                hasNext: false,
              );
            }),
          ],
          child: MaterialApp(
            builder: (context, child) {
              ResponsiveHelper.init(context);
              return child!;
            },
            home: WebSignInPreviewGate(
              location: Uri.parse(_path),
              loadPreview:
                  () async => throw StateError('Unexpected sign-in preview'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SiteWatchPlayback), findsOneWidget);
      expect(find.byType(BroadcastVideoPanel), findsOneWidget);
      expect(find.text('Championship commentary'), findsOneWidget);
      expect(find.textContaining('This channel has moved on'), findsOneWidget);
      final first = tester
          .widgetList<DesktopGameCard>(find.byType(DesktopGameCard))
          .where((card) => card.layout == DesktopCardLayout.grid);
      expect(first.single.data.id, 'game0001');
      await tester.ensureVisible(find.text('Next board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next board'));
      await tester.pumpAndSettle();
      final grids = tester
          .widgetList<DesktopGameCard>(find.byType(DesktopGameCard))
          .where((card) => card.layout == DesktopCardLayout.grid);
      expect(grids.single.data.id, 'game0002');
      expect(requested, [(tourId: 'event-4', roundId: 'round-123', page: 0)]);
      expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsNothing);
    },
  );
}
