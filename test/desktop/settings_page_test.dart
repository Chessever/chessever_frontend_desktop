// The redesigned Settings page keeps every preference where it was: each
// control calls the same notifier method (and so writes the same storage key)
// as the pages it replaced.
import 'package:chessever/desktop/panes/settings/settings_account_sections.dart';
import 'package:chessever/desktop/panes/settings_pane.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/keyboard_shortcuts_section.dart';
import 'package:chessever/desktop/widgets/settings/settings_primitives.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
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
