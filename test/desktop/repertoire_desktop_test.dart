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

  test('alert parameters read the match union of every opening', () {
    final match = repertoireMatchOf(
      openings: [
        RepertoireOpening.fromJson({
          'eco': 'B90',
          'label': 'Najdorf',
          'moves': ['e4', 'c5', 'Nf3', 'd6', 'd4'],
          'aggregate': false,
        })!,
        RepertoireOpening.fromJson({
          'eco': 'C50',
          'label': 'Italian',
          'moves': <String>[],
          'aggregate': true,
        })!,
      ],
    );

    final params = repertoireAlertParameters(match: match);

    expect(params['p_on'], isTrue);
    expect(params['p_eco_codes'], containsAll(['B90', 'C50']));
    expect(repertoireAlertParameters()['p_on'], isFalse);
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
}
