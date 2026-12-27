import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, visibleForTesting;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/billing/mac_app_store_billing.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/services/desktop_offline_access_cache.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';

/// The identity the entitlement lifecycle is bound to.
class DesktopAccountIdentity {
  const DesktopAccountIdentity({required this.id, this.isAnonymous = false});

  final String id;

  /// A Supabase anonymous (guest) user. Guests get the full free tier; only
  /// purchasing and Botvinnik need a permanent account.
  final bool isAnonymous;
}

/// Signature of [DesktopOfflineAccessCache.recordEntitlement].
typedef DesktopRecordEntitlement =
    Future<void> Function({
      required bool isActive,
      String? accountId,
      DateTime? expiresAt,
      bool inBillingGracePeriod,
      DateTime? verifiedAt,
    });

/// Everything [DesktopSubscriptionNotifier] reaches outside itself for.
///
/// Injected so the lifecycle (generation reset, stale-response rejection,
/// offline grace, expiry) is testable without Supabase or the network.
class DesktopSubscriptionDependencies {
  const DesktopSubscriptionDependencies({
    required this.isBackendAvailable,
    required this.currentAccount,
    required this.authChanges,
    required this.fetchEntitlement,
    required this.readOfflineVerification,
    required this.recordEntitlement,
    required this.signOut,
    this.appResumes,
    this.billingPageOpen = _never,
    this.now = DateTime.now,
    this.refreshPeriod = const Duration(minutes: 5),
    this.resumeCheckGap = const Duration(minutes: 1),
    this.maxTimerDelay = desktopMaxTimerDelay,
  });

  /// Production wiring: Supabase auth, the `entitlement` edge function and the
  /// shared-preferences offline record.
  factory DesktopSubscriptionDependencies.live({bool useAppleStore = false}) {
    DesktopAccountIdentity? identityOf(User? user) =>
        user == null
            ? null
            : DesktopAccountIdentity(
              id: user.id,
              isAnonymous: user.isAnonymous,
            );
    return DesktopSubscriptionDependencies(
      isBackendAvailable: () => DesktopSupabaseInit.isInitialized,
      currentAccount:
          () => identityOf(Supabase.instance.client.auth.currentUser),
      authChanges:
          () => Supabase.instance.client.auth.onAuthStateChange.map(
            (event) => identityOf(event.session?.user),
          ),
      fetchEntitlement:
          ({required bool forceSessionRefresh}) =>
              useAppleStore
                  ? MacAppStoreBilling.instance.currentEntitlement(
                    forceSessionRefresh: forceSessionRefresh,
                  )
                  : DesktopBillingService.instance.currentEntitlement(
                    forceSessionRefresh: forceSessionRefresh,
                  ),
      readOfflineVerification:
          DesktopOfflineAccessCache.readOfflineVerification,
      recordEntitlement: DesktopOfflineAccessCache.recordEntitlement,
      signOut: () => Supabase.instance.client.auth.signOut(),
      appResumes: _appResumes,
      billingPageOpen: () => BillingReturnWatch.instance.isOpen,
    );
  }

  /// Fires when the app (desktop window, or browser tab) comes back to the
  /// foreground. The listener lives only while the notifier listens.
  static Stream<void> _appResumes() {
    AppLifecycleListener? listener;
    late final StreamController<void> controller;
    controller = StreamController<void>.broadcast(
      onListen: () {
        listener = AppLifecycleListener(onResume: () => controller.add(null));
      },
      onCancel: () {
        listener?.dispose();
        listener = null;
      },
    );
    return controller.stream;
  }

  final bool Function() isBackendAvailable;
  final DesktopAccountIdentity? Function() currentAccount;
  final Stream<DesktopAccountIdentity?> Function() authChanges;
  final Future<EntitlementSnapshot?> Function({
    required bool forceSessionRefresh,
  })
  fetchEntitlement;
  final Future<DesktopOfflineVerification> Function() readOfflineVerification;
  final DesktopRecordEntitlement recordEntitlement;
  final Future<void> Function() signOut;

  /// App returned to the foreground: re-check the membership then, not only
  /// at the next poll. Null in tests that do not exercise it.
  final Stream<void> Function()? appResumes;

