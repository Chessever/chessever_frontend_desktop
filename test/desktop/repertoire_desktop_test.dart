import 'package:chessever/desktop/panes/repertoire_pane.dart'
    show repertoireFocusRequestProvider;
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a saved state survives an encode and decode round trip', () {
    final state = RepertoireState(
      openings: [
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Najdorf',
          'moves': ['e4', 'c5'],
          'aggregate': false,
        })!,
      ],
      star: RepertoireStarChoice.quiet,
    );

    final decoded = RepertoireState.decode(state.encode());

    expect(decoded.openings, hasLength(1));
    expect(decoded.openings.single.id, state.openings.single.id);
    expect(decoded.openings.single.selection.hierarchyLabel, 'Najdorf');
    expect(decoded.star, RepertoireStarChoice.quiet);
  });

  test('alert parameters carry positions, keys and unindexed codes, as on '
      'the phone', () {
    final najdorf =
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Najdorf',
          'moves': ['e4', 'c5', 'Nf3', 'd6', 'd4'],
          'aggregate': false,
        })!;
    final italian =
        RepertoireOpening.fromJson({
          'eco': 'C50',
          'label': 'Italian',
          'moves': <String>[],
          'aggregate': true,
        })!;
    final match = repertoireMatchOf(openings: [najdorf, italian]);

    final params = repertoireAlertParameters(match, null);

    expect(params['p_on'], isTrue);
    // The whole family is its code; the named line its end position.
    expect(params['p_eco_codes'], ['C50']);
    expect(params['p_position_keys'], hasLength(1));
    expect(params['p_unindexed_eco_codes'], ['B90']);
    expect(params['p_pace'], 'all');
    expect(repertoireAlertParameters(null, null)['p_on'], isFalse);
  });

  test('repertoire_games arguments carry every match list and the day', () {
    final match = RepertoireMatch(
      positionKeys: ['abc'],
      ecoCodes: ['B90'],
      fallbackEcoCodes: ['B90', 'C50'],
    );

    final params = repertoireGamesRpcParams(
      match,
      from: DateTime.utc(2026, 12, 1),
      to: DateTime.utc(2026, 12, 3),
    );

    expect(params['p_position_keys'], ['abc']);
    expect(params['p_eco_codes'], ['B90']);
    expect(params['p_unindexed_eco_codes'], ['C50']);
    expect(params['p_day_from'], '2026-12-01');
    expect(params['p_day_to'], '2026-12-03');
  });

  test('the repertoire web address opens a Repertoire tab', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      await openDesktopWebLocation(Uri.parse('/app/repertoire'), container),
      isTrue,
    );
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.repertoire,
    );
    expect(container.read(desktopWebLocationProvider), '/app/repertoire');
    expect(desktopWebBasePath(TabKind.repertoire), '/app/repertoire');
  });

  test('a repertoire link can name one saved entry', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      await openDesktopWebLocation(
        Uri.parse('/app/repertoire?position=abc%2Fdef&eco=b90'),
        container,
      ),
      isTrue,
    );
    final request = container.read(repertoireFocusRequestProvider);
    expect(request?.positionKey, 'abc/def');
    expect(request?.ecoCode, 'b90');
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.repertoire,
    );
  });

  test('a plain repertoire link asks for no entry', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await openDesktopWebLocation(Uri.parse('/repertoire'), container);
    expect(container.read(repertoireFocusRequestProvider), isNull);
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.repertoire,
    );
  });
}
