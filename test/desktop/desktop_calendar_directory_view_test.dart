import 'package:chessever/desktop/state/desktop_calendar_directory.dart';
import 'package:chessever/desktop/widgets/desktop_calendar_directory_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget harness(Widget child) {
    return MaterialApp(
      home: Scaffold(body: SizedBox(width: 1200, height: 760, child: child)),
    );
  }

  DesktopCalendarListing listing(
    String id, {
    DesktopCalendarSource source = DesktopCalendarSource.fide,
    DesktopCalendarStatus status = DesktopCalendarStatus.upcoming,
    int month = 8,
    int day = 15,
    int? endMonth,
    int? endDay,
  }) {
    return DesktopCalendarListing(
      id: id,
      title: id,
      source: source,
      status: status,
      isLiveNow: status == DesktopCalendarStatus.live,
      startDate: DateTime.utc(2026, month, day),
      endDate: DateTime.utc(2026, endMonth ?? month, endDay ?? day),
      countryCode: 'NOR',
      location: 'Oslo',
      timeControls: const ['Classical', 'Rapid'],
    );
  }

  testWidgets('focused live row keeps its identity across reorder', (
    tester,
  ) async {
    late StateSetter rebuild;
    final first = listing(
      'Focused A',
      source: DesktopCalendarSource.broadcast,
      status: DesktopCalendarStatus.ongoing,
    );
    final second = listing(
      'Other B',
      source: DesktopCalendarSource.broadcast,
      status: DesktopCalendarStatus.ongoing,
      day: 16,
    );
    var listings = [first, second];
    String? selectedId;
    final opened = <String>[];

    await tester.pumpWidget(
      harness(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return DesktopCalendarDirectoryBody(
              mode: DesktopCalendarMode.live,
              year: 2026,
              month: 8,
              listings: listings,
              selectedDay: null,
              selectedEventId: selectedId,
              now: DateTime.utc(2026, 8, 15),
              onSelectDay: (_) {},
              onSelectEvent: (event) {
                setState(() => selectedId = event.id);
              },
              onOpenEvent: (event) => opened.add(event.id),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Focused A'));
    await tester.pump(const Duration(milliseconds: 400));
    rebuild(() => listings = [second, first]);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(opened, ['Focused A']);
  });

  testWidgets('event row double-click selects and opens exactly once', (
    tester,
  ) async {
    var selectedCount = 0;
    var openedCount = 0;
    final doubleClickListing = listing('Double Click Open', day: 10);

    await tester.pumpWidget(
      harness(
        SizedBox(
          width: 760,
          height: 360,
          child: DesktopCalendarDirectoryBody(
            mode: DesktopCalendarMode.major,
            year: 2026,
            month: 8,
            listings: [doubleClickListing],
            selectedDay: null,
            selectedEventId: null,
            now: DateTime.utc(2026, 8, 4),
            onSelectDay: (_) {},
            onSelectEvent: (_) => selectedCount++,
            onOpenEvent: (_) => openedCount++,
          ),
        ),
      ),
    );

    final row = find.text('Double Click Open');
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 400));

    expect(selectedCount, 1);
    expect(openedCount, 1);
  });

  testWidgets('event row selects once and opens on Enter', (tester) async {
    var selections = 0;
    var opens = 0;
    await tester.pumpWidget(
      harness(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 560,
            child: DesktopCalendarEventRow(
              listing: listing('Keyboard event'),
              date: DateTime.utc(2026, 8, 15),
              selected: false,
              onSelect: () => selections++,
              onOpen: () => opens++,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Keyboard event'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selections, 1);
    expect(opens, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(selections, 2);
    expect(opens, 1);
  });
}
