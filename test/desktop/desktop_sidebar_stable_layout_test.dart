import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/desktop_chrome_metrics.dart';
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/widgets/desktop_sidebar_download_button.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/host_platform.dart';

/// Collapsing or expanding the sidebar animates its width and nothing else:
/// every icon, the account avatar, the active pill and the footer keep the
/// same global position, before, during and after the animation.
void main() {
  for (final visitor in [false, true]) {
    testWidgets('every sidebar icon keeps its position when the rail toggles'
        '${visitor ? ' (visitor)' : ''}', (tester) async {
      final host = await _pumpHost(tester, visitor: visitor);
      final expanded = _measure(tester, visitor: visitor);

      host.currentState!.toggle();
      // Mid-animation: the rail is between 72 and 240 px.
      await tester.pump();
      await tester.pump(DesktopSidebar.animationDuration ~/ 2);
      final railWidth = tester.getSize(find.byType(DesktopSidebar)).width;
      expect(railWidth, greaterThan(DesktopSidebar.collapsedWidth));
      expect(railWidth, lessThan(DesktopSidebar.expandedWidth));
      _expectSame(_measure(tester, visitor: visitor), expanded, 'mid-way');

      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(DesktopSidebar)).width,
        DesktopSidebar.collapsedWidth,
      );
      final collapsed = _measure(tester, visitor: visitor);
      _expectSame(collapsed, expanded, 'collapsed');

      // Every icon sits on the collapsed rail's centre line.
      for (final MapEntry(:key, :value) in collapsed.entries) {
        if (key.startsWith('icon:') || key == 'account') {
          expect(value.center.dx, 36, reason: key);
        }
      }

      host.currentState!.toggle();
      await tester.pumpAndSettle();
      _expectSame(_measure(tester, visitor: visitor), expanded, 'reopened');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reduced motion toggles the rail without animating', (
    tester,
  ) async {
    final host = await _pumpHost(tester, reduceMotion: true);
    host.currentState!.toggle();
    await tester.pump();
    expect(
      tester.getSize(find.byType(DesktopSidebar)).width,
      DesktopSidebar.collapsedWidth,
    );
  });
}

void _expectSame(
  Map<String, Rect> actual,
  Map<String, Rect> expected,
  String state,
) {
  expect(actual.keys, unorderedEquals(expected.keys), reason: state);
  for (final MapEntry(:key, :value) in expected.entries) {
    final rect = actual[key]!;
    if (key.startsWith('pill:')) {
      // The pill's width animates; its left edge, top and height do not.
      expect(rect.left, value.left, reason: '$state $key left');
      expect(rect.top, value.top, reason: '$state $key top');
      expect(rect.height, value.height, reason: '$state $key height');
    } else {
      expect(rect, value, reason: '$state $key');
    }
  }
}

Map<String, Rect> _measure(WidgetTester tester, {required bool visitor}) {
  final rects = <String, Rect>{};
  for (final label in debugDesktopSidebarLabelsInOrder()) {
    final icon = find.byKey(ValueKey('desktop-sidebar-icon:$label'));
    expect(icon, findsOneWidget, reason: label);
    rects['icon:$label'] = tester.getRect(icon);
  }
  // The active row's pill.
  rects['pill:Events'] = tester.getRect(
    find
        .ancestor(
          of: find.byKey(const ValueKey('desktop-sidebar-icon:Events')),
          matching: find.byType(Container),
        )
        .first,
  );
  rects['account'] = tester.getRect(
    visitor ? find.byIcon(Icons.login_rounded) : find.byType(DesktopUserAvatar),
  );
  rects['icon:premium'] = tester.getRect(
    find.byIcon(Icons.workspace_premium_rounded),
  );
  rects['icon:download'] = tester.getRect(
    find.byIcon(DesktopSidebarDownloadButton.icon),
  );
  rects['help'] = tester.getRect(find.byIcon(DesktopNavIcons.howToUse));
  rects['feedback'] = tester.getRect(find.byIcon(Icons.feedback_outlined));
  // The macOS app draws the collapsed rail's toggle in the tab strip, beside
  // the traffic lights; everywhere else it stays in the header.
  if (!hostIsMacOS) {
    rects['toggle'] = tester.getRect(find.byType(DesktopSidebarToggleButton));
  }
  return rects;
}

Future<GlobalKey<_HostState>> _pumpHost(
  WidgetTester tester, {
  bool visitor = false,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey<_HostState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appVersionProvider.overrideWith((ref) async => '23.15.37'),
        inboxHasUnreadProvider.overrideWithValue(false),
        botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
        webVisitorProvider.overrideWithValue(visitor),
        subscriptionProvider.overrideWith(
          (ref) => SubscriptionNotifier.stub(SubscriptionState()),
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(1440, 900),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(body: _Host(key: key)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // The header band sits above the rows on both widths.
  expect(
    tester.getRect(find.byType(DesktopSidebarToggleButton)).bottom,
    lessThanOrEqualTo(kDesktopChromeBarHeight),
  );
  return key;
}

class _Host extends StatefulWidget {
  const _Host({super.key});

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _expanded = true;

  void toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      height: 900,
      child: DesktopSidebar(
        current: DesktopPane.events,
        expanded: _expanded,
        onSelect: (_, {required inNewTab}) {},
        feedbackScreenshotKey: GlobalKey(),
        onToggleExpanded: toggle,
        onSearch: () {},
        onHowToUse: () {},
        onOpenUserProfile: () {},
        showDownloadButton: true,
      ),
    ),
  );
}

class _BotvinnikOn extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}
