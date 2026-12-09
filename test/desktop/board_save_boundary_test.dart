import 'dart:async';

import 'package:chessever/desktop/services/board_save_boundary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dismissed Library route holds boundary until actual update settles',
      () async {
    final boundary = BoardSaveBoundary();
    final route = Completer<String?>();
    final write = Completer<void>();
    final pending = <Future<void>>[];
    var completed = false;
    final first = boundary.tryRun(() async {
      expect(await waitForSaveDialogWrites(route.future, pending), isNull);
      completed = true;
    });
    // Registered after dialog opens, as the real dialog registers its actions.
    pending.add(write.future);
    route.complete(null);
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);
    expect(await boundary.tryRun(() async => fail('overlapping write')), isFalse);
    write.complete();
    expect(await first, isTrue);
    expect(completed, isTrue);
    expect(await boundary.tryRun(() async {}), isTrue);
  });

  test('picker cancellation and thrown failure both release the boundary',
      () async {
    final boundary = BoardSaveBoundary();
    expect(await boundary.tryRun(() async {}), isTrue); // Cancel before write.
    await expectLater(
      boundary.tryRun(() async => throw StateError('write failed')),
      throwsStateError,
    );
    expect(await boundary.tryRun(() async {}), isTrue);
  });
}
