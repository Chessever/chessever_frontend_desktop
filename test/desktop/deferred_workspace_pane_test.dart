import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/deferred_workspace_pane.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';

void main() {
  testWidgets('loads only visible panes and shares an in-flight load', (
    tester,
  ) async {
    final download = Completer<void>();
    var requests = 0;
    var builtPanes = 0;
    final module = DeferredWorkspaceModule(() {
      requests++;
      return download.future;
    });

    Widget workspace(int active) => MaterialApp(
      home: PersistentIndexedStack(
        index: active,
        children: [
          const Text('Home'),
          for (final label in ['Library', 'Database'])
            DeferredWorkspacePane(
              key: ValueKey(label),
              label: label,
              module: module,
              builder: (_) {
                builtPanes++;
                return Text(label);
              },
            ),
        ],
      ),
    );

    await tester.pumpWidget(workspace(0));
    expect(requests, 0);
    expect(builtPanes, 0);

    await tester.pumpWidget(workspace(1));
    expect(requests, 1);
    expect(builtPanes, 0);

    await tester.pumpWidget(workspace(2));
    expect(requests, 1);
    download.complete();
    await tester.pumpAndSettle();
    expect(find.text('Database'), findsOneWidget);

    await tester.pumpWidget(workspace(1));
    expect(find.text('Library'), findsOneWidget);
    expect(requests, 1);
  });

  testWidgets('a failed load can be retried from the pane', (tester) async {
    var requests = 0;
    final module = DeferredWorkspaceModule(() async {
      if (++requests == 1) throw StateError('Offline');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeferredWorkspacePane(
            label: 'Players',
            module: module,
            builder: (_) => const Text('Players workspace'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load Players.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Players workspace'), findsOneWidget);
    expect(requests, 2);
  });
}
