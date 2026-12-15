import 'dart:io';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/models/player_stats.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/player_stats_provider.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/play_rating_chart.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FTheme, FThemes;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_prep_host.dart';
import 'support/phone_prep_sample.dart';
import 'support/phone_screenshots.dart';

const _sources = [
  PlayerStatsSource(
    kind: PlayerWorkspaceSource.chessever,
    label: 'ChessEver',
    path: 'otb.pgn',
    gameCount: 130,
    accent: kPrimaryColor,
    unclassifiedTimeControlCategory: 'classical',
  ),
  PlayerStatsSource(
    kind: PlayerWorkspaceSource.chesscom,
    label: '@player',
    description: '@player on Chess.com',
    path: 'online.pgn',
    gameCount: 130,
    preferredTimeControl: 'blitz',
    accent: kGreenColor,
  ),
];

Finder _action(String label) => find.byWidgetPredicate(
  (element) => element is DesktopTappable && element.semanticsLabel == label,
);

Future<void> _show(
  WidgetTester tester, {
  Size size = const Size(390, 760),
  List<PlayerStatsSource> sources = _sources,
  ValueChanged<PlayerOverviewFilterRequest>? onOpen,
  PlayerStatsSnapshot Function(PlayerStatsRequest request)? compute,
  VoidCallback? onManage,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerStatsProvider.overrideWith(
          (_, request) async => compute?.call(request) ?? phonePrepSample,
        ),
      ],
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Scaffold(
              backgroundColor: kBackgroundColor,
              body: CompactWebLayout(
                enabled: true,
                child: PlayerStatsDashboard(
                  sources: sources,
                  aliases: const ['Sample'],
                  onOverviewFilter: onOpen,
                  onDownloadGames: onManage,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  // The forui press indicator uses a delayed release.
  await tester.pump(const Duration(milliseconds: 220));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _capture(WidgetTester t, String name) async {
  final dest = Platform.environment['PHONE_SHOTS_DIR'];
  if (dest != null) await capturePhoneShot(t, dest, name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPhoneFonts);

  testWidgets('inside a profile the filters and sections keep the About tab', (
    t,
  ) async {
    await pumpPrepProfile(t);
    await t.pumpAndSettle();
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Games analyzed'), findsNothing);
    expect(find.text('Total Games'), findsOneWidget);
    expect(find.text('40.3%'), findsOneWidget);
    expect(find.text('47.7%'), findsOneWidget);
    expect(find.text('12.0%'), findsOneWidget);
    expect(find.text('2679'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('player-source-sample/prep.pgn')),
      findsNothing,
    );
    await _capture(t, 'profile');
    await t.pump(const Duration(milliseconds: 500));
    for (final (label, suffix) in const [
      ('Win Rate', 'wins'),
      ('Draw Rate', 'draws'),
      ('Loss Rate', 'losses'),
      ('As White', 'white'),
      ('As Black', 'black'),
    ]) {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      final count = switch (suffix) {
        'wins' => '1,210',
        'draws' => '1,430',
        'losses' => '360',
        _ => '1,500',
      };
      expect(find.text('40.3%').hitTestable(), findsOneWidget);
      expect(find.textContaining('$count games'), findsWidgets);
      await _capture(t, 'profile-$suffix');
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(find.textContaining('3,000 games'), findsOneWidget);
    }
    await t.drag(find.text('Total Games'), const Offset(0, -284));
    await t.pumpAndSettle();
    await _capture(t, 'profile-scrolled');
    final saved = find.textContaining('Downloaded games ·');
    await t.ensureVisible(saved);
    await t.pumpAndSettle();
    await t.ensureVisible(saved);
    await t.pumpAndSettle();
    await _capture(t, 'profile-download');
    await _tap(t, saved);
    expect(find.text('49.2%'), findsOneWidget);
    expect(find.text('Games analyzed'), findsOneWidget);
    await _capture(t, 'profile-saved');
    await t.ensureVisible(find.text('As Black'));
    await t.pumpAndSettle();
    await _capture(t, 'profile-colours');
    for (final (section, suffix) in const [
      ('Opening repertoire', 'openings'),
      ('Time controls', 'clocks'),
      ('Rating history · Classical', 'rating'),
      ('More statistics', 'details'),
    ]) {
      final heading = find.text(section);
      await _tap(t, heading);
      if (suffix == 'details' || suffix == 'rating') {
        await Scrollable.ensureVisible(
          t.element(find.byKey(ValueKey(section))),
          alignment: suffix == 'details' ? .05 : .76,
        );
      } else {
        await Scrollable.ensureVisible(
          t.element(find.byKey(ValueKey(section))),
          alignment: .2,
        );
      }
      await t.pumpAndSettle();
      await _capture(t, 'profile-$suffix');
      await _tap(t, heading);
    }
    await _tap(
      t,
      find.byKey(const ValueKey('player-source-sample/lichess.pgn')),
    );
    expect(find.textContaining('DrNykterstein'), findsWidgets);
    expect(find.text('96'), findsOneWidget);
    await _capture(t, 'profile-sources');
    await _tap(t, find.byKey(const ValueKey('player-source-sample/chess.pgn')));
    expect(find.text('48'), findsOneWidget);
    await _capture(t, 'profile-chesscom');
    await _tap(t, find.byKey(const ValueKey('player-source-profile:public')));
    expect(find.text('Total Games'), findsOneWidget);
    await _tap(t, saved);
    await _tap(t, find.text('Wins'));
    expect(find.text('49.2%').hitTestable(), findsOneWidget);
    await _capture(t, 'profile-local-wins');
    await _tap(t, _action('Clear statistics filters'));
    await _tap(t, _action('Filter statistics'));
    await _capture(t, 'profile-filter');
    await _tap(t, find.text('Last 6 months'));
    expect(find.text('6M'), findsOneWidget);
    expect(find.text('22'), findsOneWidget);
    await _capture(t, 'profile-window');
    await _tap(t, _action('Clear statistics filters'));
    expect(find.text('6M'), findsNothing);
    expect(find.text('Games analyzed'), findsOneWidget);
  });

  testWidgets('phone summary, collapsible details and exact game handoffs', (
    t,
  ) async {
    final opened = <PlayerOverviewFilterRequest>[];
    await _show(t, onOpen: opened.add);
    expect(find.text('Games analyzed'), findsOneWidget);
    expect(find.text('130'), findsOneWidget);
    expect(find.text('65.8%'), findsOneWidget);
    expect(find.text('49.2%'), findsOneWidget);
    expect(find.text('33.1%'), findsOneWidget);
    expect(find.text('17.7%'), findsOneWidget);
    expect(find.text('As White').hitTestable(), findsOneWidget);
    await _capture(t, 'about-colours');
    await _tap(t, find.text('Opening repertoire'));
    await _capture(t, 'about-openings');
    await _tap(t, find.text('B90'));
    expect(opened.single.facet, PlayerOverviewFilterFacet.eco);
    expect(opened.single.ecoCode, 'B90');
    expect(opened.single.sourcePath, 'otb.pgn');
    await _tap(t, find.text('Opening repertoire'));
    await _tap(t, find.text('Time controls'));
    await _capture(t, 'about-clocks');
    await _tap(t, find.text('Rapid'));
    expect(opened.last.facet, PlayerOverviewFilterFacet.timeControl);
    expect(opened.last.timeControlCategory, 'rapid');
    await _tap(t, find.text('Time controls'));
    await _tap(t, find.text('Rating history · Classical'));
    expect(find.byType(PlayRatingChart).hitTestable(), findsOneWidget);
    await _capture(t, 'about-rating');
    await _tap(t, find.text('Rating history · Classical'));
    await _tap(t, find.text('More statistics'));
    await _tap(t, find.text('Fabiano Caruana'));
    expect(opened.last.facet, PlayerOverviewFilterFacet.opponent);
    expect(opened.last.opponentName, 'Fabiano Caruana');
    await _tap(t, _action('Show games in 2025'));
    expect(opened.last.facet, PlayerOverviewFilterFacet.year);
    expect(opened.last.year, 2025);
    await t.ensureVisible(find.text('Moves per game'));
    await t.pumpAndSettle();
    await _capture(t, 'about-details');
  });

  testWidgets(
    'statistics criteria use the scoped provider and clear empty results',
    (t) async {
      final requests = <PlayerStatsRequest>[];
      await _show(
        t,
        compute: (request) {
          requests.add(request);
          return request.timeControlCategory == 'bullet'
              ? PlayerStatsSnapshot.empty
              : phonePrepSample;
        },
      );
      expect(requests.single.unclassifiedTimeControlCategory, 'classical');
      await _tap(t, find.text('Wins'));
      expect(requests.last.playerOutcome, PlayerStatsOutcomeFilter.win);
      await _tap(t, find.text('As Black'));
      expect(requests.last.playerColor, 'b');
      expect(find.text('As White').hitTestable(), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('player-source-online.pgn')));
      expect(requests.last.databasePath, 'online.pgn');
      expect(requests.last.preferredRatingTimeControl, 'blitz');
      expect(requests.last.playerColor, isNull);
      expect(requests.last.playerOutcome, PlayerStatsOutcomeFilter.all);
      await _tap(t, find.byType(PhoneEventButton));
      await _capture(t, 'about-filter');
      await _tap(t, find.text('Last 30 days'));
      expect(requests.last.windowDays, 30);
      await _tap(t, find.byType(PhoneEventButton));
      await _tap(
        t,
        find.descendant(
          of: find.byType(PhoneEventAction),
          matching: find.text('Bullet'),
        ),
      );
      expect(requests.last.timeControlCategory, 'bullet');
      expect(find.text('No games in this view'), findsOneWidget);
      await _tap(t, _action('Clear statistics filters'));
      expect(find.text('Games analyzed'), findsOneWidget);
      expect(find.text('No games in this view'), findsNothing);
    },
  );

  testWidgets(
    'accounts on the same site stay distinct and carry through to Games',
    (t) async {
      PlayerOverviewFilterRequest? last;
      await _show(
        t,
        sources: const [
          ..._sources,
          PlayerStatsSource(
            kind: PlayerWorkspaceSource.chesscom,
            label: '@other',
            description: '@other on Chess.com',
            path: 'second.pgn',
            gameCount: 130,
            accent: kGreenColor,
          ),
        ],
        onOpen: (r) => last = r,
      );
      await _tap(t, _action('Choose game source'));
      await _capture(t, 'about-sources');
      await _tap(t, find.textContaining('@other on Chess.com'));
      await _tap(t, find.text('Opening repertoire'));
      await _tap(t, find.text('C65'));
      expect(last?.sourcePath, 'second.pgn');
      expect(last?.ecoCode, 'C65');
    },
  );

  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('single source, all panels and account action fit $size', (
      t,
    ) async {
      var managed = 0;
      await _show(
        t,
        size: size,
        sources: [_sources.first],
        onManage: () => managed++,
      );
      await _tap(t, _action('Manage sources'));
      expect(managed, 1);
      for (final title in [
        'Opening repertoire',
        'Time controls',
        'Rating history · Classical',
        'More statistics',
      ]) {
        await _tap(t, find.text(title));
      }
      await t.ensureVisible(find.text('Moves per game'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Moves per game').hitTestable(), findsOneWidget);
    });
  }
}
