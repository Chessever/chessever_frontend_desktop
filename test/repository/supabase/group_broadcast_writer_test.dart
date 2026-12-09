import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GroupBroadcast writer attribution', () {
    GroupBroadcast fromWriter(Object? writer) => GroupBroadcast.fromJson({
      'id': 'event-1',
      'created_at': '2026-08-24T12:00:00.000Z',
      'name': 'Event',
      'search': const <String>[],
      'broadcast_writer': writer,
    });

    test('null, absent, legacy and invalid values stay Lichess-powered', () {
      for (final value in <Object?>[
        null,
        '',
        'lichess_data_hub',
        'future_writer',
      ]) {
        final broadcast = fromWriter(value);
        expect(broadcast.broadcastWriter, GroupBroadcast.lichessDataHubWriter);
        expect(broadcast.writerAttributionLabel, 'Powered by Lichess');
      }
    });
  });
}
