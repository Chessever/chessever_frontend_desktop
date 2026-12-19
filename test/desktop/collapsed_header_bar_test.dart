import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';

Widget _bar({required bool phone, bool artwork = true}) => CompactWebLayout(
  enabled: phone,
  child: MaterialApp(
    home: FTheme(
      data: FThemes.zinc.dark,
      child: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: CollapsedHeaderBar(
            title: 'e2e.collapsed.header@example.com',
            leading: artwork
                ? const SizedBox(key: ValueKey('avatar'), width: 28, height: 28)
                : null,
            navigation: const Text('Stats  Prep  Inbox'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a phone bar keeps the artwork and gives the tabs the room', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(phone: true));
    expect(find.byKey(const ValueKey('avatar')), findsOneWidget);
    expect(find.text('e2e.collapsed.header@example.com'), findsNothing);
  });

  testWidgets('a desktop bar keeps the name beside the artwork', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(phone: false));
    expect(find.byKey(const ValueKey('avatar')), findsOneWidget);
    expect(find.text('e2e.collapsed.header@example.com'), findsOneWidget);
  });

  testWidgets('a phone bar without artwork gives the tabs the whole row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(phone: true, artwork: false));
    // The phone's toolbar already names the page (Watch: "Chess Creato…").
    expect(find.text('e2e.collapsed.header@example.com'), findsNothing);
    expect(find.text('Stats  Prep  Inbox'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('collapsed-header-reveal')),
      findsOneWidget,
    );
  });

  testWidgets('a desktop bar without artwork keeps its name', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(phone: false, artwork: false));
    expect(find.text('e2e.collapsed.header@example.com'), findsOneWidget);
  });
}
