import 'dart:io';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_board_games.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/utils/chessground_image_cache.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/phone_prep_host.dart';
import 'support/phone_screenshots.dart';
import 'support/phone_prep_games_sample.dart';

Future<void> _wait(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 430));
  await t.pump(const Duration(milliseconds: 270));
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder where) async {
  await t.tap(where);
  await _wait(t);
}

final _shots = Platform.environment['PHONE_SHOTS_DIR'];

Future<void> _capture(WidgetTester t, String label) async {
  if (_shots != null) await capturePhoneShot(t, _shots!, 'games-$label');
}

Finder _button(String label) => find.byWidgetPredicate(
  (w) =>
      w is PhoneEventButton && w.label == label ||
      w is PhoneGlassButton && w.label == label,
);

Future<ProviderContainer> _open(
  WidgetTester t, {
  Size size = const Size(390, 760),
  bool failInitialSource = false,
}) async {
  if (_shots != null) {
    await t.runAsync(
      () => ChessgroundImageCache.preloadPieceSet(
        const BoardSettingsNew().pieceSet,
      ),
    );
  }
  final c = await pumpPrepProfile(
    t,
    size: size,
    overrides: [
      boardSettingsProviderNew.overrideWith(PrepTestSettings.new),
      engineSettingsProviderNew.overrideWith(PrepTestEngine.new),
      playerWorkspaceGamesSourceProvider.overrideWith((ref, key) async {
        if (failInitialSource && key.path == 'sample/prep.pgn') {
          throw StateError('This source is unavailable. ' * 40);
        }
        return samplePrepGames(key.path);
      }),
    ],
  );
  final saved = find.textContaining('Downloaded games ·');
  await t.ensureVisible(saved);
  await _wait(t);
  await t.ensureVisible(saved);
  await _tap(t, saved);
  await _tap(t, find.text('Games'));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Phone Prep shows the real board, switches layout and changes accounts',
    (t) async {
      final c = await _open(t);
      expect(find.text('Norway Chess'), findsOneWidget);
      expect(find.byType(DesktopGameCard), findsWidgets);
      await _capture(t, 'grid');
      await _tap(t, find.text('Events'));
      if (_shots != null) await capturePhoneShot(t, _shots!, 'saved-events');
      await _tap(t, find.text('Games'));
      await _tap(t, find.text('Norway Chess'));
      await _capture(t, 'folded');
      await _tap(t, find.text('Norway Chess'));
      await _tap(t, find.byType(PhoneGameViewButton));
      expect(c.read(gamesListViewModeProvider), GamesListViewMode.chessBoard);
      await _capture(t, 'large');
      await _tap(t, find.byType(PhoneGameViewButton));
      expect(find.byType(PhoneLibraryGameCard), findsWidgets);
      await _capture(t, 'cards');
      await _tap(
        t,
        find.byKey(const ValueKey('player-source-sample/lichess.pgn')),
      );
      expect(find.text('96 games'), findsOneWidget);
      expect(find.text('Norway Chess'), findsNothing);
      await _capture(t, 'online');
      await _tap(t, find.text('Events'));
      expect(find.text('No named tournaments'), findsOneWidget);
      if (_shots != null) await capturePhoneShot(t, _shots!, 'online-events');
      await _tap(t, find.text('About'));
      expect(find.text('96'), findsOneWidget);
      await _tap(
        t,
        find.byKey(const ValueKey('player-source-sample/chess.pgn')),
      );
      await _tap(t, find.text('Games'));
      expect(find.text('48 games'), findsOneWidget);
      await _capture(t, 'chesscom');
      await _tap(t, find.text('Events'));
      expect(find.text('No named tournaments'), findsOneWidget);
      if (_shots != null) await capturePhoneShot(t, _shots!, 'chesscom-events');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Local tournament opens only its own games, then clears', (
    t,
  ) async {
    await pumpPrepProfile(
      t,
      overrides: [
        boardSettingsProviderNew.overrideWith(PrepTestSettings.new),
        engineSettingsProviderNew.overrideWith(PrepTestEngine.new),
        playerWorkspaceGamesSourceProvider.overrideWith(
          (_, key) async => samplePrepGames(key.path, tournaments: true),
        ),
      ],
    );
    await _tap(
      t,
      find.byKey(const ValueKey('player-source-sample/lichess.pgn')),
    );
    await _tap(t, find.text('Events'));
    expect(find.text('Norway Chess'), findsOneWidget);
    await _tap(t, find.text('Norway Chess'));
    expect(find.byType(DesktopGameCard), findsNWidgets(2));
    expect(find.text('Grand Chess Tour'), findsNothing);
    await _tap(t, _button('Show all events'));
    expect(find.text('96 games'), findsOneWidget);
  });
  testWidgets('Scrolling keeps the source switch pinned above the games', (
    t,
  ) async {
    await _open(t);
    await t.drag(find.byType(DesktopGameCard).first, const Offset(0, -245));
    await _wait(t);
    expect(find.byKey(const ValueKey('source-strip')), findsOneWidget);
    expect(find.textContaining('FIDE ID'), findsNothing);
    await _capture(t, 'scrolled');
  });
  testWidgets('Floating search, filters and scoped game actions', (t) async {
    await _open(t);
    await _tap(t, _button('Search games'));
    await t.enterText(find.byType(EditableText), 'Caruana');
    await _wait(t);
    expect(find.text('Grand Chess Tour'), findsNothing);
    await _capture(t, 'search');
    await _tap(t, _button('Close search'));
    await _tap(t, _button('Filter games'));
    await _capture(t, 'filters');
    await _tap(t, find.text('B'));
    await _capture(t, 'filters-selected');
    await _tap(t, find.text('Apply'));
    expect(find.text('Grand Chess Tour'), findsNothing);
    await _capture(t, 'filtered');
    await _tap(t, _button('Clear filters'));
    expect(find.text('Grand Chess Tour'), findsOneWidget);
    await _tap(t, _button('Game list actions'));
    await _capture(t, 'menu');
    await _tap(t, find.text('Select games'));
    await _tap(t, find.byType(DesktopGameCard).first);
    expect(find.text('1 selected'), findsOneWidget);
    await _capture(t, 'selection');
    await _tap(t, _button('Done'));
    await t.longPress(find.byType(DesktopGameCard).first);
    await _wait(t);
    expect(find.text('Save to Library'), findsOneWidget);
    await _capture(t, 'actions');
    await _tap(t, find.text('Delete game'));
    expect(find.text('Delete 1 game?'), findsOneWidget);
    await _tap(t, find.text('Cancel'));
    expect(find.text('130 games'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Performance filters follow the downloaded games in both directions',
    (t) async {
      await _open(t);
      await _tap(t, find.text('About'));
      await _tap(t, find.text('Wins'));
      expect(find.text('49.2%'), findsOneWidget);
      await _tap(t, find.text('Games'));
      expect(find.text('130 games'), findsNothing);
      await _tap(t, _button('Clear filters'));
      expect(find.text('130 games'), findsOneWidget);
      await _tap(t, find.text('About'));
      expect(find.text('Wins'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Rating taps filter the active local account', (t) async {
    await _open(t);
    await _tap(
      t,
      find.byKey(const ValueKey('player-source-sample/lichess.pgn')),
    );
    await _tap(t, find.text('About'));
    await _tap(t, find.text('Classical').first);
    expect(find.text('No matching games'), findsOneWidget);
    await _tap(t, find.text('Classical').first);
    expect(find.text('96 games'), findsOneWidget);
  });
  testWidgets(
    'A narrow phone can search, clear and use filters after scrolling',
    (t) async {
      await _open(t, size: const Size(320, 568));
      await t.drag(find.byType(DesktopGameCard).first, const Offset(0, -195));
      await _wait(t);
      await _tap(t, _button('Filter games'));
      await _tap(t, find.text('B'));
      await _tap(t, find.text('Apply'));
      await _tap(t, _button('Search games'));
      await t.enterText(find.byType(EditableText), 'no_result');
      await _wait(t);
      expect(find.text('No matching games'), findsOneWidget);
      await _tap(t, find.text('Clear search and filters'));
      expect(find.text('130 games'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Sorting by White flattens event groups and keeps catalog order on the board',
    (t) async {
      final c = await _open(t);
      await _tap(t, _button('Game list actions'));
      await _tap(t, find.text('Sort games'));
      await _tap(t, find.text('White'));
      expect(find.text('Norway Chess'), findsNothing);
      await _tap(t, find.byType(DesktopGameCard).first);
      final tab = c.read(desktopTabsProvider).active!;
      final args = c.read(boardTabGameArgsByTabIdProvider)[tab.id]!;
      expect(args.whiteName, 'Anish Giri');
      await t.pump(const Duration(seconds: 16));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('A failed source can be replaced without leaving the Games tab', (
    t,
  ) async {
    await _open(t, size: const Size(320, 568), failInitialSource: true);
    expect(find.text('Could not open games'), findsOneWidget);
    await t.ensureVisible(find.text('Choose source'));
    await _tap(t, find.text('Choose source'));
    await _tap(t, find.textContaining('DrNykterstein').last);
    expect(find.text('96 games'), findsOneWidget);
    expect(find.text('Could not open games'), findsNothing);
    expect(find.byType(DesktopGameCard), findsWidgets);
    expect(t.takeException(), isNull);
  });
  testWidgets('Phone Prep opens a single tapped game on a compact display', (
    t,
  ) async {
    final c = await _open(t, size: const Size(320, 568));
    await _tap(t, find.text('Norway Chess'));
    await _tap(t, find.byType(DesktopGameCard).first);
    final tab = c.read(desktopTabsProvider).active!;
    expect(tab.kind, TabKind.board);
    final args = c.read(boardTabGameArgsByTabIdProvider)[tab.id]!;
    expect(args.gameListSelectedId, 'game-2');
    final source =
        args.databaseGamesContinuation!.argument! as LocalBoardGamesSource;
    expect(source.totalCount, 128);
    expect(source.catalog!.first.id, 'game-2');
    // Allow the debug frame performance window to close.
    await t.pump(const Duration(seconds: 16));
    expect(t.takeException(), isNull);
  });
}
