import 'package:chessever/desktop/widgets/library/library_new_menu.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  Future<List<String>> mount(
    WidgetTester tester, {
    bool compact = false,
    bool allowFolders = true,
  }) async {
    final calls = <String>[];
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
            padding: const EdgeInsets.all(16),
            child: LibraryNewMenu(
              compact: compact,
              onNewFolder: allowFolders ? () => calls.add('Folder') : null,
              onNewDatabase: () => calls.add('Database'),
              onPastePgn: () => calls.add('Paste PGN'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('each action closes the menu and dispatches once', (
    tester,
  ) async {
    final calls = await mount(tester);
    const actions = ['Database', 'Folder', 'Paste PGN'];
    for (final action in actions) {
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.text(action), findsNothing);
    }
    expect(calls, actions);
  });

  testWidgets('compact trigger keeps Paste PGN and omits unavailable actions', (
    tester,
  ) async {
    final calls = await mount(tester, compact: true, allowFolders: false);
    expect(find.text('New'), findsNothing);
    await tester.tap(find.byIcon(FIcons.plus));
    await tester.pumpAndSettle();
    expect(find.text('Folder'), findsNothing);
    expect(find.text('Database'), findsOneWidget);
    await tester.tap(find.text('Paste PGN'));
    await tester.pumpAndSettle();
    expect(calls, ['Paste PGN']);
  });

  testWidgets('keyboard can open, cancel and select a creation action', (
    tester,
  ) async {
    final calls = await mount(tester);
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    expect(find.text('Folder'), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    expect(find.text('Folder'), findsNothing);
    expect(calls, isEmpty);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    expect(calls, ['Folder']);
  });
}
