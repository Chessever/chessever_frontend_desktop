import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/mac_app_store_billing.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';

const _a = DesktopAccountIdentity(id: 'acct-a');
const _b = DesktopAccountIdentity(id: 'acct-b');

class _Backend {
  DesktopAccountIdentity? account = _a;
  final auth = StreamController<DesktopAccountIdentity?>.broadcast();
  final requests = <Completer<EntitlementSnapshot?>>[];
  final forced = <bool>[];
  DesktopOfflineVerification stored = DesktopOfflineVerification.none;
  final recordedAccounts = <String?>[];
  DateTime clock = DateTime(2026, 9, 10, 12);
  Duration maxTimerDelay = desktopMaxTimerDelay;
  final resumes = StreamController<void>.broadcast();
  bool billingPageOpen = false;

  DesktopSubscriptionDependencies deps() => DesktopSubscriptionDependencies(
    maxTimerDelay: maxTimerDelay,
    appResumes: () => resumes.stream,
    billingPageOpen: () => billingPageOpen,
    isBackendAvailable: () => true,
    currentAccount: () => account,
    authChanges: () => auth.stream,
    fetchEntitlement: ({required bool forceSessionRefresh}) {
      forced.add(forceSessionRefresh);
      final request = Completer<EntitlementSnapshot?>();
      requests.add(request);
      return request.future;
    },
    readOfflineVerification: () async => stored,
    recordEntitlement: ({
      required bool isActive,
      String? accountId,
      DateTime? expiresAt,
      bool inBillingGracePeriod = false,
      DateTime? verifiedAt,
    }) async {
      recordedAccounts.add(accountId);
      stored = DesktopOfflineVerification(
        accountId: accountId,
        verifiedAt: verifiedAt,
        wasActive: isActive,
        knownExpiry: expiresAt,
        inBillingGracePeriod: inBillingGracePeriod,
      );
    },
    now: () => clock,
    refreshPeriod: const Duration(hours: 6),
  );

  void switchTo(DesktopAccountIdentity? next) {
    account = next;
    auth.add(next);
  }

  DesktopOfflineVerification verifiedFor(
    String accountId, {
    Duration age = const Duration(days: 3),
    Duration? expiresIn = const Duration(days: 20),
  }) => DesktopOfflineVerification(
    accountId: accountId,
    verifiedAt: clock.subtract(age),
    wasActive: true,
    knownExpiry: expiresIn == null ? null : clock.add(expiresIn),
  );
}

