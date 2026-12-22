import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Sources authored for the analyze-only handoff; not executed in this task.
void main() {
  test('missing snapshots remain loading, never an invented empty dataset', () {
    final data = SignedOutEventsPresentationData(
      capturedAt: DateTime.utc(2026, 11, 9),
      forYouEvents: const AsyncValue<List<GroupEventCardModel>>.loading(),
    );
    expect(data.selectedCategory, GroupEventCategory.forYou);
    expect(data.snapshotFor('not-supplied').isLoading, isTrue);
    expect(data.viewMode.index, 1);
  });
}
