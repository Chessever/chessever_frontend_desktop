import 'package:chessever/desktop/shell/desktop_shell.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Home and workspace editors retain the same elements across activation and final close',
    (tester) async {
      final tabs = DesktopTabsNotifier();
      addTearDown(tabs.dispose);
      final screenshot = GlobalKey();
      Future<void> render() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopWorkspaceStack(
              tabs: tabs.state.tabs,
              activeId: tabs.state.activeId,
              feedbackScreenshotKey: screenshot,
              contentBuilder:
                  (tab) => TextField(key: ValueKey('editor:${tab.id}')),
            ),
          ),
        ),
      );
      await render();
      final home = find.byKey(const ValueKey('editor:tournaments-default'));
      await tester.enterText(home, 'Home filter preserved');
      final homeElement = tester.element(home);
      final library = tabs.open(TabKind.library);
      await render();
      final editor = find.byKey(ValueKey('editor:$library'));
      await tester.enterText(editor, 'Unsaved workspace input');
      final workspaceElement = tester.element(editor);
      tabs.showHome();
      await render();
      expect(tester.element(home), same(homeElement));
      expect(find.text('Home filter preserved'), findsOneWidget);
      expect(find.text('Unsaved workspace input'), findsNothing);
      expect(
        find.byKey(ValueKey('editor:$library'), skipOffstage: false),
        findsOneWidget,
      );
      tabs.activate(library);
      await render();
      expect(tester.element(editor), same(workspaceElement));
      expect(find.text('Unsaved workspace input'), findsOneWidget);
      tabs.close(library);
      await render();
      expect(tester.element(home), same(homeElement));
      expect(find.text('Home filter preserved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  // A visit that starts on another page never builds Home's feed behind it:
  // Home builds the first time it is shown, then stays like every slot.
  testWidgets('Home builds only once it is shown', (tester) async {
    final tabs = DesktopTabsNotifier();
    addTearDown(tabs.dispose);
    final library = tabs.open(TabKind.library);
    var homeBuilds = 0;
    Future<void> render({bool arrivalPending = false}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopWorkspaceStack(
            tabs: tabs.state.tabs,
            activeId: tabs.state.activeId,
            arrivalPending: arrivalPending,
            feedbackScreenshotKey: GlobalKey(),
            contentBuilder: (tab) {
              if (tab.id == 'tournaments-default') homeBuilds++;
              return Text('page:${tab.id}');
            },
          ),
        ),
      ),
    );
    await render();
    expect(find.text('page:$library'), findsOneWidget);
    expect(
      find.text('page:tournaments-default', skipOffstage: false),
      findsNothing,
    );
    tabs.showHome();
    await render();
    expect(find.text('page:tournaments-default'), findsOneWidget);
    tabs.activate(library);
    await render();
    // Kept once built.
    expect(
      find.text('page:tournaments-default', skipOffstage: false),
      findsOneWidget,
    );
    expect(homeBuilds, greaterThan(0));
  });

  testWidgets('no page shows until the browser address is routed', (
    tester,
  ) async {
    final tabs = DesktopTabsNotifier();
    addTearDown(tabs.dispose);
    Future<void> render({required bool pending}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopWorkspaceStack(
            tabs: tabs.state.tabs,
            activeId: tabs.state.activeId,
            arrivalPending: pending,
            feedbackScreenshotKey: GlobalKey(),
            contentBuilder: (tab) => Text('page:${tab.id}'),
          ),
        ),
      ),
    );
    await render(pending: true);
    expect(
      find.text('page:tournaments-default', skipOffstage: false),
      findsNothing,
    );
    // The address routed to another page: Home is still never built.
    final events = tabs.open(TabKind.events);
    await render(pending: false);
    expect(find.text('page:$events'), findsOneWidget);
    expect(
      find.text('page:tournaments-default', skipOffstage: false),
      findsNothing,
    );
  });
}