EntitlementSnapshot _active(
  DateTime now, {
  Duration term = const Duration(days: 30),
}) => EntitlementSnapshot(
  isActive: true,
  expiresAt: now.add(term),
  willRenew: true,
);

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _Backend backend;
  late DesktopSubscriptionNotifier notifier;
  DesktopSubscriptionNotifier? started;

  DesktopSubscriptionNotifier start() =>
      started =
          notifier = DesktopSubscriptionNotifier(dependencies: backend.deps());

  setUp(() {
    backend = _Backend();
    started = null;
  });
  tearDown(() async {
    final current = started;
    if (current != null && current.mounted) current.dispose();
    await backend.auth.close();
    await backend.resumes.close();
  });

  group('coming back to the window', () {
    Future<void> resume() async {
      backend.resumes.add(null);
      await _settle();
    }

    Future<void> answer(EntitlementSnapshot snapshot) async {
      backend.requests.last.complete(snapshot);
      await _settle();
    }

    setUp(() async {
      start();
      await _settle();
      await answer(const EntitlementSnapshot(isActive: false));
      expect(backend.requests, hasLength(1));
    });

    test('checks at once while a billing page is open', () async {
      backend.billingPageOpen = true;
      await resume();
      expect(backend.requests, hasLength(2));
      await answer(const EntitlementSnapshot(isActive: false));
      // Looked in before paying; the next return still checks.
      await resume();
      expect(backend.requests, hasLength(3));
      await answer(_active(backend.clock));
      expect(notifier.state.isSubscribed, isTrue);
    });

  });

  test('a stale response after logout is rejected', () async {
    start();
    await _settle();
    expect(backend.requests, hasLength(1));

    backend.switchTo(null);
    await _settle();
    expect(notifier.generation, 1);
    expect(notifier.state.isSubscribed, isFalse);

    backend.requests.first.complete(_active(backend.clock));
    await _settle();

    expect(notifier.state.isSubscribed, isFalse);
    expect(notifier.state.error, isNull);
    expect(backend.recordedAccounts, isEmpty);
    expect(notifier.entitlementSnapshot.accountId, isNull);
  });

  test(
    'a late response from the previous account cannot land after a switch',
    () async {
      start();
      await _settle();

      backend.switchTo(_b);
      await _settle();
      // The switch starts a fresh request instead of joining the stale one.
      expect(backend.requests, hasLength(2));

      backend.requests[0].complete(_active(backend.clock));
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);

      backend.requests[1].complete(const EntitlementSnapshot(isActive: false));
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
      expect(notifier.state.isLoading, isFalse);
      expect(backend.recordedAccounts, ['acct-b']);
      expect(notifier.entitlementSnapshot.accountId, 'acct-b');
    },
  );

  test(
    'an active mobile or web purchase is Premium and recorded for the account',
    () async {
      start();
      await _settle();
      backend.requests.first.complete(_active(backend.clock));
      await _settle();

      expect(notifier.state.isSubscribed, isTrue);
      expect(
        desktopPremiumAccess(notifier.state, now: backend.clock),
        DesktopAccess.allowed,
      );
      expect(backend.stored.accountId, 'acct-a');
      expect(backend.stored.wasActive, isTrue);
      expect(notifier.entitlementSnapshot.offline.accountId, 'acct-a');
    },
  );

  test('concurrent refreshes coalesce into one request', () async {
    start();
    // The initial fetch is already in flight; both callers join it.
    final first = notifier.refreshFromBackend();
    final second = notifier.refreshFromBackend();
    expect(identical(first, second), isTrue);
    await _settle();
    expect(backend.requests, hasLength(1));
    backend.requests.first.complete(_active(backend.clock));
    await _settle();
  });

  test(
    'confirmed Apple purchase unlocks access after webhook lag and supersedes an old inactive poll',
    () async {
      start();
      await _settle();
      final beforePurchase = backend.requests.first;
      var reconciliations = 0;
      final confirmed = _active(backend.clock);
      final result = await notifier.refreshAfterStoreTransaction(
        accountId: 'acct-a',
        reconcile:
            () => MacAppStoreBilling.reconcileTransaction(
              backend:
                  () async =>
                      ++reconciliations < 3
                          ? const EntitlementSnapshot(isActive: false)
                          : confirmed,
              isCurrentAccount: () => backend.account?.id == 'acct-a',
              expectActive: true,
              pause: (_) async {},
            ),
      );
      expect(result, same(confirmed));
      expect(reconciliations, 3);
      expect(notifier.state.isSubscribed, isTrue);
      expect(
        desktopPremiumAccess(notifier.state, now: backend.clock),
        DesktopAccess.allowed,
      );
      expect(backend.stored.wasActive, isTrue);

      beforePurchase.complete(const EntitlementSnapshot(isActive: false));
      await _settle();
      expect(notifier.state.isSubscribed, isTrue);
      expect(backend.stored.wasActive, isTrue);

      unawaited(notifier.refreshFromBackend());
      await _settle();
      backend.requests.last.complete(
        const EntitlementSnapshot(isActive: false),
      );
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
      expect(backend.stored.wasActive, isFalse);
    },
  );

  test('a verified member keeps Premium through a network failure', () async {
    backend.stored = backend.verifiedFor('acct-a');
    start();
    await _settle();
    backend.requests.first.completeError(Exception('Failed host lookup'));
    await _settle();

    expect(notifier.state.isSubscribed, isTrue);
    expect(notifier.state.error, isNull);
    expect(notifier.isOfflineGraceActive, isTrue);
  });

  test('the offline grace is bound to the account that was verified', () async {
    backend
      ..stored = backend.verifiedFor('acct-a')
      ..account = _b;
    start();
    await _settle();
    backend.requests.first.completeError(Exception('Failed host lookup'));
    await _settle();

    expect(notifier.state.isSubscribed, isFalse);
    expect(notifier.state.error, isNotNull);
    expect(
      desktopPremiumAccess(notifier.state, now: backend.clock),
      DesktopAccess.temporarilyUnavailable,
    );
  });

  test('the offline grace ends after 14 days', () async {
    backend.stored = backend.verifiedFor(
      'acct-a',
      age: const Duration(days: 15),
    );
    start();
    await _settle();
    backend.requests.first.completeError(TimeoutException('entitlement'));
    await _settle();
    expect(notifier.state.isSubscribed, isFalse);
  });

  test(
    'an authoritative inactive result overrides the grace immediately',
    () async {
      backend.stored = backend.verifiedFor('acct-a');
      start();
      await _settle();
      backend.requests.first.complete(
        const EntitlementSnapshot(isActive: false),
      );
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
      expect(backend.stored.wasActive, isFalse);

      unawaited(notifier.refreshFromBackend());
      await _settle();
      backend.requests.last.completeError(Exception('connection refused'));
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
      expect(notifier.isOfflineGraceActive, isFalse);
    },
  );

  // 30 Dec 2026: the sign-in server failed for an hour, the check answered
  // 401 for good sign-ins, and the app signed those people out everywhere.
  test('a refused membership check keeps the account and can retry', () async {
    start();
    await _settle();
    backend.requests.first.completeError(
      const DesktopBillingAuthException('entitlement returned 401'),
    );
    await _settle();
    expect(notifier.entitlementSnapshot.accountId, 'acct-a');
    expect(
      desktopPremiumAccess(notifier.state, now: backend.clock),
      DesktopAccess.temporarilyUnavailable,
    );

    unawaited(notifier.refreshFromBackend());
    await _settle();
    backend.requests.last.complete(_active(backend.clock));
    await _settle();
    expect(notifier.state.isSubscribed, isTrue);
  });

  test(
    'cancellation through expiry, then access stops at the exact instant',
    () async {
      start();
      await _settle();
      backend.requests.first.complete(
        EntitlementSnapshot(
          isActive: true,
          willRenew: false,
          expiresAt: backend.clock.add(const Duration(milliseconds: 40)),
        ),
      );
      await _settle();
      expect(notifier.state.isSubscribed, isTrue);
      expect(notifier.state.willRenew, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
      expect(notifier.state.isLoading, isTrue);
      expect(backend.requests, hasLength(2));
    },
  );

  test('the expiry timer never asks a browser for more than 2^31-1 ms', () {
    // setTimeout overflows past this and fires at once (app.chessever.com
    // looped on "Checking your membership" for annual members).
    expect(desktopMaxTimerDelay.inMilliseconds, lessThanOrEqualTo(0x7FFFFFFF));
  });

  test(
    'billing grace is Premium past the term; a lapsed term is not',
    () async {
      start();
      await _settle();
      backend.requests.first.complete(
        EntitlementSnapshot(
          isActive: true,
          status: 'past_due',
          inBillingGracePeriod: true,
          expiresAt: backend.clock.subtract(const Duration(days: 2)),
        ),
      );
      await _settle();
      expect(notifier.state.isSubscribed, isTrue);
      expect(notifier.state.inBillingGracePeriod, isTrue);

      unawaited(notifier.refreshFromBackend());
      await _settle();
      backend.requests.last.complete(
        EntitlementSnapshot(
          isActive: true,
          expiresAt: backend.clock.subtract(const Duration(seconds: 1)),
        ),
      );
      await _settle();
      expect(notifier.state.isSubscribed, isFalse);
    },
  );

}
