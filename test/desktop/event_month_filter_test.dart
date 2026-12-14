import 'package:chessever/desktop/events/event_month_filter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    required Size size,
    required ValueChanged<String?> onChanged,
    required bool past,
    String? initial,
    bool compact = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = initial;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 86, right: 12),
            child: StatefulBuilder(
              builder:
                  (context, setState) => EventMonthFilter(
                    compact: compact,
                    month: selected,
                    today: '2026-06-14',
                    past: past,
                    onChanged: (value) {
                      onChanged(value);
                      setState(() => selected = value);
                    },
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Past on a 320px phone offers the current or earlier months only',
    (tester) async {
      final changes = <String?>[];
      await mount(
        tester,
        size: const Size(320, 568),
        past: true,
        onChanged: changes.add,
      );
      expect(find.byIcon(FIcons.chevronDown), findsOneWidget);
      expect(find.text('All months'), findsNothing);
      await press(tester, find.text('Month'));
      expect(find.text('2026'), findsOneWidget);
      expect(tester.getRect(find.text('Jan')).left, greaterThan(0));
      expect(tester.getRect(find.text('Dec')).right, lessThan(320));
      await press(tester, find.byIcon(FIcons.chevronRight));
      expect(find.text('2026'), findsOneWidget);
      await press(tester, find.text('Jul'));
      expect(changes, isEmpty);
      await press(tester, find.text('Jun'));
      expect(changes, ['2026-06']);
      expect(find.text('All months'), findsNothing);
      expect(
        tester.getSize(find.byType(EventMonthFilter)).width,
        lessThanOrEqualTo(100),
      );
      await press(tester, find.text('Jun 2026'));
      await press(tester, find.byIcon(FIcons.chevronLeft));
      await press(tester, find.text('Dec'));
      expect(changes.last, '2025-12');
    },
  );

  testWidgets(
    'short landscape opens on the linked year and clears in one tap',
    (tester) async {
      final changes = <String?>[];
      await mount(
        tester,
        size: const Size(640, 280),
        initial: '2024-02',
        past: true,
        onChanged: changes.add,
      );
      await press(tester, find.text('Feb 2024'));
      expect(find.text('2024'), findsOneWidget);
      await press(tester, find.text('All months'));
      expect(changes, [null]);
      expect(find.text('Month'), findsOneWidget);
    },
  );

  testWidgets(
    'Upcoming allows this month and future years but excludes past months',
    (tester) async {
      final changes = <String?>[];
      await mount(
        tester,
        size: const Size(1100, 720),
        compact: false,
        past: false,
        onChanged: changes.add,
      );
      await press(tester, find.text('Month'));
      await press(tester, find.byIcon(FIcons.chevronLeft));
      expect(find.text('2026'), findsOneWidget);
      await press(tester, find.text('May'));
      expect(changes, isEmpty);
      await press(tester, find.text('Jun'));
      expect(changes, ['2026-06']);
      await press(tester, find.text('Jun 2026'));
      await press(tester, find.byIcon(FIcons.chevronRight));
      await press(tester, find.text('Jan'));
      expect(changes.last, '2027-01');
    },
  );

  testWidgets('large text and a tap outside preserve the active month', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final changes = <String?>[];
    await mount(
      tester,
      size: const Size(320, 568),
      initial: '2026-09',
      past: false,
      onChanged: changes.add,
    );
    await press(tester, find.text('Sep 2026'));
    expect(find.text('All months'), findsOneWidget);
    await tester.tapAt(const Offset(20, 24));
    await tester.pumpAndSettle();
    expect(find.text('All months'), findsNothing);
    expect(changes, isEmpty);
    expect(find.text('Sep 2026'), findsOneWidget);
  });
}
