import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/auth/phone_visitor_dock.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/services/billing/desktop_pricing.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:forui/forui.dart' show FTheme;

import 'package:chessever/desktop/auth/web_auth_return_destination.dart';
import 'package:chessever/desktop/auth/web_sign_in_public_data.dart';
import 'package:chessever/desktop/auth/web_sign_in_events_data.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/desktop/panes/desktop_likes_pane.dart';
import 'package:chessever/desktop/services/likes/community_likes_models.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/auth/web_sign_in_preview_data.dart';
import 'package:chessever/desktop/auth/web_sign_in_preview_gate.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _SearchIntent extends Intent {
  const _SearchIntent();
}

Widget _initResponsiveHelper(BuildContext context, Widget? child) {
  ResponsiveHelper.init(context);
  return child!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPremiumSerif);

  test('every phone browsing workspace has one navigation owner', () {
    PhoneDockSection? section(
      TabKind kind, {
      bool home = false,
      bool chat = false,
      bool keyboard = false,
      bool playing = false,
    }) => phoneWorkspaceDockSection(
      kind,
      homeVisible: home,
      playing: playing,
      chatVisible: chat,
      keyboardVisible: keyboard,
    );
    for (final kind in TabKind.values) {
      expect(
        section(kind),
        kind == TabKind.board ? isNull : isNotNull,
        reason: kind.name,
      );
      expect(section(kind, home: true), isNull, reason: kind.name);
      expect(section(kind, chat: true), isNull, reason: kind.name);
      expect(section(kind, keyboard: true), isNull, reason: kind.name);
    }
    expect(section(TabKind.play, playing: true), isNull);
    expect(section(TabKind.tournamentDetail), PhoneDockSection.events);
    expect(section(TabKind.eventDetail), PhoneDockSection.events);
    expect(section(TabKind.userProfile), PhoneDockSection.profile);
    expect(section(TabKind.rankings), PhoneDockSection.other);
  });

  for (final light in [true, false]) {
    testWidgets(
      'a visitor can leave a country link through the public dock in ${light ? 'light' : 'dark'} mode',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.reset);
        final opened = <Uri>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            builder:
                (context, child) =>
                    FTheme(data: context.chessColors.forui, child: child!),
            home: Column(
              children: [
                const Spacer(),
                PhoneVisitorDock(
                  location: Uri.parse(
                    '/chess-players/country/norway?list=rapid',
                  ),
                  open: opened.add,
                ),
              ],
            ),
          ),
        );
        Finder item(String label) => find.byKey(ValueKey('phone-dock-$label'));
        for (final label in ['Home', 'Events', 'Botvinnik', 'Menu']) {
          expect(tester.getSize(item(label)).height, greaterThanOrEqualTo(44));
          await tester.tap(item(label));
          await tester.pumpAndSettle();
        }
        final title = find.text('Explore ChessEver');
        expect(title, findsOneWidget);
        expect(
          tester.widget<Text>(title).style?.color,
          (light ? ChessColors.light : ChessColors.dark).foreground,
        );
        await tester.tap(find.text('Rankings'));
        await tester.pumpAndSettle();
        expect(opened.map((uri) => uri.toString()), [
          'https://chessever.com/',
          'https://chessever.com/events',
          'https://chessever.com/#botvinnik',
          'https://chessever.com/rankings',
        ]);
        expect(find.text('Explore ChessEver'), findsNothing);
        await tester.tap(item('Menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Get the app'));
        await tester.pumpAndSettle();
        expect(opened.last, SitePage.mobile.websiteUri);
        expect(find.text('Explore ChessEver'), findsNothing);
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        expect(item('Menu'), findsNothing);
        tester.view.resetViewInsets();
        tester.view.physicalSize = const Size(740, 360);
        await tester.pumpAndSettle();
        expect(tester.getSize(item('Events')).height, 44);
        expect(item('Events').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'a public article keeps the visitor dock and full text on phone only',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 664);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: WebSignInPreviewGate(location: SitePage.about.websiteUri),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsNothing);
      expect(
        find.byKey(const ValueKey('phone-dock-Home')).hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.getBottomLeft(find.byType(SitePageView)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(PhoneVisitorDock)).dy),
      );
      tester.view.physicalSize = const Size(1366, 768);
      await tester.pumpAndSettle();
      expect(find.byType(PhoneVisitorDock), findsNothing);
      expect(find.byType(SitePageView), findsOneWidget);
    },
  );

  for (final page in SitePage.values) {
    testWidgets('${page.path} is readable while signed out', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sitePremiumPricesProvider.overrideWith(
              (_) async => SitePremiumPrices(DesktopPricing.prices[3]!),
            ),
            lifetimeSeatsProvider.overrideWith((_) async => 91),
          ],
          child: MaterialApp(
            home: WebSignInPreviewGate(
              location: page.websiteUri,
              loadPreview: () async => throw StateError('Unexpected preview'),
            ),
          ),
        ),
      );
      final view = tester.widget<SitePageView>(find.byType(SitePageView));
      expect(view.document.page, page);
      final title = switch (page) {
        SitePage.apps => 'Your chess workspace.\nRight in your browser.',
        SitePage.desktop => 'Follow live chess.\nPrepare with confidence.',
        SitePage.mobile => 'Follow live chess\nwith ChessEver',
        SitePage.watch => 'Watch',
        SitePage.watchAbout => 'Event coverage',
        _ => view.document.title,
      };
      final heading =
          page == SitePage.premium
              // The holiday page until Dec 31, the everyday one after it.
              ? find.textContaining(RegExp('best year of chess|Every tool'))
              : find.text(title);
      expect(heading.hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsNothing);
    });
  }

  test('public Likes preview keeps one real tab without a Home work tab', () {
    final tabs = publicSignInPreviewTabsState(
      WebSignInPreviewLocation.fromUri(Uri.parse('/app/likes/week')),
    );
    expect(tabs.tabs, hasLength(1));
    expect(tabs.tabs.single.kind, TabKind.likes);
    expect(tabs.active?.kind, TabKind.likes);
    expect(tabs.isHomeVisible, isFalse);
  });
  test('public Home preview never manufactures a work tab', () {
    final tabs = publicSignInPreviewTabsState(
      WebSignInPreviewLocation.fromUri(Uri.parse('/')),
    );
    expect(tabs.tabs, isEmpty);
    expect(tabs.isHomeVisible, isTrue);
  });
  testWidgets(
    'Events gate mounts real For You without a sample-game fallback',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      var legacySampleLoads = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: _initResponsiveHelper,
            home: WebSignInPreviewGate(
              location: Uri.parse('/broadcast'),
              loadPreview: () async {
                legacySampleLoads++;
                throw StateError(
                  'Events must never load the unrelated game sample',
                );
              },
              loadEvents:
                  () async => PublicEventsPreview(
                    presentation: SignedOutEventsPresentationData(
                      capturedAt: DateTime.utc(2026, 11, 8),
                      forYouEvents: const AsyncValue.data([]),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(TournamentsPane), findsOneWidget);
      expect(
        tester
            .widget<TournamentsPane>(find.byType(TournamentsPane))
            .readOnlyPresentation,
        isTrue,
      );
      expect(find.byType(DesktopTabBar), findsOneWidget);
      expect(legacySampleLoads, 0);
      expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsOneWidget);
    },
    semanticsEnabled: true,
  );

  testWidgets(
    'Likes gate mounts the actual production pane, not sample cards',
    (tester) async {
      var legacySampleLoads = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: _initResponsiveHelper,
            home: WebSignInPreviewGate(
              location: Uri.parse('/app/likes/week'),
              loadPreview: () async {
                legacySampleLoads++;
                throw StateError('The legacy sample must not be requested');
              },
              loadLikes:
                  (_) async => PublicLikesPreview(
                    generatedAt: DateTime.utc(2026, 11, 8),
                    result: const CommunityLikesResult.ranked([]),
                  ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DesktopLikesPane), findsOneWidget);
      expect(
        tester
            .widget<DesktopLikesPane>(find.byType(DesktopLikesPane))
            .readOnlyPresentation,
        isTrue,
      );
      expect(find.byType(DesktopTabBar), findsOneWidget);
      expect(legacySampleLoads, 0);
      expect(find.byKey(const ValueKey('web-sign-in-barrier')), findsOneWidget);
      expect(find.text('Sign in to explore ChessEver'), findsOneWidget);
    },
  );

  for (final size in const [Size(320, 568), Size(667, 270), Size(852, 393)]) {
    testWidgets(
      'phone sign-in leaves the public destination full-width at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              builder: (context, child) {
                ResponsiveHelper.init(context);
                return MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.4)),
                  child: child!,
                );
              },
              home: WebSignInPreviewGate(
                location: Uri.parse('/broadcast'),
                loadEvents:
                    () async => PublicEventsPreview(
                      presentation: SignedOutEventsPresentationData(
                        capturedAt: DateTime.utc(2026, 11, 8),
                        forYouEvents: const AsyncValue.data([]),
                      ),
                    ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.getSize(find.byType(TournamentsPane)).width, size.width);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Discovery'), findsOneWidget);
        expect(find.byKey(const ValueKey('phone-dock-Menu')), findsOneWidget);
        expect(find.byKey(const ValueKey('phone-dock-Profile')), findsNothing);
        expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
        for (final label in ['Favorites', 'Countrymen']) {
          expect(find.text(label), findsOneWidget);
          expect(find.text(label).hitTestable(), findsNothing);
        }
        expect(find.byKey(const ValueKey('phone-dock-Events')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('phone-dock-Events')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byType(DesktopSidebar), findsNothing);
        expect(find.byType(DesktopTabBar), findsNothing);
        for (final label in ['Continue with Google', 'Continue with Apple']) {
          final button = find.text(label);
          await tester.ensureVisible(button);
          await tester.pump();
          expect(button.hitTestable(), findsOneWidget);
        }
        expect(find.text('Continue as guest'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('phone Likes deep link keeps the ranking preview usable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: _initResponsiveHelper,
          home: WebSignInPreviewGate(
            location: Uri.parse('/app/likes/week'),
            loadLikes:
                (_) async => PublicLikesPreview(
                  generatedAt: DateTime.utc(2026, 11, 8),
                  result: const CommunityLikesResult.ranked([]),
                ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(DesktopLikesPane)).width, 320);
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.text('Week'), findsOneWidget);
    expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Home returns preserve filters and drop credentials', () {
    expect(
      safeWebAuthReturnDestination(Uri.parse('/home?tab=for-you&code=x')),
      '/',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/?tab=current&video=1&code=x')),
      '/?tab=current&video=1',
    );
  });

  test('Home and disabled legacy destinations use the Home preview', () {
    for (final kind in [
      TabKind.tournaments,
      TabKind.calendar,
      TabKind.howToUse,
    ]) {
      final location = WebSignInPreviewLocation.fromKind(kind);
      expect(location.title, 'Home', reason: kind.name);
      expect(location.kind, 'events', reason: kind.name);
    }
    for (final path in [
      '/',
      '/home',
      '/calendar/2026-11/example',
      '/how-to-use',
    ]) {
      final location = WebSignInPreviewLocation.fromUri(Uri.parse(path));
      expect(location.title, 'Home', reason: path);
      expect(location.kind, 'events', reason: path);
    }
    for (final path in ['/broadcast', '/calendar']) {
      final location = WebSignInPreviewLocation.fromUri(Uri.parse(path));
      expect(location.title, 'Events', reason: path);
      expect(location.kind, 'events', reason: path);
    }
  });

  test(
    'every shell kind and canonical entry route has a preview presentation',
    () {
      for (final kind in TabKind.values) {
        expect(
          WebSignInPreviewLocation.fromKind(kind).title,
          isNotEmpty,
          reason: kind.name,
        );
        expect(
          WebSignInPreviewLocation.fromUri(
            Uri.parse(desktopWebBasePath(kind)),
          ).title,
          isNotEmpty,
          reason: kind.name,
        );
      }
      expect(
        WebSignInPreviewLocation.fromUri(Uri.parse('/app/likes/week')).kind,
        'likes',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/games/XLoP8967?ply=1'),
        ).kind,
        'board',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/games/search?collection=gm'),
        ).kind,
        'games',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/databases/private-id'),
        ).kind,
        'library',
      );
      expect(
        WebSignInPreviewLocation.fromUri(
          Uri.parse('/broadcast/settings'),
        ).title,
        'Settings',
      );
      expect(
        WebSignInPreviewLocation.fromUri(Uri.parse('/analysis?editor=1')).title,
        'Board Editor',
      );
    },
  );

  test('sign-in returns to the selected event or directory on either mount', () {
    for (final prefix in ['', '/webapp']) {
      for (final destination in [
        '$prefix/events/cup/games?edition=2026&tour=open&round=R1&tab=standings&combined=1',
        '$prefix/events?filter=fide&status=past&q=London&date=2026-11-08&page=2',
      ]) {
        final url = Uri.parse(
          'https://chessever.com$destination&code=discard&access_token=discard'
          '&redirect=https://example.com#discard',
        );
        final saved = safeWebAuthReturnDestination(url);
        expect(saved, destination);
        // The OAuth callback validates the saved browser path a second time.
        expect(safeWebAuthReturnDestination(Uri.parse(saved!)), destination);
      }
    }
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/games?page=2&status=past&tab=standings'),
      ),
      '/events/cup/games?tab=standings',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/events?tour=open')),
      '/events',
    );
    expect(
      safeWebAuthReturnDestination(Uri.parse('/events-other?round=R1')),
      '/events-other',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/about?edition=2026&round=R1&combined=1'),
      ),
      '/events/cup/about?edition=2026',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('/events/cup/unknown?edition=2026&tour=open'),
      ),
      '/events/cup/unknown',
    );
    expect(
      safeWebAuthReturnDestination(
        Uri.parse('//example.com/events?filter=all'),
      ),
      isNull,
    );
  });

  test(
    'return destination preserves app state without storing OAuth credentials',
    () {
      expect(
        safeWebAuthReturnDestination(
          Uri.parse(
            'https://app.chessever.com/games/XLoP8967?ply=1&flip=1&code=secret&access_token=secret#refresh_token=secret',
          ),
        ),
        '/games/XLoP8967?ply=1&flip=1',
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('/app/likes/week')),
        '/app/likes/week',
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('//another-host/path')),
        isNull,
      );
      expect(
        safeWebAuthReturnDestination(Uri.parse('javascript:alert(1)')),
        isNull,
      );
      expect(safeWebAuthReturnDestination(Uri.parse('relative/path')), isNull);
    },
  );

  test('bundled preview contains only bounded genuine public-card fields', () {
    final raw =
        jsonDecode(
              File('assets/web_preview/public_preview.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final data = WebSignInPreviewData.fromJson(raw);
    expect(data.capturedAt, isNotNull);
    const fields = {
      'gameId',
      'rank',
      'likes',
      'fen',
      'whiteName',
      'blackName',
      'whiteTitle',
      'blackTitle',
      'whiteFederation',
      'blackFederation',
      'whiteRating',
      'blackRating',
      'result',
      'event',
      'date',
    };
    for (final period in const ['today', 'week', 'month', 'year']) {
      final rows = (raw['likes'] as Map)[period] as List;
      expect(rows.length, inInclusiveRange(1, 12));
      expect(data.games(period).length, rows.length);
      for (final row in rows.cast<Map>()) {
        expect(row.keys.toSet().difference(fields), isEmpty);
        expect(
          row['likes'],
          isNull,
          reason: 'This sample must never fabricate ranking counts.',
        );
        expect(row['rank'], isNull);
      }
      for (final game in data.games(period)) {
        expect(game.card.canResolveRemoteFen, isFalse);
      }
    }
  });

  testWidgets(
    'required overlay blocks dismissal, backdrop input and inherited app shortcuts',
    (tester) async {
      var searches = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: _initResponsiveHelper,
            home: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.keyF, control: true):
                    _SearchIntent(),
              },
              child: Actions(
                actions: {
                  _SearchIntent: CallbackAction<_SearchIntent>(
                    onInvoke: (_) {
                      searches++;
                      return null;
                    },
                  ),
                },
                child: WebSignInPreviewGate(
                  location: Uri.parse('/app/likes/week'),
                  loadPreview:
                      () async => WebSignInPreviewData.fromJson(const {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in to explore ChessEver'), findsOneWidget);
      final barrier = tester.widget<ModalBarrier>(
        find.byKey(const ValueKey('web-sign-in-barrier')),
      );
      expect(barrier.dismissible, isFalse);
      expect(find.byType(ExcludeSemantics), findsWidgets);
      expect(find.byType(ExcludeFocus), findsWidgets);
      expect(
        tester
            .widget<DesktopSidebar>(find.byType(DesktopSidebar))
            .readOnlyPreview,
        isTrue,
      );
      await tester.tapAt(const Offset(30, 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(searches, 0);
      expect(find.text('Sign in to explore ChessEver'), findsOneWidget);
      expect(find.text('Continue as guest'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
    },
  );
}
