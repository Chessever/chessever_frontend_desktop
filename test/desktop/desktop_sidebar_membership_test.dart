import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/providers/app_version_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

/// Membership is the window's, not a widget's. The sidebar and every gate read
/// the one root [subscriptionProvider], so signing in after the shell mounted
/// (popup OAuth on the web, loopback on desktop), switching account, signing
/// out and a lapse all show at once, with no reload.
///
/// Production feedback, 23.18.1 web: a member saw "Get Premium" on the web and
/// desktop although the phone purchase was active on the same account. The
/// sidebar had checked membership once, when it was first built.
void main() {
  testWidgets('a late sign-in unlocks the sidebar and the gates', (
    tester,
  ) async {
    final backend = _Backend(account: null);
    final container = await _pumpShell(tester, backend);

    expect(_getPremium, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.premiumRequired);
    expect(backend.requests, isEmpty, reason: 'nobody to check yet');

    backend.signIn(_member);
    await tester.pump();
    expect(backend.requests, hasLength(1));
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();

    expect(_getPremium, findsNothing);
    expect(_premiumRow, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.allowed);
  });

  testWidgets('an account switch shows the new account, never the old one', (
    tester,
  ) async {
    final backend = _Backend(account: _member);
    final container = await _pumpShell(tester, backend);
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();
    expect(_premiumRow, findsOneWidget);

    // The member's re-check is still in flight when the free account signs in.
    unawaited(
      container
          .read(subscriptionProvider.notifier)
          .refresh()
          .catchError((_) {}),
    );
    await tester.pump();
    final memberCheck = backend.requests.last;

    backend.signIn(_free);
    await tester.pumpAndSettle();
    expect(_getPremium, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.checking);

    // The member's late answer must not land on the free account.
    memberCheck.complete(_active(backend.clock));
    await tester.pumpAndSettle();
    expect(_getPremium, findsOneWidget);

    backend.requests.last.complete(const EntitlementSnapshot(isActive: false));
    await tester.pumpAndSettle();
    expect(_getPremium, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.premiumRequired);
  });

  testWidgets('signing out locks the sidebar and the gates', (tester) async {
    final backend = _Backend(account: _member);
    final container = await _pumpShell(tester, backend);
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();
    expect(_premiumRow, findsOneWidget);

    backend.signIn(null);
    await tester.pumpAndSettle();

    expect(_getPremium, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.premiumRequired);
  });

  testWidgets('a lapse locks the sidebar at the expiry', (tester) async {
    final backend = _Backend(account: _member);
    final container = await _pumpShell(tester, backend);
    backend.requests.last.complete(
      _active(backend.clock, term: const Duration(minutes: 10)),
    );
    await tester.pumpAndSettle();
    expect(_premiumRow, findsOneWidget);

    backend.clock = backend.clock.add(const Duration(minutes: 10));
    await tester.pump(const Duration(minutes: 10));
    expect(_getPremium, findsOneWidget);
    expect(backend.requests, hasLength(2), reason: 're-checked at expiry');

    backend.requests.last.complete(const EntitlementSnapshot(isActive: false));
    await tester.pumpAndSettle();
    expect(_getPremium, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.premiumRequired);
  });

  testWidgets('coming back to the app re-checks the membership', (
    tester,
  ) async {
    final backend = _Backend(account: _member);
    final container = await _pumpShell(tester, backend);
    backend.requests.last.complete(const EntitlementSnapshot(isActive: false));
    await tester.pumpAndSettle();
    expect(_getPremium, findsOneWidget);

    // Bought on the phone while this window was in the background.
    backend.clock = backend.clock.add(const Duration(minutes: 2));
    backend.resumes.add(null);
    await tester.pump();
    expect(backend.requests, hasLength(2));
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();

    expect(_premiumRow, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.allowed);
  });

  testWidgets('a failed check is retried when the session refreshes', (
    tester,
  ) async {
    final backend = _Backend(account: _member);
    final container = await _pumpShell(tester, backend);
    backend.requests.last.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(_premiumAccess(container), DesktopAccess.temporarilyUnavailable);

    // Token refresh: the same account again.
    backend.signIn(_member);
    await tester.pump();
    expect(backend.requests, hasLength(2));
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();

    expect(_premiumRow, findsOneWidget);
    expect(_premiumAccess(container), DesktopAccess.allowed);
  });

  testWidgets('a read-only preview always shows the disabled Get Premium', (
    tester,
  ) async {
    final backend = _Backend(account: _member);
    await _pumpShell(tester, backend, readOnlyPreview: true);
    backend.requests.last.complete(_active(backend.clock));
    await tester.pumpAndSettle();

    expect(_getPremium, findsOneWidget);
  });
  test('a picture in picture notifier never replaces the main one', () {
    final backend = _Backend(account: null);
    final mainWindow = DesktopSubscriptionNotifier(
      dependencies: backend.deps(),
    );
    final pip = DesktopSubscriptionNotifier(
      dependencies: backend.deps(),
      registerAsCurrent: false,
    );
    expect(DesktopSubscriptionNotifier.current, same(mainWindow));
    pip.dispose();
    expect(DesktopSubscriptionNotifier.current, same(mainWindow));
    mainWindow.dispose();
    expect(DesktopSubscriptionNotifier.current, isNull);

    // A detached desktop board has its own engine: it is the only one there.
    final board = DesktopSubscriptionNotifier(
      dependencies: backend.deps(),
      registerAsCurrent: false,
    );
    expect(DesktopSubscriptionNotifier.current, same(board));
    board.dispose();
  });
}

