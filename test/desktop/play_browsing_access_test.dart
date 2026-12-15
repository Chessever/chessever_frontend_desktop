import 'dart:io';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/panes/play_profile_pane.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_play_access.dart';
import 'package:chessever/desktop/panes/play_pane.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing_provider.dart';
import 'package:chessever/desktop/services/play/engine_installer.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/services/play/play_from_here.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_server.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/play_setup.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/play_setup_layout.dart';

import 'support/phone_screenshots.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  // Forui's press feedback uses a delayed timer after pointer down.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final appFont = FontLoader('Geist');
    appFont.addFont(
      rootBundle.load('assets/fonts/Geist-VariableFont_wght.ttf'),
    );
    await appFont.load();
    final font = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
    for (final weight in ['Regular', 'SemiBold', 'Bold', 'Black']) {
      font.addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
      );
    }
    await font.load();
  });
  Future<ProviderContainer> pumpPlay(
    WidgetTester tester, {
    Widget? child,
    SubscriptionState? membership,
    bool visitor = false,
    bool engineInstalled = true,
    Size size = const Size(1440, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        webVisitorProvider.overrideWithValue(visitor),
        subscriptionProvider.overrideWith(
          (_) => SubscriptionNotifier.stub(membership ?? SubscriptionState()),
        ),
        desktopEntitlementProvider.overrideWithValue(
          DesktopEntitlementSnapshot.guest,
        ),
        desktopPricingProvider.overrideWith(
          (_) async => DesktopPricing.resolveForCountry('US'),
        ),
        engineInstallProvider.overrideWith(
          (_, kind) => _Engine(kind, installed: engineInstalled),
        ),
        playAchievementsProvider.overrideWith((_) => _Achievements()),
        playedTournamentEventsProvider.overrideWith((_) async => []),
        // The Live help list shows each help key; skip the database read.
        keyboardShortcutsProvider.overrideWith(_DefaultShortcuts.new),
      ],
    );
    addTearDown(container.dispose);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: ThemeData.dark().copyWith(
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
          ),
          builder:
              (_, child) => FTheme(
                data: FThemes.zinc.dark,
                child: DesktopPaywallHost(
                  navigatorKey: navigatorKey,
                  child: child!,
                ),
              ),
          home: Scaffold(body: child ?? const PlayPane(tabId: 'play')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
    return container;
  }

  for (final size in [const Size(320, 568), const Size(1440, 1000)]) {
    testWidgets('Play only blocks the private profile at $size', (
      tester,
    ) async {
      await pumpPlay(tester, visitor: true, size: size);
      await _tap(tester, find.text('Profile'));
      expect(find.text('Sign in to open your profile'), findsOneWidget);
      expect(find.byType(PlayProfilePane), findsNothing);
      await _tap(tester, find.text('Events'));
      expect(find.text('No events played yet'), findsOneWidget);
      await _tap(tester, find.text('Single game'));
      expect(find.text('Play now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (label, membership) in [
    ('free', SubscriptionState()),
    ('checking', SubscriptionState(isLoading: true)),
    ('unavailable', SubscriptionState(error: 'offline')),
  ]) {
    testWidgets('Play can be configured while membership is $label', (
      tester,
    ) async {
      final container = await pumpPlay(tester, membership: membership);
      expect(find.text('Time control'), findsOneWidget);
      expect(find.byType(DesktopAccessLockedSurface), findsNothing);
      expect(find.byType(DesktopPaywallView), findsNothing);

      await _tap(tester, find.text('Rapid'));
      await _tap(tester, find.text('Black'));
      expect(
        container.read(playSetupProvider).category,
        TimeControlCategory.rapid,
      );
      expect(container.read(playSetupProvider).color, PlayColorChoice.black);
      expect(container.read(playSessionArgsByTabIdProvider), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'phone Play setup keeps sections and the start action reachable',
    (tester) async {
      final container = await pumpPlay(tester, size: const Size(320, 568));
      for (final label in ['Single game', 'Tournaments', 'Events', 'Profile']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.text('Play now').hitTestable(), findsOneWidget);
      await _tap(tester, find.text('Rapid'));
      expect(
        container.read(playSetupProvider).category,
        TimeControlCategory.rapid,
      );
      expect(find.text('Play now').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Play now asks for Premium without creating a session', (
    tester,
  ) async {
    final container = await pumpPlay(tester);
    await _tap(tester, find.text('Black'));
    await _tap(tester, find.text('Play now'));
    expect(find.byType(DesktopPaywallView), findsOneWidget);
    expect(container.read(playSessionArgsByTabIdProvider), isEmpty);
    Navigator.of(tester.element(find.byType(DesktopPaywallView))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Time control'), findsOneWidget);
    expect(container.read(playSetupProvider).color, PlayColorChoice.black);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tournament setup is free on the page; Start tournament is the paywall',
    // Forui 0.16 input semantics hit the same framework debug assertion as
    // library_book_dialog_test; this test covers admission and pointer actions.
    semanticsEnabled: false,
    (tester) async {
      final container = await pumpPlay(tester);
      await _tap(tester, find.text('Tournaments'));
      // Set up on the page like a single game. Help is chosen in the
      // game's tool rail, not on the setup page.
      expect(find.text('Start tournament'), findsOneWidget);
      expect(find.text('Live help'), findsNothing);
      expect(find.text('Start tournament'), findsOneWidget);
      expect(find.byType(DesktopPaywallView), findsNothing);
      expect(
        container.read(tournamentServerProvider).status,
        TournamentServerStatus.stopped,
      );

      await _tap(tester, find.text('Start tournament'));
      expect(find.byType(DesktopPaywallView), findsOneWidget);
      expect(
        container.read(tournamentServerProvider).status,
        TournamentServerStatus.stopped,
      );
      expect(container.read(tournamentServerProvider).snapshot, isNull);
      Navigator.of(tester.element(find.byType(DesktopPaywallView))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Start tournament'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final installed in [true, false]) {
    testWidgets(
      'Play from here opens setup before admission (ready: $installed)',
      semanticsEnabled: false,
      (tester) async {
        final container = await pumpPlay(
          tester,
          engineInstalled: installed,
          size: const Size(1024, 720),
          child: Consumer(
            builder:
                (context, ref, _) => FButton(
                  onPress:
                      () => showPlayFromHereDialog(
                        context,
                        ref,
                        seed: PlayFromHereSeed(fen: Chess.initial.fen),
                      ),
                  child: const Text('Play from here'),
                ),
          ),
        );
        await _tap(tester, find.text('Play from here'));
        expect(find.byType(DesktopPaywallView), findsNothing);
        await _tap(tester, find.text('Mirror sides'));
        expect(find.text('Independent'), findsOneWidget);
        await _tap(tester, find.text('3+2'));
        expect(find.text('Mirror sides'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).at(1), '7');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        await _tap(tester, find.text(installed ? 'Start game' : 'Open setup'));
        expect(
          find.byType(DesktopPaywallView),
          installed ? findsOneWidget : findsNothing,
        );
        expect(container.read(playSessionArgsByTabIdProvider), isEmpty);
        if (installed) {
          Navigator.of(tester.element(find.byType(DesktopPaywallView))).pop();
          await tester.pumpAndSettle();
          expect(find.text('Start game'), findsOneWidget);
        } else {
          expect(
            container.read(playSetupProvider).startingFen,
            Chess.initial.fen,
          );
          expect(container.read(playSetupProvider).baseSeconds, 420);
          expect(container.read(playSetupProvider).incrementSeconds, 2);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  // Pane sizes of a 1280x800 and a 1440x900 window, after the app's tab
  // strip and sidebar.
  for (final size in const [Size(1198, 712), Size(1358, 812)]) {
    testWidgets(
      'setup keeps its start actions on screen and stays put across tabs '
      '(${size.width.toInt()}x${size.height.toInt()})',
      semanticsEnabled: false,
      (tester) async {
        await pumpPlay(tester, size: size);
        final view = Offset.zero & size;

        // Every scrollbar on a Play face sits at the pane's right edge.
        void expectNoMidPaneScrollbar() {
          for (final element in find.byType(RawScrollbar).evaluate()) {
            final rect = tester.getRect(find.byWidget(element.widget));
            expect(rect.right, closeTo(size.width, 1), reason: '$rect');
          }
        }

        bool onScreen(Finder finder) =>
            view.deflate(1).contains(tester.getRect(finder).center) &&
            finder.hitTestable().evaluate().isNotEmpty;

        expect(onScreen(find.text('Play now')), isTrue);
        expect(onScreen(find.text('Bot')), isTrue);
        expectNoMidPaneScrollbar();
        final tabs = tester.getRect(find.text('Single game'));
        final title = tester.getTopLeft(find.text('Play'));
        final firstCard = tester.getTopLeft(find.text('Time control'));
        final startRight = tester.getRect(find.text('Play now'));

        // Help is chosen in the game's tool rail: the setup has no switches.
        expect(find.text('Live help'), findsNothing);
        expect(tester.getRect(find.text('Play now')), startRight);

        await tester.tap(find.text('Tournaments'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(onScreen(find.text('Start tournament')), isTrue);
        expect(tester.getRect(find.text('Single game')), tabs);
        expect(tester.getTopLeft(find.text('Play')), title);
        expect(tester.getTopLeft(find.text('Event')).dx, firstCard.dx);
        expect(tester.getTopLeft(find.text('Event')).dy, firstCard.dy);
        expectNoMidPaneScrollbar();

        await tester.tap(find.text('Events'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text('Single game')), tabs);
        expect(tester.takeException(), isNull);
      },
    );
  }

  // One page grid: the Play title, the segmented control, the cards and
  // the start bar share both edges at every width (no second gutter or
  // second title), and the two setup columns end on one line.
  for (final size in const [
    Size(1280, 800),
    Size(1920, 1000),
    Size(900, 800),
    Size(768, 900),
    Size(375, 760),
  ]) {
    testWidgets(
      'Play sits on one page grid at ${size.width.toInt()}px',
      semanticsEnabled: false,
      (tester) async {
        final shots = Platform.environment['PLAY_SHOTS_DIR'];
        if (shots != null) await tester.runAsync(loadPhoneFonts);
        await pumpPlay(
          tester,
          size: size,
          child: RepaintBoundary(
            key: phoneShotKey,
            child: const ColoredBox(
              color: Color(0xff141416),
              child: PlayPane(tabId: 'play'),
            ),
          ),
        );
        final name = '${size.width.toInt()}';
        if (shots != null) await capturePhoneShot(tester, shots, '$name-play');
        expect(find.text('Play vs bot'), findsNothing);
        final title = tester.getRect(find.text('Play'));
        final card = tester.getRect(
          find.ancestor(
            of: find.text('Time control'),
            matching: find.byType(PlaySetupCard),
          ),
        );
        final start = tester.getRect(find.byType(PlaySetupStartBar));
        expect(title.left, closeTo(card.left, 0.5));
        expect(start.left, closeTo(card.left, 0.5));
        final tabs = tester.getRect(
          find.byType(DesktopSegmentedTabs<PlayPaneTab>),
        );
        expect(tabs.left, greaterThanOrEqualTo(card.left - 0.5));
        expect(tabs.right, lessThanOrEqualTo(start.right + 0.5));
        if (size.width >= 1100) {
          // Wide: tabs on the title row, flush with the grid's end edge.
          expect(tabs.right, closeTo(start.right, 0.5));
          expect(tabs.center.dy, lessThan(card.top));
          final bot = tester.getRect(
            find.ancestor(
              of: find.text('Bot'),
              matching: find.byType(PlaySetupCard),
            ),
          );
          final color = tester.getRect(
            find.ancestor(
              of: find.text('Color'),
              matching: find.byType(PlaySetupCard),
            ),
          );
          expect(bot.right, closeTo(start.right, 0.5));
          expect(bot.top, closeTo(card.top, 0.5));
          expect(color.bottom, closeTo(bot.bottom, 0.5));
        }
        for (final face in ['Tournaments', 'Events']) {
          await tester.tap(find.text(face));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(tester.getRect(find.text('Play')), title);
          // One title-row height on every face: the tabs never move.
          expect(
            tester.getRect(find.byType(DesktopSegmentedTabs<PlayPaneTab>)),
            tabs,
          );
          if (shots != null) {
            await capturePhoneShot(
              tester,
              shots,
              '$name-${face.toLowerCase()}',
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'Play browsing is free on desktop and web; starting remains protected',
    () {
      for (final web in [false, true]) {
        for (final membership in [
          SubscriptionState(),
          SubscriptionState(isLoading: true),
          SubscriptionState(error: 'offline'),
        ]) {
          expect(
            evaluateDesktopAccess(
              context: desktopPlayAccessContext.copyWith(
                action: DesktopAction.view,
              ),
              subscription: membership,
              entitlement: DesktopEntitlementSnapshot.guest,
              isWebApp: web,
            ).isAllowed,
            isTrue,
          );
          expect(
            evaluateDesktopAccess(
              context: desktopPlayAccessContext,
              subscription: membership,
              entitlement: DesktopEntitlementSnapshot.guest,
              isWebApp: web,
            ).isAllowed,
            isFalse,
          );
        }
      }
    },
  );
}

class _Engine extends StateNotifier<EngineInstallState>
    implements EngineInstallNotifier {
  _Engine(BotEngineKind kind, {required bool installed})
    : super(
        EngineInstallState(
          kind: kind,
          status:
              installed
                  ? EngineInstallStatus.installed
                  : EngineInstallStatus.notInstalled,
          binaryPath: installed ? '/unused-test-engine' : null,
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
