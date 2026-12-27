import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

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
}
