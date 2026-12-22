// The redesigned Settings page keeps every preference where it was: each
// control calls the same notifier method (and so writes the same storage key)
// as the pages it replaced.
import 'package:chessever/desktop/panes/board_settings_pane.dart';
import 'package:chessever/desktop/panes/settings/settings_account_sections.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/keyboard_shortcuts_section.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_page_test_support.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  SettingsPreviewState state = const SettingsPreviewState(),
  Widget page = const SettingsPane(),
  Widget Function(Widget child)? wrap,
}) async {
  tester.view.physicalSize = const Size(1000, 20000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: settingsPreviewOverrides(state),
  );
  addTearDown(container.dispose);
  Widget body = page;
  if (wrap != null) body = wrap(body);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.darkTheme, home: Scaffold(body: body)),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _row(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(SettingsRow));

Finder _inRow(String row, String text) =>
    find.descendant(of: _row(row).first, matching: find.text(text));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  // forui's press feedback runs a short timer after pointer down.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    settingsWrites.clear();
  });

  testWidgets('board look writes the board theme and piece set', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, find.byKey(const ValueKey('settings-theme-5')));
    await _tap(tester, find.byKey(const ValueKey('settings-pieces-3')));
    expect(settingsWrites, ['setBoardThemeIndex:5', 'setPieceSetIndex:3']);
  });

  testWidgets('games list keeps the stored index of each view', (tester) async {
    await _pump(tester);
    await _tap(tester, _inRow('Games list', 'Cards'));
    await _tap(tester, _inRow('Games list', 'List'));
    await _tap(tester, _inRow('Games list', 'Grid'));
    // GamesListViewMode: gamesCard 0, chessBoardGrid 1, chessBoard 2.
    expect(settingsWrites, [
      'setGamesListViewModeIndex:0',
      'setGamesListViewModeIndex:2',
      'setGamesListViewModeIndex:1',
    ]);
  });

  testWidgets('game card bars turn on both flags the cards read', (
    tester,
  ) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        engine: EngineSettings(showEngineGauge: false),
      ),
    );
    await _tap(tester, find.text('Evaluation bar on game cards'));
    expect(settingsWrites, [
      'toggleEvaluationBar:true',
      'toggleEngineGauge:true',
    ]);
    settingsWrites.clear();
    await _tap(tester, find.text('Evaluation bar on game cards'));
    expect(settingsWrites, ['toggleEvaluationBar:false']);
  });

  testWidgets('move buttons, sound and notation call their setters', (
    tester,
  ) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        board: BoardSettingsNew(notationInline: true),
      ),
    );
    await _tap(tester, find.text('Move buttons under the board'));
    await _tap(tester, _inRow('Sound set', 'Piano'));
    await _tap(tester, _inRow('Sound set', 'Play'));
    await _tap(tester, _inRow('Pieces in moves', 'Figurines'));
    await _tap(tester, _inRow('Move list layout', 'Columns'));
    await _tap(tester, find.text('Raw PGN mode'));
    await _tap(tester, find.text('Move sounds'));
    expect(settingsWrites, [
      'toggleMoveNavigation:true',
      'setSoundThemeIndex:2:preview',
      'setSoundThemeIndex:2:preview',
      'toggleFigurine:true',
      'toggleNotationInline:false',
      'toggleRawPgnMode:true',
      'toggleSound:false',
    ]);
  });

  testWidgets('analysis rows write the same keys as the board gear', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _tap(tester, _inRow('Lines', '4'));
    await _tap(tester, _inRow('Thinking time', '10s'));
    await _tap(tester, _inRow('Arrows at most', '2'));
    await _tap(tester, find.text('Toby bar'));
    expect(
      container.read(boardAnalysisPreferencesProvider).stockfishLineIndex,
      3,
    );
    final saved = await SharedPreferences.getInstance();
    expect(saved.getInt('desktop.analysis.stockfishLines.v1'), 3);
    expect(settingsWrites, [
      'setSearchTimeIndex:1',
      'setMaxArrowsOnBoard:1',
      'toggleTobyBar:false',
    ]);
  });

  testWidgets('pinned games and Botvinnik call their setters', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text('Favourite players'));
    await _tap(tester, find.text('Players from my country'));
    await _tap(tester, find.text('Show Botvinnik'));
    expect(settingsWrites, [
      'setFavoritePlayersAutoPin:false',
      'setCountrymenAutoPin:true',
      'botvinnik:false',
    ]);
  });

  testWidgets('the Board settings tab opens Settings at the Board section', (
    tester,
  ) async {
    await _pump(tester, page: const BoardSettingsPane());
    expect(find.byType(SettingsPane), findsOneWidget);
    expect(find.text('Board theme'), findsOneWidget);
  });

  testWidgets('global search keys pass through the shortcut filter', (
    tester,
  ) async {
    var searches = 0;
    await _pump(
      tester,
      wrap:
          (child) => Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.keyF, meta: true, shift: true):
                  _Search(),
              SingleActivator(
                    LogicalKeyboardKey.keyF,
                    control: true,
                    shift: true,
                  ):
                  _Search(),
            },
            child: Actions(
              actions: {
                _Search: CallbackAction<_Search>(
                  onInvoke: (_) {
                    searches++;
                    return null;
                  },
                ),
              },
              child: child,
            ),
          ),
    );
    final field = find.descendant(
      of: find.byType(KeyboardShortcutsSection),
      matching: find.byType(TextField),
    );
    await _tap(tester, field);
    await tester.enterText(field, 'undo');
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Flip board'), findsNothing);
    for (final modifier in [
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.controlLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }
    expect(searches, 2);
  });

  test('chord filter folds spellings of the same keys', () {
    String n(String s) => normalizeShortcutQuery(s);
    expect(n('cmd z'), n('⌘Z'));
    expect(n('Command+Shift+F'), n('⇧⌘F'));
    expect(n('shift cmd f'), n('⇧⌘F'));
    expect(n('ctrl+shift+f'), n('Ctrl + Shift + F'));
    expect(n('control s'), n('Ctrl + S'));
  });

  test('every shortcut action belongs to a named group', () {
    for (final action in BoardActionKey.values) {
      expect(
        shortcutGroupFor(action),
        isNot(ShortcutGroup.more),
        reason: '$action has no group on the Settings page',
      );
    }
  });

  test('Premium is managed where it is billed', () {
    expect(settingsBillingHome('stripe'), SettingsBillingHome.web);
    expect(settingsBillingHome('apple'), SettingsBillingHome.appStore);
    expect(settingsBillingHome('google'), SettingsBillingHome.googlePlay);
    expect(settingsBillingHome('revenuecat'), SettingsBillingHome.mobileApp);
    expect(settingsBillingHome(null), SettingsBillingHome.unknown);
  });

  testWidgets('a membership that could not be checked is never "Free"', (
    tester,
  ) async {
    await _pump(
      tester,
      state: SettingsPreviewState(
        subscription: SubscriptionState(error: 'offline'),
      ),
    );
    expect(find.text('Membership not checked'), findsOneWidget);
    expect(find.text('See plans'), findsNothing);
    expect(find.text('Free'), findsNothing);
  });

  testWidgets('a membership honoured offline shows only its date', (
    tester,
  ) async {
    await _pump(
      tester,
      state: SettingsPreviewState(
        account: SettingsPreviewAccount.premium,
        subscription: SubscriptionState(
          isSubscribed: true,
          expirationDate: DateTime(2027, 6, 24),
        ),
      ),
    );
    expect(find.text('Premium until Jun 24, 2027'), findsOneWidget);
    expect(find.textContaining('Manage'), findsNothing);
    expect(find.textContaining('Billed'), findsNothing);
  });

  testWidgets('without a backend, Premium says it cannot check', (
    tester,
  ) async {
    await _pump(tester, state: const SettingsPreviewState(backend: false));
    expect(find.text('Membership can’t be checked'), findsOneWidget);
    expect(find.text('Accounts are unavailable'), findsOneWidget);
    expect(find.text('See plans'), findsNothing);
    // Only the About links' entry; the Premium row is gone.
    expect(find.text('Gift Premium'), findsOneWidget);
    expect(_row('Gift Premium'), findsNothing);
  });

  testWidgets('card bars keep the Board bar as it was', (tester) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        engine: EngineSettings(showEngineGauge: false),
      ),
    );
    await _tap(tester, find.text('Evaluation bar on game cards'));
    final saved = await SharedPreferences.getInstance();
    // The Board bar followed the gauge (off); it is pinned off before the
    // gauge turns on for the cards.
    expect(saved.getBool('desktop.analysis.stockfishBar.v1'), isFalse);
  });

  testWidgets('opening at a section scrolls its heading into view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: settingsPreviewOverrides(const SettingsPreviewState()),
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: SettingsPane(initialSection: SettingsSectionId.shortcuts),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final heading = tester.getTopLeft(find.text('Keyboard shortcuts'));
    expect(heading.dy, inInclusiveRange(0, 120));
  });

  testWidgets('narrow panes show the jump control only once scrolled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: settingsPreviewOverrides(const SettingsPreviewState()),
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: SettingsPane()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool pillVisible() =>
        (tester.widget(
                      find.byWidgetPredicate(
                        (w) => w.runtimeType.toString() == '_JumpPill',
                      ),
                    )
                    as dynamic)
                .visible
            as bool;
    expect(pillVisible(), isFalse);
    await tester.drag(find.text('Board theme'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(pillVisible(), isTrue);
  });

  testWidgets('a phone docks the jump control and leaves shortcuts out', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: settingsPreviewOverrides(const SettingsPreviewState()),
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: CompactWebLayout(enabled: true, child: SettingsPane()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KeyboardShortcutsSection), findsNothing);

    // The control sits in its own band above the page, visible at rest.
    final pill = find.bySemanticsLabel(RegExp('^Jump to a section'));
    expect(pill, findsOneWidget);
    final band = tester.getRect(pill).bottom;
    expect(tester.getTopLeft(find.text('Board theme')).dy, greaterThan(band));

    // Its menu lists no Shortcuts entry, and Escape closes it.
    Finder menuItem(String label) => find.descendant(
      of: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_IndexItem',
      ),
      matching: find.text(label),
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(menuItem('Sound'), findsOneWidget);
    expect(menuItem('Shortcuts'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(menuItem('Sound'), findsNothing);
  });

  testWidgets('a claimed gift has no billing page to manage', (tester) async {
    await _pump(
      tester,
      state: SettingsPreviewState(
        account: SettingsPreviewAccount.premium,
        subscription: SubscriptionState(
          isSubscribed: true,
          expirationDate: DateTime(2027, 6, 24),
          willRenew: false,
          provider: 'stripe',
          billingInterval: 'year',
        ),
      ),
    );
    expect(find.text('ChessEver Premium'), findsOneWidget);
    expect(find.textContaining('chessever.com/account'), findsNothing);
    expect(find.text('Manage on chessever.com'), findsNothing);
  });

  testWidgets('one manage action per plan, none twice', (tester) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        account: SettingsPreviewAccount.premium,
      ),
    );
    expect(find.text('Manage on chessever.com'), findsOneWidget);
    expect(find.textContaining('Manage mobile'), findsNothing);
    expect(find.text('Sign out…'), findsOneWidget);
    expect(find.text('Delete account…'), findsOneWidget);
  });

  testWidgets('signed out, the account rows say what signing in brings', (
    tester,
  ) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        account: SettingsPreviewAccount.signedOut,
      ),
    );
    expect(find.text('Not signed in'), findsOneWidget);
    expect(find.text('See plans'), findsOneWidget);
    expect(find.text('Available when you sign in.'), findsOneWidget);
    expect(find.text('Delete account…'), findsNothing);
  });

  testWidgets('board settings that load keep their saved values', (
    tester,
  ) async {
    await _pump(
      tester,
      state: const SettingsPreviewState(
        board: BoardSettingsNew(
          useFigurine: true,
          notationInline: false,
          gamesListViewModeIndex: 2,
        ),
      ),
    );
    bool selected(String row, String choice) =>
        tester
            .widget<DesktopSelectorSegment>(
              find.ancestor(
                of: _inRow(row, choice).first,
                matching: find.byType(DesktopSelectorSegment),
              ),
            )
            .selected;

    expect(selected('Pieces in moves', 'Figurines'), isTrue);
    expect(selected('Move list layout', 'Columns'), isTrue);
    expect(selected('Games list', 'List'), isTrue);
  });
}

class _Search extends Intent {
  const _Search();
}
