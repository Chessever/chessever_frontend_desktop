import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/panes/play_events_pane.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';

const _wasmFailure =
    "TypeError: Failed to execute 'compile' on 'WebAssembly': "
    'HTTP status code is not ok';

Future<void> _pumpAt(WidgetTester tester, Widget child, {double width = 375}) {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void main() {
  group('DesktopFriendlyState', () {
    testWidgets('draws title, message and wrapping actions on a phone', (
      tester,
    ) async {
      var retried = 0;
      var other = 0;
      await _pumpAt(
        tester,
        DesktopFriendlyState(
          icon: Icons.cloud_off_outlined,
          title: 'Nothing here yet',
          message: 'A calm explanation that wraps on a narrow phone screen.',
          primaryAction: DesktopFriendlyAction(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            onPress: () => retried++,
          ),
          secondaryAction: DesktopFriendlyAction(
            label: 'Browse events',
            icon: Icons.emoji_events_outlined,
            onPress: () => other++,
          ),
          tertiaryAction: DesktopFriendlyAction(
            label: 'Sign in to continue',
            icon: Icons.login_rounded,
            onPress: () {},
          ),
        ),
        width: 320,
      );

      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Retry'));
      await tester.tap(find.text('Browse events'));
      expect(retried, 1);
      expect(other, 1);

      // Side margins: nothing touches the screen edge.
      final title = tester.getRect(find.text('Nothing here yet'));
      expect(title.left, greaterThanOrEqualTo(16));
      expect(title.right, lessThanOrEqualTo(320 - 16));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('caps its width on a wide pane', (tester) async {
      await _pumpAt(
        tester,
        const DesktopFriendlyState(
          icon: Icons.info_outline,
          title: 'Title',
          message:
              'A long message that would otherwise run the full width of a '
              'very wide desktop pane and be hard to read in one line.',
        ),
        width: 1600,
      );
      final message = tester.getRect(find.textContaining('A long message'));
      expect(message.width, lessThanOrEqualTo(DesktopFriendlyState.maxWidth));
    });
  });

  group('Play Events in the browser', () {
    Future<void> pumpEvents(
      WidgetTester tester, {
      required bool visitor,
      bool web = true,
    }) async {
      await _pumpAt(
        tester,
        ProviderScope(
          overrides: [
            webVisitorProvider.overrideWithValue(visitor),
            playedTournamentEventsProvider.overrideWith(
              (ref) => Future<List<PlayedTournamentEvent>>.error(
                StateError(_wasmFailure),
              ),
            ),
          ],
          child: PlayEventsPane(web: web),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a visitor whose storage fails sees the empty invitation', (
      tester,
    ) async {
      await pumpEvents(tester, visitor: true);
      expect(find.text('No events played yet'), findsOneWidget);
      expect(find.textContaining('Start a game'), findsOneWidget);
      expect(find.textContaining('WebAssembly'), findsNothing);
      expect(find.textContaining('could not load'), findsNothing);
    });

    testWidgets('a signed-in reader gets friendly copy and Retry', (
      tester,
    ) async {
      await pumpEvents(tester, visitor: false);
      expect(find.byType(DesktopFriendlyState), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('WebAssembly'), findsNothing);
    });

    testWidgets('the desktop apps keep their message', (tester) async {
      await pumpEvents(tester, visitor: false, web: false);
      expect(find.textContaining('Events could not load'), findsOneWidget);
      expect(find.byType(DesktopFriendlyState), findsNothing);
    });
  });

  group('playerWorkspaceLoadErrorText', () {
    test('the browser never shows the exception', () {
      final text = playerWorkspaceLoadErrorText(
        StateError(_wasmFailure),
        web: true,
      );
      expect(text, contains("Your prep profiles couldn't be opened"));
      expect(text, isNot(contains('WebAssembly')));
      expect(text, isNot(contains('StateError')));
    });

    test('the desktop apps keep their message', () {
      expect(
        playerWorkspaceLoadErrorText(StateError('disk'), web: false),
        startsWith('Could not load Player workspace:'),
      );
    });
  });
}