const _member = DesktopAccountIdentity(id: 'member');
const _free = DesktopAccountIdentity(id: 'free');

Finder get _getPremium => find.bySemanticsLabel('Get Premium');
Finder get _premiumRow => find.bySemanticsLabel('Premium');

DesktopAccess _premiumAccess(ProviderContainer container) =>
    container.read(desktopPremiumAccessProvider);

EntitlementSnapshot _active(
  DateTime now, {
  Duration term = const Duration(days: 365),
}) => EntitlementSnapshot(
  isActive: true,
  expiresAt: now.add(term),
  willRenew: true,
);

class _Backend {
  _Backend({required this.account});

  DesktopAccountIdentity? account;
  final auth = StreamController<DesktopAccountIdentity?>.broadcast();
  final resumes = StreamController<void>.broadcast();
  final requests = <Completer<EntitlementSnapshot?>>[];
  DateTime clock = DateTime(2026, 12, 21, 18);

  DesktopSubscriptionDependencies deps() => DesktopSubscriptionDependencies(
    isBackendAvailable: () => true,
    currentAccount: () => account,
    authChanges: () => auth.stream,
    appResumes: () => resumes.stream,
    fetchEntitlement: ({required bool forceSessionRefresh}) {
      final request = Completer<EntitlementSnapshot?>();
      requests.add(request);
      return request.future;
    },
    readOfflineVerification: () async => DesktopOfflineVerification.none,
    recordEntitlement:
        ({
          required bool isActive,
          String? accountId,
          DateTime? expiresAt,
          bool inBillingGracePeriod = false,
          DateTime? verifiedAt,
        }) async {},
    signOut: () async => signIn(null),
    now: () => clock,
    refreshPeriod: const Duration(hours: 6),
  );

  void signIn(DesktopAccountIdentity? next) {
    account = next;
    auth.add(next);
  }
}

Future<ProviderContainer> _pumpShell(
  WidgetTester tester,
  _Backend backend, {
  bool readOnlyPreview = false,
}) async {
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  // The window's root container, as desktop_main.dart and web_boot.dart make
  // it: membership starts here, before any widget exists.
  final container = ProviderContainer(
    overrides: [
      subscriptionProvider.overrideWith(
        (ref) => DesktopSubscriptionNotifier(dependencies: backend.deps()),
      ),
      appVersionProvider.overrideWith((ref) async => '23.18.5'),
      inboxHasUnreadProvider.overrideWithValue(false),
      botvinnikEnabledProvider.overrideWith(_BotvinnikOn.new),
      webVisitorProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);
  startDesktopMembership(container);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 900,
              child: DesktopSidebar(
                current: DesktopPane.events,
                expanded: true,
                onSelect: (_, {required inNewTab}) {},
                feedbackScreenshotKey: GlobalKey(),
                onToggleExpanded: () {},
                onSearch: () {},
                onHowToUse: () {},
                onOpenUserProfile: () {},
                readOnlyPreview: readOnlyPreview,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

class _BotvinnikOn extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}