  /// Whether the reader may be coming back from a checkout or billing page.
  final bool Function() billingPageOpen;
  static bool _never() => false;

  final DateTime Function() now;
  final Duration refreshPeriod;

  /// Focus alone does not re-check a membership verified this recently. On
  /// desktop and web every window or tab switch is a resume, and each check
  /// can cost a store lookup on the server.
  final Duration resumeCheckGap;

  /// Longest single wait the expiry timer schedules. See [desktopMaxTimerDelay].
  final Duration maxTimerDelay;
}

/// Longest delay handed to one [Timer] for the entitlement expiry.
///
/// In the browser a Dart [Timer] is a `setTimeout`, and neither dart2js nor
/// dart2wasm clamps the delay. Browsers store it as a signed 32-bit count of
/// milliseconds, so anything past 2^31-1 ms (about 24.8 days) overflows and
/// fires immediately. An annual member's expiry is months away: the timer
/// fired at once, reset the state to "checking" and refetched, and the
/// verified result armed it again, so app.chessever.com showed "Checking your
/// membership" forever while hammering the entitlement function. Longer
/// waits are chained in steps of this size instead.
const Duration desktopMaxTimerDelay = Duration(days: 1);

/// Desktop-side override of [subscriptionProvider].
///
/// The source of truth is the Supabase `entitlement` edge function (backed by
/// `public.subscriptions`), which already reflects purchases made on mobile
/// or the web, trials, cancellation-through-expiry and billing grace. This
/// notifier polls it on account changes, on a timer, at the exact expiry
/// instant, and on demand (the `chessever://billing/success` deep link).
///
/// Lifecycle guarantees:
/// * Every fetch captures the account and a generation counter. Nothing is
///   published unless both still match (`_owns`), so a late response from a
///   previous account can never land after logout or an account switch.
/// * An account change resets state, bumps the generation and drops the
///   in-flight request.
/// * While the backend is unreachable, a Premium verification recorded for
///   THIS account within the last 14 days, and before the known entitlement
///   expiry, keeps Premium working (offline grace). An authoritative online
///   inactive result overwrites that record immediately.
/// * Timers are cancelled on dispose.
///
/// Extends [SubscriptionNotifier] through `.stub()` so none of the RevenueCat
/// listeners (which would crash without `purchases_flutter`) are wired.
class DesktopSubscriptionNotifier extends SubscriptionNotifier {
  /// Last-constructed instance, for callers outside the widget tree (the
  /// billing deep-link listener) that need to trigger a refresh.
  static DesktopSubscriptionNotifier? current;

  /// [registerAsCurrent] is false for a detached board or picture in
  /// picture container. It still becomes [current] in its own engine (a
  /// desktop board window), but never replaces the main window's notifier in
  /// a shared one (browser picture in picture), so closing it cannot leave
  /// the main window without [current].
  DesktopSubscriptionNotifier({
    DesktopSubscriptionDependencies? dependencies,
    bool registerAsCurrent = true,
  }) : _deps = dependencies ?? DesktopSubscriptionDependencies.live(),
       super.stub(SubscriptionState(isLoading: true)) {
    if (registerAsCurrent || current == null) current = this;
    _wire();
  }

  final DesktopSubscriptionDependencies _deps;

  Timer? _refreshTimer;
  Timer? _expiryTimer;
  StreamSubscription<DesktopAccountIdentity?>? _authSub;
  StreamSubscription<void>? _resumeSub;
  Future<EntitlementSnapshot?>? _refreshFuture;
  String? _accountId;
  bool _isAnonymous = false;
  int _generation = 0;
  DesktopOfflineVerification _offline = DesktopOfflineVerification.none;
  bool _offlineGraceActive = false;

  /// When the current account's membership was last read from the server.
  DateTime? _verifiedAt;

  static const _unreachableMessage =
      'Membership could not be verified. Check your connection and retry.';

  /// Entitlement generation; bumped on every account change.
  int get generation => _generation;

  /// True while Premium is being honoured from the offline verification
  /// rather than a live check. UI may say so; it is not an error.
  bool get isOfflineGraceActive => _offlineGraceActive;

