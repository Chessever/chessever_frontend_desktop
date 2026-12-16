import 'package:chessever/desktop/widgets/library/library_pinned_card.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  late List<String> calls;

  setUp(() {
    calls = [];
  });

  Widget shelf({
    bool permanent = false,
    bool folder = false,
    double width = 340,
  }) => WidgetsApp(
    color: const Color(0xff141416),
    pageRouteBuilder:
        <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
    home: FTheme(
      data: folder ? FThemes.zinc.light : FThemes.zinc.dark,
      child: Center(
        child: SizedBox(
          width: width,
          height: 96,
          child: LibraryPinnedCard(
            title:
                folder
                    ? 'Student files for the upcoming tournament'
                    : 'ChessEver',
            subtitle: folder ? '123 items' : 'Cloud database',
            icon: folder ? FIcons.folder : FIcons.globe,
            isFolder: folder,
            selected: false,
            onOpen: () => calls.add('open'),
            onUnpin: permanent ? null : () => calls.add('unpin'),
            onMore: permanent ? null : () => calls.add('more'),
            unpinTooltip: 'Unpin',
            moreTooltip: 'More',
          ),
        ),
      ),
    ),
  );

  Future<void> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.byType(LibraryPinnedCard)));
    await tester.pumpAndSettle();
  }

  testWidgets('a permanent shortcut opens and hides unavailable actions', (
    tester,
  ) async {
    await tester.pumpWidget(shelf(permanent: true));
    await hover(tester);
    expect(find.byIcon(FIcons.pinOff), findsNothing);
    expect(find.byIcon(FIcons.ellipsis), findsNothing);
    await tester.tap(find.byType(LibraryPinnedCard));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(calls, ['open']);
  });

  testWidgets('folder pin actions do not trigger the open handler', (
    tester,
  ) async {
    await tester.pumpWidget(shelf(folder: true, width: 210));
    expect(find.byIcon(FIcons.pinOff), findsNothing);
    await hover(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(FIcons.ellipsis));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(FIcons.pinOff));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(calls, ['more', 'unpin']);
  });

  testWidgets('Tab reveals shortcuts and keeps them reachable without hover', (
    tester,
  ) async {
    await tester.pumpWidget(shelf());
    await tester.pumpAndSettle();
    for (final expected in ['open', 'more', 'unpin']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls.last, expected);
    }
  });

  testWidgets('tap opens immediately and long press only opens the menu', (
    tester,
  ) async {
    await tester.pumpWidget(shelf());
    final target = find.byType(LibraryPinnedCard);
    await tester.tap(target);
    expect(calls, ['open']);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.longPress(target);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(calls, ['open', 'more']);
  });

  testWidgets('the menu key and Shift+F10 open the focused pin menu', (
    tester,
  ) async {
    await tester.pumpWidget(shelf());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(calls, ['more', 'more']);
  });
}
