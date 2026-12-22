import 'dart:async';

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/group_event/providers/live_board_activity.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _Games implements GameRepository {
  int asked = 0;

  @override
  Future<LiveGameActivity> getLiveGameActivityByEvent({
    Duration? within,
    LiveTourDirectory? tours,
  }) {
    asked++;
    if (asked == 1) return Completer<LiveGameActivity>().future;
    return Future.value(
      LiveGameActivity(latestMoveByEvent: {'cup': DateTime.now()}),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a check that never answers does not stop the next one', () {
    fakeAsync((async) {
      final games = _Games();
      final boards = LiveBoardActivity();
      var done = false;
      boards.refresh(games).then((_) => done = true);
      async.elapse(kLiveBoardSweepTimeout + const Duration(seconds: 1));
      expect(done, isTrue);
      expect(boards.liveEventIds, isNull);
      boards.refresh(games);
      async.flushMicrotasks();
      expect(games.asked, 2);
      expect(boards.liveEventIds, contains('cup'));
    });
  });
}