  /// Account-bound facts for `evaluateDesktopAccess`. Usage is not measured
  /// here; quota guards measure it at admission time and attach it with
  /// [DesktopEntitlementSnapshot.withUsage].
  DesktopEntitlementSnapshot get entitlementSnapshot =>
      DesktopEntitlementSnapshot(
        accountId: _accountId,
        isAnonymous: _isAnonymous,
        generation: _generation,
        offline: _offline,
      );

  void _wire() {
    // The debug desktop shell may start without backend configuration, and
    // Riverpod can still instantiate this override. Never touch Supabase
    // until it is initialised.
    if (!_deps.isBackendAvailable()) {
      state = SubscriptionState(
        error: 'Supabase is unavailable in this desktop session.',
      );
      return;
    }

    final identity = _deps.currentAccount();
    _accountId = identity?.id;
    _isAnonymous = identity?.isAnonymous ?? false;
    _authSub = _deps.authChanges().listen(_onAuthChange);
    _resumeSub = _deps.appResumes?.call().listen((_) {
      if (_resumeNeedsCheck) unawaited(refreshFromBackend());
    });
    _refreshTimer = Timer.periodic(_deps.refreshPeriod, (_) {
      unawaited(refreshFromBackend());
    });
    unawaited(_loadOfflineVerification(_generation, _accountId));
    // Not forced at launch: /entitlement reads the subscriptions table and
    // the token only names the account, so a fresh token adds nothing but
    // an auth round trip per window (and one more refresh-token rotation
    // racing the other windows). An expired session is still refreshed,
    // and a 401/403 retries once with a forced refresh
    // (DesktopBillingService.currentEntitlement). Billing returns and
    // account changes keep forcing.
    unawaited(refreshFromBackend());
  }

  bool get _resumeNeedsCheck {
    final verifiedAt = _verifiedAt;
    if (verifiedAt == null || _offlineGraceActive || state.error != null) {
      return true;
    }
    if (_deps.billingPageOpen()) return true;
    final age = _deps.now().difference(verifiedAt);
    return age.isNegative || age >= _deps.resumeCheckGap;
  }

  void _onAuthChange(DesktopAccountIdentity? identity) {
    final account = identity?.id;
    if (account == _accountId) {
      _isAnonymous = identity?.isAnonymous ?? _isAnonymous;
      // Same account, new session (token refresh, a repeated sign-in): a
      // check that could not finish before gets another chance now.
      if (account != null && state.error != null) {
        unawaited(refreshFromBackend());
      }
      return;
    }
    if (kDebugMode) debugPrint('[desktop-sub] account changed; resetting');
    _accountId = account;
    _isAnonymous = identity?.isAnonymous ?? false;
    _generation++;
    _verifiedAt = null;
    _refreshFuture = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _offlineGraceActive = false;
    _offline = DesktopOfflineVerification.none;
    state = SubscriptionState(isLoading: account != null);
    unawaited(_loadOfflineVerification(_generation, account));
    unawaited(refreshFromBackend(forceSessionRefresh: true));
  }

  @override
  Future<void> refresh() async {
    await refreshFromBackend();
  }

  @override
  Future<void> syncAndRefresh() async {
    await refreshFromBackend();
  }

  /// Fetch the latest entitlement and publish it. Concurrent calls coalesce;
  /// an account change starts a fresh request instead of joining a stale one.
  Future<EntitlementSnapshot?> refreshFromBackend({
    bool forceSessionRefresh = false,
  }) {
    if (!mounted || !_deps.isBackendAvailable()) {
      return Future<EntitlementSnapshot?>.value();
    }
    final inFlight = _refreshFuture;
    if (inFlight != null) return inFlight;
    final future = _fetch(_generation, _accountId, forceSessionRefresh);
    _refreshFuture = future;
    return future.whenComplete(() {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    });
  }

