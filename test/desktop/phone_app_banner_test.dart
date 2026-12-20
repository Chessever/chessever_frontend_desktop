import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/shell/phone_app_banner.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart'
    show botvinnikDockVisibleProvider;
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/phone_screenshots.dart';

const ratings = (ios: 5.0, android: 4.8);
const delay = Duration(seconds: 45);

void main() {
  test('only mobile stores and browsing destinations qualify', () {
    expect(
      mobileAppDestination(TargetPlatform.iOS)?.toString(),
      'https://apps.apple.com/app/id6752567269',
    );
    expect(
      mobileAppDestination(TargetPlatform.android)?.queryParameters['id'],
      'com.chessEver.app',
    );
    expect(mobileAppDestination(TargetPlatform.macOS), isNull);
    for (final page in [TabKind.board, TabKind.play, TabKind.library, null]) {
      expect(appOfferPage(page), isFalse);
    }
    for (final page in [
      TabKind.events,
      TabKind.rankings,
      TabKind.playerProfile,
      TabKind.tournamentDetail,
    ]) {
      expect(appOfferPage(page), isTrue);
    }
  });

  testWidgets('only visible Home docks are eligible for an impression', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        webVisitorProvider.overrideWithValue(true),
        botvinnikDockVisibleProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    final category = container.read(selectedGroupCategoryProvider.notifier);
    final search = container.read(desktopGlobalSearchQueryProvider.notifier);
    category.state = GroupEventCategory.forYou;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 664)),
          child: PhoneWorkspaceColumn(
            tabs: DesktopTabsState(tabs: [], activeId: null),
            compact: true,
            keyboardVisible: false,
            children: [],
          ),
        ),
      ),
    );
    TabKind? page() =>
        tester.widget<PhoneAppOfferHost>(find.byType(PhoneAppOfferHost)).page;
    expect(page(), TabKind.tournaments);
    search.state = 'Wesley';
    await tester.pump();
    expect(page(), isNull);
    category.state = GroupEventCategory.past;
    search.state = null;
    await tester.pump();
    expect(page(), isNull);
    category.state = GroupEventCategory.forYou;
    await tester.pump();
    expect(page(), TabKind.tournaments);
  });

  final get = find.byKey(const ValueKey('phone-get-app'));
  final close = find.byKey(const ValueKey('phone-close-app-offer'));
  final dock = find.byKey(const ValueKey('phone-dock-Home'));
  final stars = find.descendant(
    of: find.byType(PhoneAppBanner),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is DesktopIcon && widget.assetPath == SvgAsset.starFilledIcon,
    ),
  );
  Widget buttons() => PhoneDock(
    section: PhoneDockSection.home,
    onHome: () {},
    onEvents: () {},
    onBotvinnik: () {},
    onProfile: () {},
  );
  Future<void> mount(
    WidgetTester tester, {
    double width = 390,
    double height = 664,
    double scale = 1,
    TargetPlatform platform = TargetPlatform.android,
    bool allow = true,
    Future<AppStoreRatings> Function()? load,
    List<DateTime>? deadlines,
    List<String>? events,
    List<(String, String, String)>? tracked,
    List<String>? shown,
    List<Uri>? links,
    ValueNotifier<TabKind?>? page,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final current = page ?? ValueNotifier<TabKind?>(TabKind.tournaments);
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    if (shots != null) await tester.runAsync(loadPhoneFonts);
    await tester.pumpWidget(
      ProviderScope(
        child: WidgetsApp(
          color: kBackgroundColor,
          builder:
              (context, _) => FTheme(
                data: FThemes.zinc.dark,
                child: RepaintBoundary(
                  key: phoneShotKey,
                  child: ColoredBox(
                    color: kBackgroundColor,
                    child: Builder(
                      builder:
                          (context) => MediaQuery(
                            data: MediaQuery.of(
                              context,
                            ).copyWith(textScaler: TextScaler.linear(scale)),
                            child: ValueListenableBuilder(
                              valueListenable: current,
                              builder:
                                  (context, kind, child) => PhoneAppOfferHost(
                                    page: kind,
                                    canShow: (_) => allow,
                                    now: tester.binding.clock.now,
                                    snooze: (date) => deadlines?.add(date),
                                    lastMessage: () => shown?.lastOrNull,
                                    rememberMessage: (id) => shown?.add(id),
                                    track: (event, variant, platform) {
                                      events?.add(event);
                                      tracked?.add((event, variant, platform));
                                    },
                                    openStore: (url) async {
                                      links?.add(url);
                                      return true;
                                    },
                                    ratings: load ?? () async => ratings,
                                    child:
                                        kind == TabKind.tournaments
                                            ? PhoneWebHome(
                                              today: ListView.builder(
                                                itemCount: 40,
                                                padding: const EdgeInsets.only(
                                                  bottom:
                                                      PhoneWebHome
                                                          .todayBottomPadding,
                                                ),
                                                itemBuilder:
                                                    (context, i) => SizedBox(
                                                      height: 76,
                                                      child: Text('Event $i'),
                                                    ),
                                              ),
                                              space: const Text('Space'),
                                              discovery: const Text('Discover'),
                                              onTodayTop: () {},
                                              onSearch: () {},
                                              onLiveFirst: () {},
                                              dockBuilder: (_) => buttons(),
                                            )
                                            : Column(
                                              children: [
                                                const Expanded(
                                                  child: SizedBox.expand(),
                                                ),
                                                const PhoneAppOfferSlot(
                                                  home: false,
                                                ),
                                                buttons(),
                                              ],
                                            ),
                                  ),
                            ),
                          ),
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'one message per eligible visit, with the same ID on every action',
    (tester) async {
      final shown = <String>['never_miss_move'];
      final tracked = <(String, String, String)>[];
      final links = <Uri>[];
      for (final (i, message)
          in [...PhoneAppMessage.values, PhoneAppMessage.better].indexed) {
        final page = ValueNotifier<TabKind?>(TabKind.rankings);
        final click = i.isOdd;
        final platform = click ? TargetPlatform.iOS : TargetPlatform.android;
        final device = click ? 'ios' : 'android';
        await mount(
          tester,
          page: page,
          shown: shown,
          tracked: tracked,
          platform: platform,
          links: links,
        );
        await tester.pump(const Duration(seconds: 44));
        expect(shown, hasLength(i + 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text(message.label), findsOneWidget);
        expect(shown.last, message.id);
        expect(tracked.last, ('impression', message.id, device));
        page.value = TabKind.tournaments;
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 9));
        expect(find.text(message.label), findsOneWidget);
        expect(shown, hasLength(i + 2));
        await tester.tap(click ? get : close);
        await tester.pumpAndSettle();
        expect(tracked.last, (click ? 'click' : 'dismiss', message.id, device));
        expect(tracked, hasLength((i + 1) * 2));
        await tester.pumpWidget(const SizedBox.shrink());
        page.dispose();
      }
      expect(
        links.map((uri) => uri.toString()),
        everyElement('https://apps.apple.com/app/id6752567269'),
      );
    },
  );

  testWidgets(
    'an ineligible visit does not advance the message or record an impression',
    (tester) async {
      final tracked = <(String, String, String)>[];
      final shown = <String>['better_in_app'];
      await mount(tester, allow: false, tracked: tracked, shown: shown);
      await tester.pump(const Duration(minutes: 2));
      expect(shown, ['better_in_app']);
      expect(tracked, isEmpty);
    },
  );

  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('at $width the app offer clears Search, Live and the dock', (
      tester,
    ) async {
      final deadlines = <DateTime>[];
      final events = <String>[];
      await mount(
        tester,
        width: width,
        height: width == 320 ? 568 : 664,
        deadlines: deadlines,
        events: events,
        shown: ['better_in_app'],
      );
      await tester.pump(const Duration(seconds: 44));
      expect(get, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(events, ['impression']);
      expect(
        deadlines.single.difference(tester.binding.clock.now()).inHours,
        23,
      );
      expect(get.hitTestable(), findsOneWidget);
      expect(find.text(PhoneAppMessage.alerts.label), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      expect(dock.hitTestable(), findsOneWidget);
      expect(find.text('5.0'), findsOneWidget);
      expect(find.text('4.8'), findsOneWidget);
      expect(stars, findsNWidgets(2));
      final banner = find.byType(PhoneAppBanner);
      expect(
        tester.getBottomLeft(banner).dy,
        lessThanOrEqualTo(tester.getTopLeft(dock).dy),
      );
      expect(
        tester
            .getBottomLeft(find.byKey(const ValueKey('phone-home-search')))
            .dy,
        lessThan(tester.getTopLeft(banner).dy),
      );
      final shots = Platform.environment['PHONE_SHOTS_DIR'];
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'banner-${width.toInt()}');
      }
      final now = tester.binding.clock.now();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(events, ['impression', 'dismiss']);
      expect(deadlines.last.difference(now), const Duration(days: 7));
      expect(get, findsNothing);
      expect(dock.hitTestable(), findsOneWidget);
    });
  }

  testWidgets(
    'Home waits for scrolling to stop and reclaims the full page when the dock slides away',
    (tester) async {
      await mount(tester);
      final list = find.byType(ListView);
      final fullHeight = tester.getSize(list).height;
      await tester.pump(const Duration(milliseconds: 44800));
      await tester.drag(list, const Offset(0, -130));
      await tester.pump(const Duration(milliseconds: 300));
      expect(get, findsNothing);
      final top = tester.getTopLeft(list);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final initial = tester.getRect(list);
      await tester.pump(const Duration(milliseconds: 75));
      expect(tester.getRect(list), initial);
      await tester.pumpAndSettle();
      expect(get.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(list), top);
      expect(tester.getRect(list), initial);
      expect(tester.getSize(list).height, lessThan(fullHeight));
      await tester.drag(list, const Offset(0, -125));
      await tester.pumpAndSettle();
      expect(get.hitTestable(), findsNothing);
      expect(tester.getSize(list).height, fullHeight);
      await tester.dragFrom(const Offset(90, 640), const Offset(0, 70));
      await tester.pumpAndSettle();
      expect(get.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(tester.getSize(list).height, fullHeight);
    },
  );

  testWidgets(
    'background time and keyboard time do not count toward the offer',
    (tester) async {
      await mount(tester);
      await tester.pump(const Duration(seconds: 20));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(minutes: 2));
      expect(get, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.viewInsets = const FakeViewPadding(bottom: 210);
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(get, findsNothing);
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(seconds: 24));
      expect(get, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(get.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('quiet period survives browsing changes and pauses on boards', (
    tester,
  ) async {
    final page = ValueNotifier<TabKind?>(TabKind.rankings);
    final links = <Uri>[];
    await mount(tester, platform: TargetPlatform.iOS, page: page, links: links);
    await tester.pump(const Duration(seconds: 20));
    page.value = TabKind.board;
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    expect(get, findsNothing);
    page.value = TabKind.events;
    await tester.pump();
    await tester.pump(const Duration(seconds: 24));
    expect(get, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(get);
    // The offer is removed immediately. Allow Forui's press timer to finish.
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(links.single.host, 'apps.apple.com');
    expect(get, findsNothing);
  });
  testWidgets('snoozed, short or desktop browsers never request scores', (
    tester,
  ) async {
    var requests = 0;
    for (final (platform, height, allow) in [
      (TargetPlatform.android, 664.0, false),
      (TargetPlatform.iOS, 470.0, true),
      (TargetPlatform.windows, 800.0, true),
    ]) {
      await mount(
        tester,
        platform: platform,
        height: height,
        allow: allow,
        load: () async {
          requests++;
          return ratings;
        },
      );
      await tester.pump(const Duration(minutes: 2));
      expect(get, findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
    expect(requests, 0);
  });
  testWidgets('old request cannot display on a board', (tester) async {
    final pending = Completer<AppStoreRatings>();
    final page = ValueNotifier<TabKind?>(TabKind.events);
    final shown = <String>[];
    await mount(tester, page: page, load: () => pending.future, shown: shown);
    await tester.pump(delay);
    page.value = TabKind.board;
    await tester.pump();
    pending.complete(ratings);
    await tester.pumpAndSettle();
    expect(get, findsNothing);
    expect(shown, isEmpty);
  });
  testWidgets('missing scores stay blank and the offer retires automatically', (
    tester,
  ) async {
    await mount(
      tester,
      load: () async => throw TimeoutException('stores unavailable'),
    );
    await tester.pump(delay);
    await tester.pumpAndSettle();
    expect(get, findsOneWidget);
    expect(stars, findsNothing);
    await tester.pump(const Duration(seconds: 23));
    await tester.pumpAndSettle();
    expect(get, findsNothing);
  });
  testWidgets('one store and enlarged text still leave a usable Android link', (
    tester,
  ) async {
    final links = <Uri>[];
    await mount(
      tester,
      width: 320,
      height: 568,
      scale: 1.4,
      links: links,
      load: () async => (ios: null, android: 4.8),
    );
    await tester.pump(delay);
    await tester.pumpAndSettle();
    expect(find.text('4.8'), findsOneWidget);
    expect(find.text('5.0'), findsNothing);
    expect(stars, findsOneWidget);
    await tester.tap(get);
    await tester.pumpAndSettle();
    expect(links.single.host, 'play.google.com');
  });
}
