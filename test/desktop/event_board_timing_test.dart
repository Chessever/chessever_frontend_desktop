import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_board_timing.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  late ProviderContainer container;
  late EventBoardTiming timing;
  late String id;
  final signals = <WebBoardSignal>[];
  final location = parseEventLocation(Uri.parse('/events/test-open'))!;
  const start = WebBoardSignal.start;
  const ready = WebBoardSignal.ready;
  const cancel = WebBoardSignal.cancel;

  setUp(() {
    signals.clear();
    WebBoardSignal.debugSink = (signal) {
      signals.add(signal);
      return true;
    };
    container = ProviderContainer();
    id = openEventLocation(container, location);
    timing = container.read(eventBoardTimingProvider);
  });
  tearDown(() {
    container.dispose();
    WebBoardSignal.debugSink = null;
  });

  testWidgets('first visible board counts once after the completed frame', (
    tester,
  ) async {
    timing.start(id);
    expect(timing.isPending(id), isTrue);
    expect(timing.isPending('unrelated'), isFalse);
    timing.boardBuilt('unrelated');
    timing.cancel('unrelated');
    await tester.pump();
    expect(signals, [start]);
    timing.boardBuilt(id);
    // Normalization is a continuation of the same selection.
    openEventLocation(
      container,
      selectEventSection(location, EventSection.games),
    );
    timing.boardBuilt(id);
    expect(signals, [start]);
    await tester.pumpWidget(const SizedBox());
    expect(timing.isPending(id), isFalse);
    timing.boardBuilt(id);
    await tester.pump();
    expect(signals, [start, ready]);
  });

  testWidgets('returning to a tab never resumes its abandoned timing', (
    tester,
  ) async {
    final tabs = container.read(desktopTabsProvider.notifier);
    timing.start(id);
    timing.boardBuilt(id);
    tabs.showHome();
    timing.start(id);
    tabs.activate(id);
    timing.boardBuilt(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, cancel]);
  });

  testWidgets('same-tab navigation and cancellation discard late frames', (
    tester,
  ) async {
    timing.start(id);
    timing.boardBuilt(id);
    openEventLocation(
      container,
      selectEventSection(location, EventSection.about),
    );
    timing.boardBuilt(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, cancel]);
    openEventLocation(container, location);
    timing.start(id);
    timing.cancel(id);
    timing.boardBuilt(id);
    await tester.pump();
    expect(signals, [start, cancel, start, cancel]);
  });

  testWidgets('a queued frame cannot finish another tap using the same tab', (
    tester,
  ) async {
    timing.start(id);
    timing.boardBuilt(id);
    timing.start(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, cancel, start]);
    timing.boardBuilt(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, cancel, start, ready]);
  });

  testWidgets('hiding and restoring the browser abandons the pending frame', (
    tester,
  ) async {
    timing.start(id);
    timing.boardBuilt(id);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, cancel]);
  });

  testWidgets('only the initial details response counts before paint', (
    tester,
  ) async {
    timing.start(id);
    timing.detailsReady('another');
    timing.detailFailed('another', timedOut: true);
    timing.detailsReady(id);
    timing.detailsReady(id);
    timing.detailFailed(id, timedOut: false);
    timing.boardBuilt(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, WebBoardSignal.details, ready]);
  });

  testWidgets('detail failures end one attempt without a board sample', (
    tester,
  ) async {
    for (final timeout in [true, false]) {
      timing.start(id);
      timing.detailFailed(id, timedOut: timeout);
      timing.detailFailed(id, timedOut: timeout);
      timing.detailsReady(id);
      timing.boardBuilt(id);
      await tester.pumpWidget(const SizedBox());
    }
    expect(signals, [
      start,
      WebBoardSignal.detailTimeout,
      start,
      WebBoardSignal.detailError,
    ]);
  });

  testWidgets('an event without boards cannot be counted much later', (
    tester,
  ) async {
    timing.start(id);
    timing.detailsReady(id);
    await tester.pump(const Duration(minutes: 1));
    expect(timing.isPending(id), isFalse);
    timing.boardBuilt(id);
    await tester.pumpWidget(const SizedBox());
    expect(signals, [start, WebBoardSignal.details, cancel]);
  });

  testWidgets('native or disabled analytics never arms a timing', (
    tester,
  ) async {
    WebBoardSignal.debugSink = null;
    timing.start(id);
    expect(timing.isPending(id), isFalse);
    timing.boardBuilt(id);
    await tester.pump();
    expect(signals, isEmpty);
  });
}