  /// Adopt the shared server's post-purchase confirmation. Supersede any poll
  /// started before the transaction, so its old inactive response cannot undo
  /// the newly confirmed membership. Timer refreshes join this reconciliation.
  Future<EntitlementSnapshot?> refreshAfterStoreTransaction({
    required String accountId,
    required Future<EntitlementSnapshot?> Function() reconcile,
  }) {
    if (!mounted ||
        accountId != _accountId ||
        _deps.currentAccount()?.id != accountId ||
        _deps.currentAccount()?.isAnonymous != false) {
      return Future.value();
    }
    final generation = ++_generation;
    final future = _fetch(generation, accountId, true, reconcile: reconcile);
    _refreshFuture = future;
    return future.whenComplete(() {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    });
  }

  bool _owns(int generation, String? account) =>
      mounted &&
      generation == _generation &&
      account == _accountId &&
      _deps.currentAccount()?.id == account;

  Future<void> _loadOfflineVerification(int generation, String? account) async {
    if (account == null) return;
    try {
      final record = await _deps.readOfflineVerification();
      // A fetch may already have recorded a fresher verification.
      if (_owns(generation, account) && _offline.verifiedAt == null) {
        _offline = record;
      }
    } catch (_) {
      // No record is the safe default: it grants nothing.
    }
  }

