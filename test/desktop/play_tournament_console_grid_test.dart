import 'dart:io';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/panes/play_pane.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/play/bot_identity.dart';
import 'package:chessever/desktop/services/play/engine_installer.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_models.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_server.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/date_time_provider.dart';

import 'support/phone_screenshots.dart';

class _Server extends TournamentServer {
  _Server(TournamentServerState initial) {
    state = initial;
  }
}

class _Engine extends StateNotifier<EngineInstallState>
    implements EngineInstallNotifier {
  _Engine(BotEngineKind kind)
    : super(
        EngineInstallState(
          kind: kind,
          status: EngineInstallStatus.installed,
          binaryPath: '/unused-test-engine',
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Achievements extends StateNotifier<PlayAchievementsState>
    implements PlayAchievementsNotifier {
  _Achievements()
    : super(
        const PlayAchievementsState(
          stats: PlayAchievementStats(),
          unlocked: {},
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DefaultShortcuts extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async =>
      BoardShortcutMap(defaultBoardShortcuts());
}

const _names = [
  ('Aria', 'Kovac', 'HR', 2410),
  ('Bruno', 'Silva', 'BR', 2380),
  ('Chen', 'Wei', 'CN', 2350),
  ('Dana', 'Novak', 'CZ', 2320),
];

TournamentSnapshot _snapshot() {
  final participants = [
    for (var i = 0; i < _names.length; i++)
      TournamentParticipant(
        id: 'bot-$i',
        identity: BotIdentity(
          firstName: _names[i].$1,
          lastName: _names[i].$2,
          countryCode: _names[i].$3,
          elo: _names[i].$4,
        ),
        engine: BotEngineKind.stockfish,
      ),
  ];
  const fen =
      'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
  return TournamentSnapshot(
    config: TournamentConfig(
      id: 'grid-cup',
      title: 'Winter Engine Cup',
      format: TournamentFormat.roundRobin,
      baseSeconds: 180,
      incrementSeconds: 2,
      participants: participants,
    ),
    games: [
      for (final (id, white, black) in const [
        ('g1', 'bot-0', 'bot-3'),
        ('g2', 'bot-1', 'bot-2'),
      ])
        TournamentGame(
          id: id,
          round: 1,
          whiteId: white,
          blackId: black,
          status: TournamentGameStatus.inProgress,
          startingFen: Chess.initial.fen,
          fen: fen,
          movesUci: const ['e2e4', 'e7e5', 'g1f3', 'b8c6'],
          lastMoveUci: 'b8c6',
          whiteMillis: 171000,
          blackMillis: 168000,
        ),
      for (final (id, white, black) in const [
        ('g3', 'bot-3', 'bot-1'),
        ('g4', 'bot-2', 'bot-0'),
      ])
        TournamentGame(
          id: id,
          round: 2,
          whiteId: white,
          blackId: black,
          status: TournamentGameStatus.scheduled,
        ),
    ],
    standings: [
      for (final p in participants)
        TournamentStanding(participantId: p.id, points: 0, played: 0),
    ],
    currentRound: 1,
    totalRounds: 3,
    isRunning: true,
    resourceAssessment: const TournamentResourceAssessment(
      level: TournamentResourceWarningLevel.ok,
      hostCores: 8,
      recommendedConcurrency: 2,
      recommendedMaxParticipants: 8,
      message: 'ok',
    ),
  );
}

Future<void> _mount(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      webVisitorProvider.overrideWithValue(false),
      subscriptionProvider.overrideWith(
        (_) => SubscriptionNotifier.stub(SubscriptionState()),
      ),
      desktopEntitlementProvider.overrideWithValue(
        DesktopEntitlementSnapshot.guest,
      ),
      desktopPricingProvider.overrideWith(
        (_) async => DesktopPricing.resolveForCountry('US'),
      ),
      engineInstallProvider.overrideWith((_, kind) => _Engine(kind)),
      playAchievementsProvider.overrideWith((_) => _Achievements()),
      playedTournamentEventsProvider.overrideWith((_) async => []),
      keyboardShortcutsProvider.overrideWith(_DefaultShortcuts.new),
      // One tick: the live clocks must not leave a periodic timer behind.
      dateTimeProvider.overrideWith(
        (_) => Stream.value(DateTime.utc(2026, 12, 16, 12)),
      ),
      tournamentServerProvider.overrideWith(
        (_) => _Server(
          TournamentServerState(
            status: TournamentServerStatus.running,
            snapshot: _snapshot(),
          ),
        ),
      ),
      playPaneTabByTabIdProvider(
        'play',
      ).overrideWith((_) => PlayPaneTab.tournaments),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder: (_, child) => FTheme(data: FThemes.zinc.dark, child: child!),
        home: Scaffold(
          backgroundColor: kBackgroundColor,
          body: CompactWebLayout(
            enabled: size.width < 600,
            child: RepaintBoundary(
              key: phoneShotKey,
              child: const PlayPane(tabId: 'play'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}

/// The running engine tournament (Play > Tournaments) sits on the page
/// grid under the Play title: the app background, no grey header band, and
/// the event line, its tabs and its rails on the title's edge.
/// `WAVE2_SHOTS_DIR=<dir>` writes the console at 1280, 768 and 375 px.
void main() {
  final shots = Platform.environment['WAVE2_SHOTS_DIR'];
  final before = Platform.environment['WAVE2_BEFORE'] == '1';

  setUpAll(loadPhoneFonts);

  for (final size in const [
    Size(1280, 860),
    Size(1000, 820),
    Size(768, 900),
    Size(375, 760),
  ]) {
    testWidgets(
      'the running console sits on the page grid at ${size.width.toInt()}px',
      (tester) async {
        await _mount(tester, size);
        if (shots != null) {
          await capturePhoneShot(
            tester,
            '$shots/play-console',
            '${size.width.toInt()}',
          );
        }
        if (before) return;
        expect(tester.takeException(), isNull);
        // No grey band behind the console's header or tabs: they sit on
        // the page's own background.
        final header = find.byKey(
          const ValueKey('play-tournament-console-header'),
        );
        final tabs = find.byKey(const ValueKey('play-tournament-console-tabs'));
        for (final target in [header, tabs]) {
          expect(
            find.ancestor(
              of: target,
              matching: find.byWidgetPredicate(
                (w) =>
                    (w is Container && w.color == kBlack2Color) ||
                    (w is ColoredBox && w.color == kBlack2Color),
              ),
            ),
            findsNothing,
          );
          expect(
            find.ancestor(
              of: target,
              matching: find.byWidgetPredicate(
                (w) => w is ColoredBox && w.color == kBackgroundColor,
              ),
            ),
            findsWidgets,
          );
        }
        final inset = PageGrid.inset(size.width);
        expect(tester.getRect(header).left, closeTo(inset, 0.5));
        expect(tester.getRect(tabs).left, closeTo(inset, 0.5));
        expect(find.textContaining('Winter Engine Cup'), findsWidgets);
        if (size.width >= 600) {
          final title = tester.getRect(find.text('Play').first);
          expect(title.left, closeTo(inset, 0.5));
          final rail = tester.getRect(
            find.byKey(const ValueKey('play-tournament-live-rail')),
          );
          expect(rail.left, closeTo(inset, 0.5));
        }
      },
    );
  }
}
