import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/web/web_analytics.dart';

void main() {
  late List<(WebEvent, WebPlacement)> hits;

  setUp(() {
    hits = [];
    WebEvent.debugSink = (event, placement) => hits.add((event, placement));
    debugVisitorGateNeedsAccount = true;
  });

  tearDown(() {
    WebEvent.debugSink = null;
    debugVisitorGateNeedsAccount = null;
  });

  void setSize(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: Builder(
              builder: (c) {
                context = c;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    return context;
  }

  group('catalog', () {
    test('every entry has an icon, title, value and 2-3 bullets', () {
      for (final action in VisitorGateAction.values) {
        expect(action.title, isNotEmpty, reason: action.name);
        expect(action.value, isNotEmpty, reason: action.name);
        expect(action.bullets.length, inInclusiveRange(2, 3));
        expect(action.surface, isNotEmpty);
      }
    });

    test('every existing free-text action maps onto a catalog entry', () {
      const legacy = {
        'watch more games': VisitorGateAction.watchMoreGames,
        'see your liked games': VisitorGateAction.myLikes,
        'see news about your favorites': VisitorGateAction.newsFavorites,
        'explore openings': VisitorGateAction.exploreOpenings,
        'browse database games': VisitorGateAction.browseDatabaseGames,
        'filter events': VisitorGateAction.filterEvents,
        'filter events with video': VisitorGateAction.filterEvents,
        'save favorite events': VisitorGateAction.favoriteEvent,
        'save favorite players': VisitorGateAction.favoritePlayer,
        'continue your study': VisitorGateAction.continueStudy,
        'analyze this game': VisitorGateAction.analyzeGame,
        'follow video authors': VisitorGateAction.followVideoAuthor,
        'generate a GIF': VisitorGateAction.generateGif,
        'publish a book': VisitorGateAction.publishBook,
        'create a cloud folder': VisitorGateAction.createCloudFolder,
        'save to your cloud library': VisitorGateAction.saveToCloudLibrary,
        'share your video': VisitorGateAction.shareVideo,
        'view your inbox': VisitorGateAction.viewInbox,
        'open your repertoire': VisitorGateAction.openRepertoire,
        'open your library': VisitorGateAction.openLibrary,
        'open your cloud library': VisitorGateAction.openCloudLibrary,
        'view your favorites': VisitorGateAction.viewFavorites,
        'view your saved event': VisitorGateAction.viewFavorites,
        'open your profile': VisitorGateAction.openProfile,
      };
      for (final entry in legacy.entries) {
        expect(
          VisitorGateAction.fromLegacy(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        VisitorGateAction.fromLegacy('do something new'),
        VisitorGateAction.generic,
      );
    });

    test('existing sign-in surfaces pick their catalog entry', () {
      expect(
        VisitorGateAction.fromSurface('like_game'),
        VisitorGateAction.likeGame,
      );
      expect(
        VisitorGateAction.fromSurface('repertoire_star'),
        VisitorGateAction.starRepertoire,
      );
      expect(
        VisitorGateAction.fromSurface('premium_checkout'),
        VisitorGateAction.upgrade,
      );
      expect(
        VisitorGateAction.fromSurface('engine_toby_tab'),
        VisitorGateAction.toby,
      );
      expect(VisitorGateAction.fromSurface('auth_upgrade'), isNull);
      expect(VisitorGateAction.fromSurface('web_account_pane'), isNull);
    });

    test('the browser allowlist accepts the gate events and placements', () {
      final html = File('web/index.html').readAsStringSync();
      for (final event in [
        WebEvent.visitorGateView,
        WebEvent.visitorGateDismiss,
        WebEvent.visitorSignupStart,
      ]) {
        expect(html, contains(event.label));
      }
      final placements =
          RegExp(
            r"var placements = new Set\(\('([^']*)' \+\s*'([^']*)'\)",
          ).firstMatch(html)!;
      final allowed = '${placements[1]}${placements[2]}'.split(' ').toSet();
      for (final action in VisitorGateAction.values) {
        expect(allowed, contains(action.placement.name), reason: action.name);
      }
    });
  });

  group('sheet', () {
    testWidgets('renders catalog copy and Not now dismisses', (tester) async {
      setSize(tester, const Size(1200, 900));
      final context = await pumpHost(tester);
      final result = requestVisitorGate(
        context,
        VisitorGateAction.saveToCloudLibrary,
      );
      await tester.pumpAndSettle();

      const action = VisitorGateAction.saveToCloudLibrary;
      expect(find.text(action.title), findsOneWidget);
      expect(find.text(action.value), findsOneWidget);
      for (final bullet in action.bullets) {
        expect(find.text(bullet), findsOneWidget);
      }
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with Apple'), findsOneWidget);
      expect(find.text(kVisitorGateTrustLine), findsOneWidget);
      expect(find.byKey(const ValueKey('visitor-gate-icon')), findsOneWidget);
      // Desktop width keeps the centered dialog.
      expect(find.byKey(const ValueKey('visitor-gate-sheet')), findsNothing);

      // A second tap while the sheet is open does not stack another.
      expect(
        await requestVisitorGate(context, VisitorGateAction.likeGame),
        isFalse,
      );

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(find.text(action.title), findsNothing);
      expect(hits, [
        (WebEvent.visitorGateView, WebPlacement.library),
        (WebEvent.visitorGateDismiss, WebPlacement.library),
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('phone width presents a bottom sheet', (tester) async {
      setSize(tester, const Size(390, 844));
      final context = await pumpHost(tester);
      final result = requestVisitorGate(context, VisitorGateAction.likeGame);
      await tester.pumpAndSettle();

      final sheet = find.byKey(const ValueKey('visitor-gate-sheet'));
      expect(sheet, findsOneWidget);
      expect(find.text(VisitorGateAction.likeGame.title), findsOneWidget);
      // Anchored to the bottom edge of the screen.
      expect(tester.getBottomLeft(sheet).dy, closeTo(844, 1));

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a provider tap reports visitor_signup_start', (tester) async {
      setSize(tester, const Size(1200, 900));
      final context = await pumpHost(tester);
      unawaited(requestVisitorGate(context, VisitorGateAction.favoriteEvent));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      expect(hits, contains((WebEvent.visitorSignupStart, WebPlacement.event)));
      // Sign-in cannot finish without Supabase; the sheet stays usable.
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    });

    testWidgets('requestWebAccount shows the mapped catalog copy', (
      tester,
    ) async {
      setSize(tester, const Size(1200, 900));
      final context = await pumpHost(tester);
      final result = requestWebAccount(context, 'publish a book');
      await tester.pumpAndSettle();
      expect(find.text(VisitorGateAction.publishBook.title), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);

      final unknown = requestWebAccount(context, 'try a new thing');
      await tester.pumpAndSettle();
      expect(find.text('Sign in to try a new thing'), findsOneWidget);
      expect(find.text(VisitorGateAction.generic.value), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await unknown, isFalse);
    });

    testWidgets('signed-in readers and native apps pass straight through', (
      tester,
    ) async {
      debugVisitorGateNeedsAccount = false;
      final context = await pumpHost(tester);
      expect(
        await requestVisitorGate(context, VisitorGateAction.likeGame),
        isTrue,
      );
      expect(hits, isEmpty);
    });

    testWidgets('the native guest prompt keeps its plain layout', (
      tester,
    ) async {
      setSize(tester, const Size(1200, 900));
      final context = await pumpHost(tester);
      final result = showDesktopAccountSignIn(
        context,
        surface: 'auth_upgrade',
        title: 'Sign in',
        message: 'A free account keeps your chess safe.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text(kVisitorGateTrustLine), findsNothing);
      expect(find.byKey(const ValueKey('visitor-gate-icon')), findsNothing);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(hits, isEmpty);
    });
  });

  group('pane preview', () {
    testWidgets('shows bullets, sign-in and explore links', (tester) async {
      for (final size in [const Size(390, 700), const Size(1200, 800)]) {
        setSize(tester, size);
        final container = ProviderContainer(
          overrides: [webVisitorProvider.overrideWithValue(true)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: WebAccountSignInPane(
                action: 'open your library',
                child: Text('Private content'),
              ),
            ),
          ),
        );
        const gate = VisitorGateAction.openLibrary;
        expect(find.text(gate.title), findsOneWidget);
        for (final bullet in gate.bullets) {
          expect(find.text(bullet), findsOneWidget);
        }
        expect(find.text('Sign in to open your library'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.text('Meanwhile, explore'), findsOneWidget);
        expect(find.text('Live events'), findsOneWidget);
        expect(find.text('Collections'), findsOneWidget);
        expect(find.text('Rankings'), findsOneWidget);
        expect(find.text('Private content'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text('Collections'));
        await tester.tap(find.text('Collections'));
        await tester.pump();
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.collections,
        );
        await tester.pumpWidget(const SizedBox());
      }
      expect(hits.first, (WebEvent.visitorGateView, WebPlacement.library));
    });

    testWidgets('an explicit gate needs no action text', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [webVisitorProvider.overrideWithValue(true)],
          child: const MaterialApp(
            home: WebAccountSignInPane(
              gate: VisitorGateAction.viewInbox,
              child: Text('Inbox'),
            ),
          ),
        ),
      );
      expect(find.text(VisitorGateAction.viewInbox.title), findsOneWidget);
      expect(find.textContaining('Sign in to'), findsNothing);
    });
  });
}
