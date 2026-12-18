import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';

/// Wave 3 of the visitor experience: the guest game allowance ends on a
/// feature preview, cloud save options say they take a free account, and
/// the gate call sites name their catalog entry instead of free text.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugVisitorGateNeedsAccount = true;
  });
  tearDown(() => debugVisitorGateNeedsAccount = null);

  void wide(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget host(ProviderContainer scope, Widget child) =>
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          home: FTheme(data: FThemes.zinc.dark, child: Scaffold(body: child)),
        ),
      );

  group('watch more games wall', () {
    testWidgets('explains the free account and opens the visitor sheet', (
      tester,
    ) async {
      wide(tester);
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      await tester.pumpWidget(host(scope, const WatchMoreGamesWall()));

      const gate = VisitorGateAction.watchMoreGames;
      expect(find.text(gate.title), findsOneWidget);
      expect(find.text(WatchMoreGamesWall.message), findsOneWidget);
      expect(WatchMoreGamesWall.message, contains('unlimited'));
      expect(find.text('Not now'), findsOneWidget);

      await tester.tap(find.text('Sign in free'));
      await tester.pumpAndSettle();
      // The wall's heading plus the sheet's.
      expect(find.text(gate.title), findsNWidgets(2));
      for (final bullet in gate.bullets) {
        expect(find.text(bullet), findsOneWidget);
      }
      await tester.tap(find.text('Not now').last);
      await tester.pumpAndSettle();
      expect(find.text(gate.title), findsOneWidget);
    });

    testWidgets('Not now leads back to Events', (tester) async {
      wide(tester);
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      await tester.pumpWidget(host(scope, const WatchMoreGamesWall()));

      await tester.tap(find.text('Not now'));
      await tester.pump(const Duration(seconds: 1));
      final tabs = scope.read(desktopTabsProvider);
      final active = tabs.tabs.where((t) => t.id == tabs.activeId).single;
      expect(active.kind, TabKind.events);
    });
  });

  testWidgets('the cloud option carries a Free account tag', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: LibrarySaveFreeAccountHint())),
    );
    expect(find.text(LibrarySaveFreeAccountHint.label), findsOneWidget);
    expect(
      find.bySemanticsLabel('Cloud folders need a free account'),
      findsOneWidget,
    );
  });

  test('gate call sites name a catalog entry, not free text', () {
    const files = [
      'lib/desktop/panes/countrymen_pane.dart',
      'lib/desktop/panes/tournaments_pane.dart',
      'lib/desktop/panes/board_pane.dart',
      'lib/desktop/widgets/engine_panel.dart',
      'lib/desktop/panes/desktop_smart_event_pane.dart',
      'lib/desktop/services/desktop_web_navigation.dart',
      'lib/desktop/widgets/broadcast_video_panel.dart',
      'lib/desktop/widgets/board_share_dialog.dart',
      'lib/desktop/widgets/library/library_folder_dialogs.dart',
      'lib/desktop/widgets/library/library_save_to_folder_dialog.dart',
      'lib/desktop/widgets/library/game_video_submission.dart',
      'lib/desktop/widgets/library/library_book_dialog.dart',
      'lib/desktop/services/desktop_player_favorite_actions.dart',
      'lib/desktop/widgets/desktop_event_favorite_button.dart',
      'lib/desktop/auth/web_game_view.dart',
    ];
    for (final path in files) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('requestWebAccount(')), reason: path);
      expect(source, isNot(contains('WebAccountButton(')), reason: path);
    }
    // The web visitor sheet carries the catalog copy for likes and the
    // Repertoire star; the native guest prompt keeps its own.
    expect(
      File('lib/desktop/services/desktop_like_actions.dart').readAsStringSync(),
      contains('VisitorGateAction.likeGame'),
    );
    expect(
      File(
        'lib/desktop/widgets/repertoire/repertoire_star_button.dart',
      ).readAsStringSync(),
      contains('VisitorGateAction.starRepertoire'),
    );
  });
}