  Future<EntitlementSnapshot?> _fetch(
    int generation,
    String? account,
    bool forceSessionRefresh, {
    Future<EntitlementSnapshot?> Function()? reconcile,
  }) async {
    if (!_owns(generation, account)) return null;
    if (account == null) {
      // Signed out: a known, entitlement-free guest. Not an error.
      _offlineGraceActive = false;
      state = SubscriptionState();
      return null;
    }
    // A re-check on top of a settled result (a known free user or member)
    // keeps that result until the response lands, so a background poll never
    // blinks a known denial to "checking". Only an unknown or failed state
    // shows progress.
    if (state.isLoading || state.error != null) {
      state = state.copyWith(isLoading: true);
    }
    try {
      final ent =
          await (reconcile?.call() ??
              _deps.fetchEntitlement(forceSessionRefresh: forceSessionRefresh));
      if (!_owns(generation, account)) return null;
      if (ent == null) {
        await _publishUnverified(
          generation,
          account,
          'Sign in to sync your ChessEver Premium membership.',
        );
        return null;
      }
      await _publishVerified(generation, account, ent);
      return _owns(generation, account) ? ent : null;
    } on DesktopBillingAuthException catch (e) {
      if (kDebugMode) debugPrint('[desktop-sub] auth refresh failed: $e');
      if (!_owns(generation, account)) return null;
      if (await _tryOfflineGrace(generation, account)) return null;
      try {
        await _deps.signOut();
      } catch (_) {}
      // Signing out fires an account change, which already reset state.
      if (_owns(generation, account)) {
        state = SubscriptionState(
          error: 'Your sign-in expired. Sign in again to sync Premium.',
        );
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('[desktop-sub] refresh failed: $e');
      if (!_owns(generation, account)) return null;
      await _publishUnverified(generation, account, _unreachableMessage);
      return null;
    }
  }

  Future<void> _publishVerified(
    int generation,
    String account,
    EntitlementSnapshot ent,
  ) async {
    final now = _deps.now();
    final expiry = ent.expiresAt;
    final lapsed =
        !ent.inBillingGracePeriod && expiry != null && !expiry.isAfter(now);
    final active = ent.isActive && !lapsed;

    _offlineGraceActive = false;
    _verifiedAt = now;
    _offline = DesktopOfflineVerification(
      accountId: account,
      verifiedAt: now,
      wasActive: active,
      knownExpiry: expiry,
      inBillingGracePeriod: ent.inBillingGracePeriod,
    );
    state = SubscriptionState(
      isSubscribed: active,
      expirationDate: expiry,
      willRenew: ent.willRenew,
      provider: ent.provider,
      inBillingGracePeriod: ent.inBillingGracePeriod,
      productId: ent.productId.isEmpty ? null : ent.productId,
      billingInterval: ent.interval,
      inTrial: active && ent.status == 'trialing',
    );
    _armExpiry(
      generation,
      account,
      active && !ent.inBillingGracePeriod ? expiry : null,
    );

    try {
      await _deps.recordEntitlement(
        isActive: active,
        accountId: account,
        expiresAt: expiry,
        inBillingGracePeriod: ent.inBillingGracePeriod,
        verifiedAt: now,
      );
    } catch (e) {
      // The in-memory record already reflects this result; persisting it is
      // best-effort and only affects a later offline launch.
      if (kDebugMode) debugPrint('[desktop-sub] record failed: $e');
    }
  }

  /// The live entitlement could not be read. Honour the offline grace if this
  /// account has one, otherwise publish an honest "could not verify" state:
  /// not subscribed, with an error, which the access policy reads as
  /// temporarily unavailable (Retry) rather than as a lapsed membership.
  Future<void> _publishUnverified(
    int generation,
    String account,
    String message,
  ) async {
    if (await _tryOfflineGrace(generation, account)) return;
    if (!_owns(generation, account)) return;
    _offlineGraceActive = false;
    _armExpiry(generation, account, null);
    state = SubscriptionState(error: message);
  }

  /// Returns true when nothing further should be published: either the grace
  /// applied, or the request went stale while the record was being read.
  Future<bool> _tryOfflineGrace(int generation, String account) async {
    var record = _offline;
    if (record.accountId != account || record.verifiedAt == null) {
      try {
        record = await _deps.readOfflineVerification();
      } catch (_) {
        record = DesktopOfflineVerification.none;
      }
      if (!_owns(generation, account)) return true;
      _offline = record;
    }
    final now = _deps.now();
    if (!record.grantsPremium(currentAccountId: account, now: now)) {
      return false;
    }
    _offlineGraceActive = true;
    state = SubscriptionState(
      isSubscribed: true,
      expirationDate: record.knownExpiry,
      inBillingGracePeriod: record.inBillingGracePeriod,
    );
    final graceEnd = record.verifiedAt!.add(record.window);
    final expiry = record.knownExpiry;
    _armExpiry(
      generation,
      account,
      !record.inBillingGracePeriod &&
              expiry != null &&
              expiry.isBefore(graceEnd)
          ? expiry
          : graceEnd,
    );
    return true;
  }

  /// Arms a one-shot timer at [endsAt] so access stops at the exact instant,
  /// not at the next poll.
  void _armExpiry(int generation, String account, DateTime? endsAt) {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (endsAt == null) return;
    final delay = endsAt.difference(_deps.now());
    if (delay > _deps.maxTimerDelay) {
      // Too far out for one browser timer; wait a step and measure again.
      _expiryTimer = Timer(_deps.maxTimerDelay, () {
        if (_owns(generation, account)) _armExpiry(generation, account, endsAt);
      });
      return;
    }
    _expiryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (!_owns(generation, account)) return;
      _offlineGraceActive = false;
      state = SubscriptionState(isLoading: true);
      unawaited(refreshFromBackend());
    });
  }

  @visibleForTesting
  Future<EntitlementSnapshot?>? get inFlightRefresh => _refreshFuture;

  @override
  void dispose() {
    _generation++;
    _refreshTimer?.cancel();
    _expiryTimer?.cancel();
    unawaited(_authSub?.cancel());
    unawaited(_resumeSub?.cancel());
    if (identical(current, this)) current = null;
    super.dispose();
  }
}

/// Starts the membership of a root [ProviderContainer] (main window, detached
/// board window, browser tab, browser picture in picture).
///
/// [subscriptionProvider] is not autoDispose, so once read it lives as long
/// as the container and follows every sign-in, sign-out, account switch and
/// resume by itself. Reading it at the root means no widget's lifetime
/// decides when membership is first checked.
void startDesktopMembership(ProviderContainer container) {
  container.read(subscriptionProvider);
}

/// Riverpod override that swaps the mobile RevenueCat-driven notifier for
/// the desktop one. Wired into [ProviderScope] in `desktop_main.dart`.
final Override desktopSubscriptionOverride = subscriptionProvider.overrideWith((
  ref,
) {
  final main = ref.read(desktopWindowRoleProvider) == DesktopWindowRole.main;
  return DesktopSubscriptionNotifier(
    dependencies: DesktopSubscriptionDependencies.live(
      // The native SDK has one customer identity per process. Detached
      // boards verify the backend mirror; only the main engine owns the SDK.
      useAppleStore: isMacAppStore && main,
    ),
    registerAsCurrent: main,
  );
});
