import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

void main() {
  test('single-letter trailing names preserve Gukesh-style identities', () {
    expect(
      desktopCompactPlayerName('Tabatabaei, Mohammad Amin'),
      'Tabatabaei, M.',
    );
    // No comma and no single surname: shown as written, never turned around.
    expect(
      desktopCompactPlayerName('Leon Luke Mendonca'),
      'Leon Luke Mendonca',
    );
    expect(desktopCompactPlayerName('Gukesh D'), 'Gukesh, D.');
    expect(desktopCompactPlayerName('Praggnanandhaa R'), 'Praggnanandhaa, R.');
  });

  for (final phone in [false, true]) {
    testWidgets(
      'preview opens the board without opening either player (phone: $phone)',
      (tester) async {
        var opens = 0;
        bool? player;
        final card = DesktopGameCard(
          data: _data,
          layout: DesktopCardLayout.grid,
          onTap: () => opens++,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: _cardProviderOverrides(),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: phone ? 177 : 320,
                    height: phone ? 260 : 390,
                    child: GameCardPlayerActions(
                      open: (white) => player = white,
                      child: phone ? PhoneTournamentCards(child: card) : card,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final node = tester.getSemantics(
          find.bySemanticsLabel('Open game, Carlsen versus Ding'),
        );
        node.owner!.performAction(node.id, SemanticsAction.tap);
        expect(opens, 1);
        expect(player, isNull);
        await tester.tap(find.bySemanticsLabel(RegExp('Open Carlsen')).first);
        await tester.pump(const Duration(milliseconds: 250));
        expect(player, isTrue);
        expect(opens, 1);
      },
    );
  }

  testWidgets('Command-click opens a draggable game card in a background tab', (
    tester,
  ) async {
    var foregroundOpens = 0;
    final spawnedFocusValues = <bool>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: _cardProviderOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: DesktopGameCard(
              data: _data,
              layout: DesktopCardLayout.compact,
              onTap: () => foregroundOpens++,
              dragPayload: GameTabDragPayload(
                id: _data.id,
                label: _data.title,
                spawn: (_, {required focus}) async {
                  spawnedFocusValues.add(focus);
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(find.byType(DesktopGameCard));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

    expect(foregroundOpens, 0);
    expect(spawnedFocusValues, <bool>[false]);
  });

  testWidgets(
    'modifier click survives delayed tap resolution when double click is enabled',
    (tester) async {
      var selections = 0;
      var doubleClickOpens = 0;
      final spawnedFocusValues = <bool>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: _cardProviderOverrides(),
          child: MaterialApp(
            home: Scaffold(
              body: DesktopGameCard(
                data: _data,
                layout: DesktopCardLayout.compact,
                onTap: () => selections++,
                onDoubleTap: () => doubleClickOpens++,
                dragPayload: GameTabDragPayload(
                  id: _data.id,
                  label: _data.title,
                  spawn: (_, {required focus}) async {
                    spawnedFocusValues.add(focus);
                  },
                ),
              ),
            ),
          ),
        ),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tap(find.byType(DesktopGameCard));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump(const Duration(milliseconds: 400));

      expect(selections, 0);
      expect(doubleClickOpens, 0);
      expect(spawnedFocusValues, <bool>[false]);
    },
  );

  testWidgets('plain click keeps the existing foreground open behavior', (
    tester,
  ) async {
    var foregroundOpens = 0;
    final spawnedFocusValues = <bool>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: _cardProviderOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: DesktopGameCard(
              data: _data,
              layout: DesktopCardLayout.compact,
              onTap: () => foregroundOpens++,
              dragPayload: GameTabDragPayload(
                id: _data.id,
                label: _data.title,
                spawn: (_, {required focus}) async {
                  spawnedFocusValues.add(focus);
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(DesktopGameCard));

    expect(foregroundOpens, 1);
    expect(spawnedFocusValues, isEmpty);
  });

  testWidgets('single click selects while double click opens when configured', (
    tester,
  ) async {
    var selections = 0;
    var opens = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: _cardProviderOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: DesktopGameCard(
              data: _data,
              layout: DesktopCardLayout.compact,
              onTap: () => selections++,
              onDoubleTap: () => opens++,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(DesktopGameCard));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selections, 1);
    expect(opens, 0);

    await tester.tap(find.byType(DesktopGameCard));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(DesktopGameCard));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selections, 1);
    expect(opens, 1);
  });
}

List<Override> _cardProviderOverrides() {
  return [
    boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
    engineSettingsProviderNew.overrideWith(_TestEngineSettingsNotifier.new),
  ];
}

const _data = GameCardData(
  id: 'game-1',
  title: 'Carlsen vs Ding',
  whiteName: 'Carlsen',
  blackName: 'Ding',
  whiteFederation: '',
  blackFederation: '',
  whiteTitle: '',
  blackTitle: '',
  whiteRating: 0,
  blackRating: 0,
  fen: null,
  status: GameStatus.ongoing,
  hasStarted: false,
);

class _TestBoardSettingsNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew();
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _TestEngineSettingsNotifier extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings();
    state = const AsyncValue.data(settings);
    return settings;
  }
}
