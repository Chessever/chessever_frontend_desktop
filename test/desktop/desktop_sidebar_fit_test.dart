import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/desktop_chrome_metrics.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_download_button.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/providers/app_version_provider.dart';

/// Trello #1247: on a laptop at Windows 125 % scaling the sidebar's Settings
/// row was cut off at the bottom of the window. These heights are the window
/// heights (logical px) of the laptop setups that card names.
void main() {
  const version = '22.13.6';
  final navRows =
      debugDesktopSidebarLabelsInOrder().length - 1; // Settings is pinned.

  for (final expanded in [false, true]) {
    testWidgets('Download app reuses the desktop page, expanded=$expanded', (
      tester,
    ) async {
      await _pumpSidebar(
        tester,
        height: 760,
        expanded: expanded,
        pro: false,
        web: true,
        onSelect: (_) => fail('Download should open a public page'),
      );
      final button = find.byIcon(DesktopSidebarDownloadButton.icon);
      final container = ProviderScope.containerOf(
        tester.element(button),
        listen: false,
      );
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 250));
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.sitePage);
      expect(container.read(desktopWebLocationProvider), '/desktop');
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 250));
      expect(container.read(desktopTabsProvider).active?.id, tab.id);
    });
  }

  testWidgets(
    'signed-out expanded sidebar shows Sign in at the top-left corner',
    (tester) async {
      var opened = 0;
      await _pumpSidebar(
        tester,
        height: 760,
        expanded: true,
        pro: false,
        web: true,
        webVisitor: true,
        onOpenUserProfile: () => opened++,
        onSelect: (_) {},
      );
      final signIn = find.text('Sign in');
      expect(signIn, findsOneWidget);
      expect(find.text('Continue as guest'), findsNothing);
      final signInRect = tester.getRect(signIn);
      final toggleRect = tester.getRect(
        find.byType(DesktopSidebarToggleButton),
      );
      expect(signInRect.top, lessThan(kDesktopChromeBarHeight));
      expect(signInRect.right, lessThan(toggleRect.left));
      await tester.tap(signIn);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(opened, 1);
    },
  );

  testWidgets(
    'signed-in sidebar places profile avatar in header when expanded and top rail when collapsed',
    (tester) async {
      var opened = 0;
      await _pumpSidebar(
        tester,
        height: 728,
        expanded: true,
        pro: false,
        web: true,
        onOpenUserProfile: () => opened++,
        onSelect: (_) {},
      );
      final expandedProfile = find.byType(DesktopUserProfileButton);
      expect(expandedProfile, findsOneWidget);
      final headerProfileRect = tester.getRect(expandedProfile);
      final toggleRect = tester.getRect(
        find.byType(DesktopSidebarToggleButton),
      );
      expect(
        headerProfileRect.bottom,
        lessThanOrEqualTo(kDesktopChromeBarHeight),
      );
      expect(headerProfileRect.right, lessThan(toggleRect.left));
      await tester.tap(expandedProfile);
      await tester.pump(const Duration(milliseconds: 250));
      expect(opened, 1);

      // Collapsed rail keeps the profile action in the top of the rail without
      // clipping Settings or the version footer on a 728 px laptop window.
      await _pumpSidebar(
        tester,
        height: 728,
        expanded: false,
        pro: false,
        web: true,
        onOpenUserProfile: () => opened++,
        onSelect: (_) {},
      );
      final collapsedProfile = find.byType(DesktopUserProfileButton);
      expect(collapsedProfile, findsOneWidget);
      expect(
        tester.getRect(collapsedProfile).top,
        greaterThanOrEqualTo(kDesktopChromeBarHeight),
      );
      expect(
        tester.getRect(find.text('v$version')).bottom,
        lessThanOrEqualTo(728),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapsed signed-out sidebar exposes compact Sign in icon without overflow',
    (tester) async {
      var opened = 0;
      await _pumpSidebar(
        tester,
        height: 640,
        expanded: false,
        pro: false,
        web: true,
        webVisitor: true,
        onOpenUserProfile: () => opened++,
        onSelect: (_) {},
      );
      final signInIcon = find.byIcon(Icons.login_rounded);
      expect(signInIcon, findsOneWidget);
      expect(
        tester.getRect(find.text('v$version')).bottom,
        lessThanOrEqualTo(640),
      );
      await tester.tap(signInIcon);
      await tester.pump(const Duration(milliseconds: 250));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    },
  );

  const windowHeights = <String, double>{
    '1920x1080 at 100 % maximized': 1040,
    '1920x1080 at 125 % maximized': 826,
    'reported laptop window (screenshot at 125 %)': 752,
    '1366x768 at 100 % maximized': 728,
    '1920x1080 at 150 % maximized': 688,
    '1920x1080 at 150 % default window': 640,
    'shorter than any tier': 560,
  };

  group('desktopSidebarDensityFor', () {
    DesktopSidebarDensity densityAt(double windowHeight, {required bool pro}) =>
        desktopSidebarDensityFor(
          bodyHeight: windowHeight - kDesktopChromeBarHeight,
          navRows: navRows,
          showPremium: !pro,
        );

    double slackAt(double windowHeight, {required bool pro}) =>
        windowHeight -
        kDesktopChromeBarHeight -
        densityAt(
          windowHeight,
          pro: pro,
        ).bodyExtent(navRows: navRows, showPremium: !pro);

    test('keeps the designed 44 px rows when the window is tall enough', () {
      expect(densityAt(1040, pro: false), DesktopSidebarDensity.regular);
      expect(densityAt(1040, pro: true), DesktopSidebarDensity.regular);
      // 2560x1440 at 150 % maximized.
      expect(densityAt(912, pro: true), DesktopSidebarDensity.regular);
    });

    test('tightens rows on laptop heights instead of clipping', () {
      for (final windowHeight in [826.0, 752.0, 728.0, 688.0, 640.0]) {
        for (final pro in [false, true]) {
          final density = densityAt(windowHeight, pro: pro);
          final reason = '$windowHeight px, ${pro ? 'Pro' : 'free'}';
          final regular = DesktopSidebarDensity.regular;
          final fits =
              regular.bodyExtent(navRows: navRows, showPremium: !pro) <=
              windowHeight - kDesktopChromeBarHeight;
          if (fits) {
            expect(density, regular, reason: reason);
          } else {
            expect(
              density.rowHeight,
              lessThan(regular.rowHeight),
              reason: reason,
            );
          }
          expect(
            slackAt(windowHeight, pro: pro),
            greaterThanOrEqualTo(0),
            reason: reason,
          );
        }
      }
    });

    test('the web Download app button tightens rows instead of clipping', () {
      for (final windowHeight in [826.0, 752.0, 728.0, 688.0, 640.0]) {
        for (final pro in [false, true]) {
          final bodyHeight = windowHeight - kDesktopChromeBarHeight;
          final density = desktopSidebarDensityFor(
            bodyHeight: bodyHeight,
            navRows: navRows,
            showPremium: !pro,
            showDownload: true,
          );
          final extent = density.bodyExtent(
            navRows: navRows,
            showPremium: !pro,
            showDownload: true,
          );
          if (density != DesktopSidebarDensity.tightest) {
            expect(extent, lessThanOrEqualTo(bodyHeight));
          }
          expect(
            density.rowHeight,
            lessThanOrEqualTo(densityAt(windowHeight, pro: pro).rowHeight),
          );
        }
      }
    });

    test('taller windows never get shorter rows', () {
      for (final pro in [false, true]) {
        var previous = 0.0;
        for (var height = 520.0; height <= 1100; height++) {
          final rowHeight = densityAt(height, pro: pro).rowHeight;
          expect(rowHeight, greaterThanOrEqualTo(previous));
          previous = rowHeight;
        }
      }
    });

    test('tightened rows fill the rail instead of leaving a gap', () {
      for (final pro in [false, true]) {
        for (var height = 520.0; height <= 1100; height++) {
          final density = densityAt(height, pro: pro);
          final slack = slackAt(height, pro: pro);
          if (density == DesktopSidebarDensity.regular || slack < 0) continue;
          // One pixel more per row costs ~17 px; the 1 to 2 px row gap step
          // at 40 px rows costs up to one regular row. The leftover never
          // exceeds that.
          expect(
            slack,
            lessThanOrEqualTo(DesktopSidebarDensity.regular.rowExtent),
            reason: '$height px',
          );
        }
      }
    });
  });

  for (final MapEntry(key: setup, value: height) in windowHeights.entries) {
    for (final expanded in [false, true]) {
      for (final pro in [false, true]) {
        for (final web in [false, true]) {
          final state =
              '${expanded ? 'expanded' : 'collapsed'}, ${pro ? 'Pro' : 'free'}'
              '${web ? ', web' : ''}';
          testWidgets('$setup ($state): Settings and footer stay whole', (
            tester,
          ) async {
            final selected = <DesktopPane>[];
            await _pumpSidebar(
              tester,
              height: height,
              expanded: expanded,
              pro: pro,
              web: web,
              onSelect: selected.add,
            );

            expect(tester.takeException(), isNull);

            final settings = find.byIcon(Icons.settings_outlined);
            expect(settings, findsOneWidget);
            final settingsRect = tester.getRect(settings);
            expect(settingsRect.top, greaterThanOrEqualTo(0));
            expect(settingsRect.bottom, lessThanOrEqualTo(height));

            final versionRect = tester.getRect(find.text('v$version'));
            expect(versionRect.bottom, lessThanOrEqualTo(height));
            expect(versionRect.top, greaterThan(settingsRect.bottom));

            for (final icon in [Icons.help_outline, Icons.feedback_outlined]) {
              final button = find.byIcon(icon).hitTestable();
              expect(button, findsOneWidget);
              final rect = tester.getRect(button);
              expect(rect.top, greaterThan(settingsRect.bottom));
              if (expanded) {
                expect(rect.left, greaterThanOrEqualTo(versionRect.right));
                expect(rect.center.dy, closeTo(versionRect.center.dy, 1));
              } else {
                expect(rect.bottom, lessThan(versionRect.top));
              }
            }

            if (!pro) {
              final premium = find.byIcon(Icons.workspace_premium_rounded);
              expect(premium, findsOneWidget);
              expect(
                tester.getRect(premium).bottom,
                lessThan(settingsRect.top),
              );
            }

            // The web build's Download app button sits between Get Premium
            // and Settings, whole, and never on the desktop builds.
            final download = find.byIcon(DesktopSidebarDownloadButton.icon);
            if (web) {
              expect(download, findsOneWidget);
              final downloadRect = tester.getRect(download);
              expect(downloadRect.bottom, lessThan(settingsRect.top));
              if (!pro) {
                expect(
                  downloadRect.top,
                  greaterThan(
                    tester
                        .getRect(find.byIcon(Icons.workspace_premium_rounded))
                        .bottom,
                  ),
                );
              }
              expect(
                find.text(DesktopSidebarDownloadButton.label),
                expanded ? findsOneWidget : findsNothing,
              );
            } else {
              expect(download, findsNothing);
            }

            await tester.tap(settings);
            await tester.pumpAndSettle();
            expect(selected, [DesktopPane.settings]);

            final nav = _navScrollPosition(tester);
            final bodyHeight = height - kDesktopChromeBarHeight;
            final fitsWithoutScrolling =
                bodyHeight >=
                DesktopSidebarDensity.tightest.bodyExtent(
                  navRows:
                      debugDesktopSidebarLabelsInOrder()
                          .where((label) => label != 'Settings')
                          .length,
                  showPremium: true,
                  showDownload: web,
                  collapsed: !expanded,
                );
            if (fitsWithoutScrolling) {
              expect(nav.maxScrollExtent, 0);
            } else {
              expect(nav.maxScrollExtent, greaterThan(0));
            }

            expect(find.byIcon(Icons.inbox_outlined), findsNothing);
            // The last nav row is always reachable, scrolling if it must.
            await tester.scrollUntilVisible(
              find.byIcon(Icons.sports_esports_outlined),
              40,
              scrollable: find.descendant(
                of: find.byKey(const ValueKey('desktop-sidebar-nav-scroll')),
                matching: find.byType(Scrollable),
              ),
            );
            final lastRow = tester.getRect(
              find.byIcon(Icons.sports_esports_outlined),
            );
            expect(lastRow.bottom, lessThanOrEqualTo(settingsRect.top));
          });
        }
      }
    }
  }

  testWidgets(
    'Creators sits between Events and Rankings with support in the footer',
    (tester) async {
      var helpOpened = false;
      await _pumpSidebar(
        tester,
        onHowToUse: () => helpOpened = true,
        height: 1000,
        expanded: true,
        pro: true,
        onSelect: (_) {},
      );
      expect(find.text('Premium').hitTestable(), findsOneWidget);
      expect(find.text('Creators').hitTestable(), findsOneWidget);
      expect(
        find.byIcon(Icons.ondemand_video_outlined).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Watch'), findsNothing);
      expect(find.text('Chess Creators'), findsNothing);
      expect(find.text('Botvinnik'), findsNothing);
      expect(find.byIcon(Icons.forum_outlined), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(find.text('News'), findsNothing);
      expect(find.text('More'), findsNothing);
      final creatorsRect = tester.getRect(find.text('Creators'));
      expect(
        creatorsRect.top,
        greaterThan(tester.getRect(find.text('Events')).bottom),
      );
      expect(
        creatorsRect.bottom,
        lessThan(tester.getRect(find.text('Rankings')).top),
      );

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pumpAndSettle();
      expect(helpOpened, isTrue);
      await tester.tap(find.text('Creators'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DesktopSidebar)),
      );
      expect(
        container.read(desktopTabsProvider).active?.title,
        'Chess Creators',
      );

      await tester.tap(find.text('Premium'));
      await tester.pumpAndSettle();
      expect(container.read(desktopTabsProvider).active?.title, 'Premium');
      await tester.pump(const Duration(milliseconds: 250));
    },
  );

  testWidgets('a pane selected off-screen scrolls into view', (tester) async {
    await _pumpSidebar(
      tester,
      height: 400,
      expanded: true,
      pro: false,
      onSelect: (_) {},
    );
    final play = find.byIcon(Icons.sports_esports_outlined);
    final viewport = tester.getRect(
      find.byKey(const ValueKey('desktop-sidebar-nav-scroll')),
    );
    expect(tester.getRect(play).bottom, greaterThan(viewport.bottom));
    // Rows continue below: only the bottom edge fades.
    expect(_edgeFadeOpacities(tester), [0, 1]);

    await _pumpSidebar(
      tester,
      height: 400,
      expanded: true,
      pro: false,
      current: DesktopPane.play,
      onSelect: (_) {},
    );

    final playRect = tester.getRect(play);
    expect(playRect.top, greaterThanOrEqualTo(viewport.top));
    expect(playRect.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(_edgeFadeOpacities(tester).first, 1);
  });

  testWidgets('a tall window shows no scroll fade', (tester) async {
    await _pumpSidebar(
      tester,
      height: 1040,
      expanded: true,
      pro: false,
      onSelect: (_) {},
    );
    expect(_edgeFadeOpacities(tester), [0, 0]);
  });
}

/// Opacity of the nav viewport's [top, bottom] scroll fades.
List<double> _edgeFadeOpacities(WidgetTester tester) {
  final fades = tester.widgetList<AnimatedOpacity>(
    find.byWidgetPredicate(
      (widget) =>
          widget is AnimatedOpacity &&
          widget.child is DecoratedBox &&
          switch ((widget.child! as DecoratedBox).decoration) {
            BoxDecoration(:final gradient) => gradient != null,
            _ => false,
          },
    ),
  );
  return [for (final fade in fades) fade.opacity];
}

ScrollPosition _navScrollPosition(WidgetTester tester) {
  final state = tester.state<ScrollableState>(
    find.descendant(
      of: find.byKey(const ValueKey('desktop-sidebar-nav-scroll')),
      matching: find.byType(Scrollable),
    ),
  );
  return state.position;
}

Future<void> _pumpSidebar(
  WidgetTester tester, {
  required double height,
  required bool expanded,
  required bool pro,
  bool web = false,
  bool webVisitor = false,
  VoidCallback? onOpenUserProfile,
  VoidCallback? onHowToUse,
  DesktopPane? current,
  required void Function(DesktopPane pane) onSelect,
}) async {
  tester.view.physicalSize = Size(800, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appVersionProvider.overrideWith((ref) async => '22.13.6'),
        inboxHasUnreadProvider.overrideWithValue(false),
        botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
        webVisitorProvider.overrideWithValue(webVisitor),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: height,
              child: DesktopSidebar(
                current: current,
                expanded: expanded,
                onSelect: (pane, {required inNewTab}) => onSelect(pane),
                feedbackScreenshotKey: GlobalKey(),
                onToggleExpanded: () {},
                onSearch: () {},
                onHowToUse: onHowToUse ?? () {},
                onOpenUserProfile: onOpenUserProfile,
                loadEntitlement:
                    () async =>
                        pro ? const EntitlementSnapshot(isActive: true) : null,
                showDownloadButton: web,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _BotvinnikOn extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}
