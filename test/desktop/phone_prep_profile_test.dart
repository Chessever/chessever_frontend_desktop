import 'dart:io';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/web_prep_access.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/player_profile_view.dart';
import 'package:chessever/desktop/widgets/library/local_tree_action_button.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'support/phone_prep_host.dart';
import 'support/phone_prep_games_sample.dart';
import 'support/phone_screenshots.dart';

Finder _button(String name) =>
    find
        .byWidgetPredicate(
          (w) =>
              w is PhoneEventButton && w.label == name ||
              w is DesktopTappable && w.semanticsLabel == name,
        )
        .first;
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 280));
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await _settle(t);
}

Future<void> _capture(WidgetTester t, String name) async {
  final dir = Platform.environment['PHONE_SHOTS_DIR'];
  if (dir != null) await capturePhoneShot(t, dir, name);
}

Future<void> _open(
  WidgetTester t, {
  Size size = const Size(390, 760),
  LinkedPrepSection? link,
  bool empty = false,
}) async {
  await pumpPrepProfile(
    t,
    localFiles: true,
    onBack: () => fail('A local profile should return to the list first'),
    size: size,
    link: link,
    empty: empty,
    overrides: [
      boardSettingsProviderNew.overrideWith(PrepTestSettings.new),
      playerPhotoProvider.overrideWith((_, _) async => null),
      engineSettingsProviderNew.overrideWith(PrepTestEngine.new),
      playerWorkspaceGamesSourceProvider.overrideWith(
        (ref, key) async => samplePrepGames(key.path),
      ),
    ],
  );
  await _settle(t);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('locked Games links do not mount or preview the game catalog', (
    t,
  ) async {
    var loads = 0;
    await pumpPrepProfile(
      t,
      onPublicLookup: () => loads++,
      link: LinkedPrepSection.games,
      overrides: [
        desktopAccessDecisionProvider(webPrepContentAccess).overrideWithValue(
          const DesktopAccessDecision(
            DesktopAccess.premiumRequired,
            DesktopAccessReason.premiumPrepareComputed,
          ),
        ),
        playerWorkspaceGamesSourceProvider.overrideWith((_, key) async {
          loads++;
          return samplePrepGames(key.path);
        }),
      ],
    );
    await _settle(t);
    expect(find.text('Unlock preparation with Premium'), findsOneWidget);
    await t.dragFrom(const Offset(290, 200), const Offset(-236, 0));
    await _settle(t);
    await _tap(t, find.text('Sources'));
    expect(find.text('Open profile'), findsOneWidget);
    expect(loads, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('About, Sources and its actions return to the right profile', (
    t,
  ) async {
    await _open(t);
    expect(find.byType(PlayerProfileView), findsOneWidget);
    expect(find.text('FIDE ID 1503014'), findsOneWidget);
    expect(find.text('Events'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Build Tree'), findsOneWidget);
    await _capture(t, 'about');
    await _tap(t, _button('Profile options'));
    await _capture(t, 'profile-options');
    await _tap(t, find.text('Sources').last);
    expect(find.text('Sources'), findsOneWidget);
    await _capture(t, 'sources');
    await _tap(t, _button('Options for @DrNykterstein'));
    await _capture(t, 'lichess-options');
    await t.tapAt(const Offset(40, 94));
    await _settle(t);
    await _tap(t, _button('Add source'));
    await _capture(t, 'source-choices');
    await _tap(t, find.text('Add Lichess account'));
    expect(find.text('Connect Lichess'), findsOneWidget);
    await _capture(t, 'connect');
    await _tap(t, find.text('Cancel'));
    await _tap(t, _button('Back'));
    expect(find.text('About'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Build Tree link, colour choice, source return and Back', (
    t,
  ) async {
    await _open(t, link: LinkedPrepSection.buildTree);
    expect(find.text('Opening trees'), findsOneWidget);
    expect(find.byType(LocalTreeActionButton), findsNWidgets(3));
    await _capture(t, 'trees');
    await _tap(t, find.text('vs White'));
    await _capture(t, 'white');
    await _tap(t, find.text('vs Black'));
    await _capture(t, 'black');
    await _tap(t, _button('Manage sources'));
    expect(find.text('Sources'), findsOneWidget);
    await _tap(t, _button('Back'));
    expect(find.text('Opening trees'), findsOneWidget);
    await _tap(t, _button('Back'));
    expect(find.text('Profiles'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'The edge stays with the browser and mid-page swipes follow adjacent tabs',
    (t) async {
      await _open(t);
      await t.dragFrom(const Offset(384, 320), const Offset(-229, 0));
      await _settle(t);
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
      await t.dragFrom(const Offset(300, 315), const Offset(-241, 0));
      await _settle(t);
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
      await _capture(t, 'games-public');
      await _tap(t, find.text('About'));
      await _tap(t, find.text('Win Rate'));
      await _tap(t, find.text('Games'));
      await _capture(t, 'games-public-wins');
      await _tap(t, find.text('About'));
      await _tap(t, find.text('Win Rate'));
      await _tap(t, find.text('Games'));
      await t.dragFrom(const Offset(306, 338), const Offset(-216, 0));
      await _settle(t);
      expect(find.text('Chess Masters'), findsOneWidget);
      expect(find.text('Opening trees'), findsNothing);
      await _capture(t, 'events');
      await t.dragFrom(const Offset(76, 235), const Offset(226, 0));
      await _settle(t);
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('no games prompts for sources and permits PGN entry', (t) async {
    await pumpPrepProfile(t, empty: true, accountOnly: true);
    await _settle(t);
    expect(find.text('No games yet'), findsOneWidget);
    await _capture(t, 'no-games');
    await _tap(t, find.text('Sources'));
    await _capture(t, 'no-sources');
    await _tap(t, _button('Import PGN'));
    expect(find.text('Import pasted PGN'), findsOneWidget);
    await _capture(t, 'pgn');
    await _tap(t, find.text('Cancel'));
    await _tap(t, _button('Back'));
    expect(find.text('No games yet'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('an account-only profile never queries a public namesake', (
    t,
  ) async {
    var loads = 0;
    await pumpPrepProfile(
      t,
      accountOnly: true,
      onPublicLookup: () => loads++,
      overrides: [
        boardSettingsProviderNew.overrideWith(PrepTestSettings.new),
        engineSettingsProviderNew.overrideWith(PrepTestEngine.new),
        playerWorkspaceGamesSourceProvider.overrideWith(
          (ref, key) async => samplePrepGames(key.path),
        ),
      ],
    );
    await _settle(t);
    expect(find.byType(PlayerProfileView), findsOneWidget);
    expect(find.text('Club opponent'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Games'), findsOneWidget);
    expect(find.text('Events'), findsNothing);
    expect(find.textContaining('FIDE ID'), findsNothing);
    expect(loads, 0);
    await _capture(t, 'account');
    await _tap(t, find.text('Games'));
    expect(find.text('96 games'), findsOneWidget);
    expect(loads, 0);
    await _capture(t, 'account-games');
  });
  testWidgets('Build Tree is an action and Back restores the profile', (
    t,
  ) async {
    await _open(t);
    await _tap(t, find.text('Build Tree'));
    expect(find.text('Opening trees'), findsOneWidget);
    await _tap(t, _button('Back'));
    expect(find.text('FIDE ID 1503014'), findsOneWidget);
    await _tap(t, _button('Back'));
    expect(find.text('Profiles'), findsOneWidget);
  });
  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('Tree, sources and account dialog fit $size', (t) async {
      await _open(t, size: size);
      if (size.height < 475) await _tap(t, _button('Profile options'));
      await _tap(t, find.text('Build Tree'));
      expect(find.text('Opening trees'), findsOneWidget);
      await _tap(t, _button('Manage sources'));
      await _tap(t, _button('Add source'));
      await _tap(t, find.text('Add Lichess account'));
      t.view.viewInsets = FakeViewPadding(bottom: size.height * .39);
      await _settle(t);
      expect(find.text('Connect Lichess'), findsOneWidget);
      t.view.resetViewInsets();
      await _settle(t);
      await t.ensureVisible(find.text('Cancel'));
      await _tap(t, find.text('Cancel'));
      expect(t.takeException(), isNull);
    });
  }
}
