/// Buying a collection on desktop and app.chessever.com (design §7.2,
/// CONTRACT §5): one price, one action, Stripe Checkout, then the server's
/// confirm. Shown in the same frame as the Premium paywall.
///
/// The Mac App Store edition shows the same frame with Apple in-app
/// purchase instead ([StoreCollectionPurchaseView], CONTRACT §9): the
/// store's price, no Stripe, no browser.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/store_collection_purchase.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collections/collection_celebration.dart';
import 'package:chessever/desktop/widgets/collections/collection_purchase_plates.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart'
    show showCollectionMembershipPaywall;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/collection_checkout_page.dart';
import 'package:chessever/widgets/auth/auth_upgrade_sheet.dart';

part 'store_collection_purchase_view.dart';

/// Opens a Checkout URL: the system browser on desktop, this tab on the web.
typedef CollectionCheckoutLauncher = Future<bool> Function(Uri checkout);

final collectionCheckoutLauncherProvider = Provider<CollectionCheckoutLauncher>(
  (_) => openCollectionCheckoutPage,
);

/// Whether opening Checkout leaves this page. True in the browser, where the
/// return comes back as a new page load.
final collectionCheckoutLeavesPageProvider = Provider<bool>(
  (_) => collectionCheckoutLeavesPage,
);

/// The sign-in a guest goes through before buying.
final collectionPurchaseSignInProvider =
    Provider<Future<bool> Function(BuildContext context)>(
      (_) => (context) => showAuthUpgradeSheet(context: context),
    );

/// How often and how long an open dialog asks `confirm` (3 s, 3 min).
final collectionConfirmPollingProvider =
    Provider<({Duration period, Duration timeout})>(
      (_) => (
        period: const Duration(seconds: 3),
        timeout: const Duration(minutes: 3),
      ),
    );

/// How a purchase dialog ended.
enum CollectionPurchaseOutcome {
  /// Closed without a purchase.
  dismissed,

  /// The server confirmed the payment; the celebration was shown.
  purchased,

  /// The account already owned it.
  owned,

  /// The browser left for Checkout; the return is a new page load.
  leftForCheckout,

  /// A Premium member's membership opens this `premium_or_paid`
  /// collection: nothing was sold, and the collection was read again
  /// (CONTRACT §11.1).
  premiumIncluded,
}

/// The buy dialog for a paid [collection]. Resolves once it closes; a
/// confirmed purchase has then been celebrated and the collection re-read.
Future<CollectionPurchaseOutcome> showCollectionPurchaseDialog(
  BuildContext context,
  Collection collection, {
  String surface = 'collection',
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final client = container.read(collectionPurchaseClientProvider);
  if (!client.sells || !collection.isPaid) {
    return CollectionPurchaseOutcome.dismissed;
  }
  // A Premium member never sees a price for a book Premium opens.
  if (collection.mode.premiumReads &&
      container.read(subscriptionProvider).isSubscribed) {
    return _openWithPremium(container, collection, context);
  }
  if (!container.read(desktopEntitlementProvider).hasPermanentAccount) {
    final signedIn = await container.read(collectionPurchaseSignInProvider)(
      context,
    );
    if (!signedIn || !context.mounted) {
      return CollectionPurchaseOutcome.dismissed;
    }
  }
  final result = await showDesktopModal<_DialogResult>(
    context,
    maxWidth: 440,
    maxHeight: (MediaQuery.sizeOf(context).height * 0.92).clamp(0.0, 720.0),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: context.chessColors.divider),
    ),
    builder:
        (_) =>
            client.usesStore
                ? StoreCollectionPurchaseView(
                  collection: collection,
                  surface: surface,
                )
                : CollectionPurchaseView(
                  collection: collection,
                  surface: surface,
                ),
  );
  switch (result) {
    case _Granted(:final confirmation):
      await finishCollectionPurchase(
        container,
        confirmation,
        fallback: collection,
        context: context.mounted ? context : null,
        // The store flow has recorded the purchase already.
        recordPurchase: !client.usesStore,
        surface: surface,
      );
      return CollectionPurchaseOutcome.purchased;
    case _AlreadyOwned():
      container.invalidate(ownedCollectionIdsProvider);
      unawaited(confirmCollectionAccess(container, collection.slug));
      return CollectionPurchaseOutcome.owned;
    case _LeftPage():
      return CollectionPurchaseOutcome.leftForCheckout;
    case _PremiumIncluded():
      return _openWithPremium(
        container,
        collection,
        context.mounted ? context : null,
      );
    case null:
      return CollectionPurchaseOutcome.dismissed;
  }
}

/// A `premium_or_paid` collection for a Premium member: the server is asked
/// again until it opens it. Nothing is bought.
Future<CollectionPurchaseOutcome> _openWithPremium(
  ProviderContainer container,
  Collection collection,
  BuildContext? context,
) async {
  final opened = await confirmCollectionAccess(container, collection.slug);
  if (!opened && context != null && context.mounted) {
    showDesktopToast(
      context,
      "Couldn't confirm your Premium just now. Open the collection to check again.",
      error: true,
    );
  }
  return CollectionPurchaseOutcome.premiumIncluded;
}

sealed class _DialogResult {
  const _DialogResult();
}

class _Granted extends _DialogResult {
  const _Granted(this.confirmation);
  final CollectionPurchaseConfirmation confirmation;
}

class _AlreadyOwned extends _DialogResult {
  const _AlreadyOwned();
}

class _LeftPage extends _DialogResult {
  const _LeftPage();
}

/// The reader is Premium and the collection is `premium_or_paid`: their
/// membership opens it (409 `premium_included`, or Premium bought from the
/// dialog).
class _PremiumIncluded extends _DialogResult {
  const _PremiumIncluded();
}

/// After the server confirmed: refresh what the account owns, re-read the
/// collection fresh, and celebrate. Only ever called with a granted
/// [confirmation]; the URL a reader came back on never gets here.
/// [recordPurchase] false skips the Stripe purchase event, for a store
/// purchase its flow recorded.
Future<void> finishCollectionPurchase(
  ProviderContainer container,
  CollectionPurchaseConfirmation confirmation, {
  Collection? fallback,
  BuildContext? context,
  bool recordPurchase = true,
  String? surface,
}) async {
  if (!confirmation.granted) return;
  final target = confirmation.collection;
  final slug = target?.slug ?? fallback?.slug;
  final title = target?.title ?? fallback?.title ?? 'Your collection';
  if (recordPurchase) {
    desktopCollectionPurchaseAnalytics(kCollectionPurchased, {
      if (fallback != null)
        ...collectionPurchaseEventProps(
          collection: fallback,
          provider: kCollectionOffersStripe,
          surface: surface,
        )
      else ...{
        'collection_id': (target?.id.isEmpty ?? true) ? null : target!.id,
        'collection_slug': slug,
        'provider': kCollectionOffersStripe,
        'surface': surface,
      },
      'amount_minor': confirmation.amountMinor,
      'currency': confirmation.currency,
    });
  }
  container.invalidate(ownedCollectionIdsProvider);
  if (slug != null) unawaited(confirmCollectionAccess(container, slug));
  final shown =
      context != null && context.mounted
          ? context
          : desktopRootNavigatorKey.currentContext;
  if (shown == null || !shown.mounted) return;
  await showCollectionCelebration(
    shown,
    title: title,
    coverUrl: target?.coverUrl ?? fallback?.coverUrl,
    portrait: fallback == null || fallback.kind == CollectionKind.book,
    onOpen:
        slug == null
            ? null
            : () => openCollectionWorkspaceTabFromContainer(
              container,
              slug: slug,
              title: title,
              subtitle:
                  fallback == null ? null : collectionKindLabel(fallback.kind),
            ),
  );
}

/// Checkout Sessions a return is being confirmed for, or was granted for.
final Set<String> _resumingSessions = <String>{};

/// A return from Checkout that no open dialog took: the desktop deep link
/// after the dialog closed (or that started the app), or the web page the
/// tab came back to. Confirms with the server, then celebrates only what
/// the server granted.
Future<void> resumeCollectionCheckoutReturn(
  ProviderContainer container,
  CollectionCheckoutReturn link,
) async {
  // A Checkout return means nothing where the app does not pay through
  // Stripe (the Mac App Store edition): no toast, no confirm.
  if (!container.read(collectionPurchaseClientProvider).sellsThroughStripe) {
    return;
  }
  if (!link.succeeded) {
    final context = desktopRootNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      showDesktopToast(context, 'Checkout was canceled. Nothing was charged.');
    }
    return;
  }
  final sessionId = link.sessionId!;
  // The same link can arrive twice (the launch link and the link stream
  // both report it): one confirm, one celebration.
  if (!_resumingSessions.add(sessionId)) return;
  final client = container.read(collectionPurchaseClientProvider);
  final polling = container.read(collectionConfirmPollingProvider);
  CollectionPurchaseConfirmation? last;
  try {
    await for (final answer in pollCollectionConfirm(
      client,
      sessionId,
      period: polling.period,
      timeout: polling.timeout,
    )) {
      last = answer;
      if (answer.state.isFinal) break;
    }
  } catch (e) {
    debugPrint('[Collections] checkout confirm failed: $e');
  }
  // A granted session stays marked, so a late copy of its link never
  // celebrates twice; any other answer may be asked again.
  if (last == null || !last.granted) _resumingSessions.remove(sessionId);
  final context = desktopRootNavigatorKey.currentContext;
  if (last != null && last.granted) {
    await finishCollectionPurchase(container, last, context: context);
    return;
  }
  if (context == null || !context.mounted) return;
  showDesktopToast(context, switch (last?.state) {
    CollectionConfirmState.processing =>
      'Your payment is processing. The collection unlocks when it clears.',
    CollectionConfirmState.expired =>
      'That checkout expired. Nothing was charged.',
    CollectionConfirmState.refunded => 'That payment was refunded.',
    _ =>
      "Couldn't confirm your purchase yet. Open the collection to check again.",
  }, error: last == null);
}

enum _Phase { idle, opening, waiting, checking }

/// The dialog's content. Public so a test can pump it.
class CollectionPurchaseView extends ConsumerStatefulWidget {
  const CollectionPurchaseView({
    super.key,
    required this.collection,
    this.surface = 'collection',
  });

  final Collection collection;
  final String surface;

  @override
  ConsumerState<CollectionPurchaseView> createState() =>
      _CollectionPurchaseViewState();
}

class _CollectionPurchaseViewState
    extends ConsumerState<CollectionPurchaseView> {
  _Phase _phase = _Phase.idle;
  CollectionPurchaseStatus? _status;
  bool _statusLoading = true;
  String? _error;
  String? _note;
  String? _sessionId;
  String? _checkoutUrl;
  bool _owned = false;
  bool _restoring = false;
  bool _premiumOpening = false;

  /// Set once this dialog has asked to close. A popped route stays mounted
  /// through its exit transition, so a second answer arriving then (the
  /// poll and a return link both reporting "granted") must not pop again:
  /// that would close whatever lies under the dialog.
  bool _closing = false;
  StreamSubscription<CollectionPurchaseConfirmation>? _poll;
  StreamSubscription<CollectionCheckoutReturn>? _returns;

  Collection get _collection => widget.collection;

  Map<String, Object?> get _eventProps => collectionPurchaseEventProps(
    collection: _collection,
    provider: kCollectionOffersStripe,
    surface: widget.surface,
    status: _status,
  );

  @override
  void initState() {
    super.initState();
    desktopCollectionPurchaseAnalytics(
      'Collection Purchase Popup Shown',
      _eventProps,
    );
    _returns = CollectionCheckoutReturns.instance.stream.listen(_onReturn);
    unawaited(_loadStatus());
  }

  @override
  void dispose() {
    unawaited(_poll?.cancel());
    unawaited(_returns?.cancel());
    super.dispose();
  }

  Future<void> _loadStatus() async {
    if (mounted) setState(() => _statusLoading = true);
    try {
      final status = await ref
          .read(collectionPurchaseClientProvider)
          .status(_collection.slug);
      if (!mounted) return;
      // premium_or_paid for a Premium member: their membership opens it.
      if (status.mode == CollectionMode.premiumOrPaid &&
          status.premiumEligible &&
          !status.owned) {
        _close(const _PremiumIncluded());
        return;
      }
      setState(() {
        _status = status;
        if (status.owned) _owned = true;
      });
    } on CollectionPurchaseException catch (e) {
      if (!mounted) return;
      if (e.premiumIncluded) {
        _close(const _PremiumIncluded());
        return;
      }
      // The offer on screen came from the catalog; checkout checks again.
      debugPrint('[Collections] purchase status unavailable: $e');
    } catch (e) {
      debugPrint('[Collections] purchase status unavailable: $e');
    } finally {
      if (mounted) setState(() => _statusLoading = false);
    }
  }

  void _close(_DialogResult result) {
    if (_closing || !mounted) return;
    _closing = true;
    unawaited(_poll?.cancel());
    _poll = null;
    Navigator.of(context).pop(result);
  }

  bool get _salesClosed => _status != null && !_status!.salesOpen && !_owned;

  CollectionMode get _mode => _status?.mode ?? _collection.mode;

  /// The amount this reader pays: the server's quote, else the offer.
  String? get _priceLabel =>
      _status?.price?.label ?? _collection.priceForViewer?.label;

  bool get _paysPremiumPrice {
    final status = _status;
    if (status != null && status.viewerPrice != null) {
      return status.viewerPrice == CollectionViewerPrice.premium;
    }
    return _collection.viewerPrice == CollectionViewerPrice.premium;
  }

  String? get _fullLabel =>
      _status?.full?.label ?? _collection.offer?.price?.label;

  String? get _premiumLabel =>
      _status?.premium?.label ?? _collection.offer?.premiumPrice?.label;

  Future<void> _buy() async {
    if (_phase != _Phase.idle) return;
    setState(() {
      _phase = _Phase.opening;
      _error = null;
      _note = null;
    });
    desktopCollectionPurchaseAnalytics(kCollectionPurchaseStarted, _eventProps);
    final leavesPage = ref.read(collectionCheckoutLeavesPageProvider);
    WebEvent.beginCheckout.track(WebPlacement.collection);
    try {
      final checkout = await ref
          .read(collectionPurchaseClientProvider)
          .checkout(
            _collection.slug,
            returnTo: collectionCheckoutReturnTo(
              isWeb: leavesPage,
              isRelease: DesktopBuildIdentity.current.isRelease,
            ),
          );
      if (!mounted) return;
      _sessionId = checkout.sessionId;
      _checkoutUrl = checkout.url;
      final opened = await ref.read(collectionCheckoutLauncherProvider)(
        Uri.parse(checkout.url),
      );
      if (!mounted) return;
      if (!opened) {
        _failed('launch_failed');
        WebEvent.checkoutError.track(WebPlacement.collection);
        setState(() {
          _phase = _Phase.idle;
          _error = "Couldn't open checkout. Please try again.";
        });
        return;
      }
      if (leavesPage) {
        // This page is being replaced by Checkout. Keep the busy label.
        _close(const _LeftPage());
        return;
      }
      setState(() => _phase = _Phase.waiting);
      _startPolling();
    } on CollectionPurchaseException catch (e) {
      if (!mounted) return;
      _failed(e.code);
      if (!e.premiumIncluded && !e.alreadyOwned) {
        WebEvent.checkoutError.track(WebPlacement.collection);
      }
      if (e.premiumIncluded) {
        _close(const _PremiumIncluded());
        return;
      }
      setState(() {
        _phase = _Phase.idle;
        if (e.alreadyOwned) {
          _owned = true;
        } else {
          _error = e.userMessage;
        }
      });
    } catch (e) {
      WebEvent.checkoutError.track(WebPlacement.collection);
      if (!mounted) return;
      _failed('unexpected');
      setState(() {
        _phase = _Phase.idle;
        _error = "Couldn't start checkout. Please try again.";
      });
    }
  }

  void _failed(String code) => desktopCollectionPurchaseAnalytics(
    kCollectionPurchaseFailed,
    {..._eventProps, 'reason': code},
  );

  void _startPolling() {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    unawaited(_poll?.cancel());
    final polling = ref.read(collectionConfirmPollingProvider);
    _poll = pollCollectionConfirm(
      ref.read(collectionPurchaseClientProvider),
      sessionId,
      period: polling.period,
      timeout: polling.timeout,
      active: () => mounted,
    ).listen(
      _onConfirm,
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _phase = _Phase.idle;
          _error = "Couldn't confirm this checkout. Please start again.";
        });
      },
      onDone: () {
        if (!mounted || _phase != _Phase.waiting) return;
        setState(() {
          _note = "We haven't seen your payment yet. If you paid, check again.";
        });
      },
    );
  }

  void _onConfirm(CollectionPurchaseConfirmation answer) {
    if (!mounted || _closing) return;
    switch (answer.state) {
      case CollectionConfirmState.granted:
        _close(_Granted(answer));
      case CollectionConfirmState.processing:
        setState(() {
          _phase = _Phase.waiting;
          _note =
              'Your payment is processing. The collection unlocks when it clears.';
        });
      case CollectionConfirmState.open:
        if (_phase == _Phase.checking) {
          setState(() {
            _phase = _Phase.waiting;
            _note = "We haven't seen your payment yet.";
          });
        }
      case CollectionConfirmState.expired:
        _failed('expired');
        setState(() {
          _phase = _Phase.idle;
          _sessionId = null;
          _note = null;
          _error = 'That checkout expired. Nothing was charged.';
        });
      case CollectionConfirmState.refunded:
        _failed('refunded');
        setState(() {
          _phase = _Phase.idle;
          _sessionId = null;
          _note = null;
          _error = 'That payment was refunded.';
        });
    }
  }

  void _onReturn(CollectionCheckoutReturn link) {
    if (!mounted || _closing) return;
    if (!link.succeeded) {
      unawaited(_poll?.cancel());
      setState(() {
        _phase = _Phase.idle;
        _note = 'Checkout was canceled. Nothing was charged.';
        _error = null;
      });
      return;
    }
    // A return for another session: adopt it only when this dialog has none.
    if (_sessionId != null && link.sessionId != _sessionId) return;
    _sessionId = link.sessionId;
    unawaited(_checkNow());
  }

  /// "I've paid, check again": one confirm now, then keep watching.
  Future<void> _checkNow() async {
    final sessionId = _sessionId;
    if (sessionId == null || _phase == _Phase.checking || _closing) return;
    // One question at a time: the poll restarts after this answer.
    unawaited(_poll?.cancel());
    _poll = null;
    setState(() {
      _phase = _Phase.checking;
      _error = null;
    });
    try {
      final answer = await ref
          .read(collectionPurchaseClientProvider)
          .confirm(sessionId);
      if (!mounted || _closing) return;
      _onConfirm(answer);
      if (!answer.state.isFinal) {
        if (_phase == _Phase.checking) setState(() => _phase = _Phase.waiting);
        _startPolling();
      }
    } catch (_) {
      if (!mounted || _closing) return;
      setState(() {
        _phase = _Phase.waiting;
        _error = "Couldn't reach ChessEver. Check your connection.";
      });
      // Keep watching: the payment may still arrive.
      _startPolling();
    }
  }

  Future<void> _reopenCheckout() async {
    final url = _checkoutUrl;
    if (url == null) return;
    await ref.read(collectionCheckoutLauncherProvider)(Uri.parse(url));
  }

  /// "Restore purchase": a purchase made on another device, or one whose
  /// confirmation this dialog missed, is the server's to know. Ownership is
  /// read again; nothing is charged.
  Future<void> _restore() async {
    if (_restoring || _phase != _Phase.idle) return;
    setState(() {
      _restoring = true;
      _error = null;
      _note = null;
    });
    ref.invalidate(ownedCollectionIdsProvider);
    try {
      final status = await ref
          .read(collectionPurchaseClientProvider)
          .status(_collection.slug);
      if (!mounted) return;
      setState(() {
        _status = status;
        if (status.owned) {
          _owned = true;
        } else {
          _note = 'No purchase to restore for this collection.';
        }
      });
    } on CollectionPurchaseException catch (e) {
      if (!mounted) return;
      if (e.premiumIncluded) {
        _close(const _PremiumIncluded());
        return;
      }
      setState(
        () => _error = "Couldn't check your purchases. Please try again.",
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = "Couldn't check your purchases. Please try again.",
      );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _getPremium() async {
    if (_premiumOpening) return;
    setState(() => _premiumOpening = true);
    final premium = await showCollectionMembershipPaywall(
      context,
      surface: 'collection_purchase',
    );
    if (!mounted) return;
    setState(() => _premiumOpening = false);
    if (!premium) return;
    if (_mode.premiumReads) {
      _close(const _PremiumIncluded());
      return;
    }
    // A new member sees their Premium price.
    await _loadStatus();
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final mode = _mode;
    final price = _priceLabel;
    final subscribed = ref.watch(subscriptionProvider).isSubscribed;
    final discount =
        mode == CollectionMode.paidDiscount &&
        _premiumLabel != null &&
        _fullLabel != null;
    final idle = _phase == _Phase.idle && !_restoring;
    final (String label, VoidCallback? onPress, bool busy) = switch (_phase) {
      _ when _owned => (
        'Open the collection',
        () => _close(const _AlreadyOwned()),
        false,
      ),
      _ when _salesClosed => ('Sales are paused', null, false),
      _Phase.idle => (
        price == null ? 'Buy this collection' : 'Buy for $price',
        _restoring ? null : _buy,
        false,
      ),
      _Phase.opening => ('Opening checkout…', null, true),
      _Phase.waiting => ("I've paid, check again", _checkNow, false),
      _Phase.checking => ('Checking your payment…', null, true),
    };
    final premiumLine = switch (mode) {
      _ when _owned => null,
      CollectionMode.premiumOrPaid => 'Free with Premium',
      CollectionMode.paidDiscount when discount && _paysPremiumPrice =>
        'Your Premium price. ${_fullLabel!} without Premium.',
      CollectionMode.paidDiscount when discount =>
        '$_premiumLabel with Premium',
      _ => 'Yours to keep, on every device.',
    };
    final String? premiumPlate;
    if (_owned || subscribed || _salesClosed) {
      premiumPlate = null;
    } else if (mode == CollectionMode.premiumOrPaid) {
      premiumPlate = 'Get Premium, read free';
    } else if (discount && !_paysPremiumPrice) {
      premiumPlate = 'Get Premium, pay $_premiumLabel';
    } else {
      premiumPlate = null;
    }
    return _PurchaseLayout(
      collection: collection,
      price: _owned ? null : price,
      headline: _owned ? 'You own this collection.' : null,
      premiumLine: premiumLine,
      lead: CollectionPurchasePlate(
        key: const ValueKey('collection-purchase-buy'),
        label: label,
        busy: busy,
        onPress: onPress,
        icon: _owned ? Icons.menu_book_rounded : null,
        autofocus: true,
      ),
      second:
          premiumPlate == null || _phase != _Phase.idle
              ? null
              : CollectionPurchasePlate(
                key: const ValueKey('collection-purchase-premium'),
                label: premiumPlate,
                tone: CollectionPurchasePlateTone.tinted,
                icon: Icons.workspace_premium_outlined,
                busy: _premiumOpening,
                busyLabel: 'Opening Premium…',
                onPress:
                    idle && !_premiumOpening
                        ? () => unawaited(_getPremium())
                        : null,
              ),
      status: [
        if (_phase == _Phase.waiting || _phase == _Phase.checking)
          _WaitingLine(
            onReopen:
                _checkoutUrl == null
                    ? null
                    : () => unawaited(_reopenCheckout()),
          ),
        if (_note != null) _StatusText(_note!),
        if (_salesClosed)
          const _StatusText('Sales are paused. Please try again later.'),
        if (_error != null) _StatusText(_error!, error: true),
      ],
      restoreLabel:
          _owned ? null : (_restoring ? 'Restoring…' : 'Restore purchase'),
      onRestore:
          _owned || !idle || _statusLoading
              ? null
              : () => unawaited(_restore()),
      onNotNow:
          _phase == _Phase.opening || _phase == _Phase.checking
              ? null
              : () => Navigator.of(context).maybePop(),
      copyLine: collectionBuyerCopyLine(collection),
      footnote:
          _owned ? null : 'Prices in USD. Checkout may show your currency.',
    );
  }
}

/// The one layout of the buy dialog, Stripe and store alike (CONTRACT
/// §11.6): the cover mark, the title and author, the price large, the
/// Premium line, the Buy plate in the accent with Get Premium under it,
/// what is happening now, the quiet Restore and Not now links, the copy
/// rule in one line and the price note.
class _PurchaseLayout extends StatelessWidget {
  const _PurchaseLayout({
    required this.collection,
    required this.lead,
    this.price,
    this.headline,
    this.premiumLine,
    this.second,
    this.status = const [],
    this.restoreLabel,
    this.onRestore,
    this.onNotNow,
    this.copyLine,
    this.footnote,
  });

  final Collection collection;
  final String? price;

  /// Stands in for the price ("You own this collection.").
  final String? headline;
  final String? premiumLine;
  final Widget lead;
  final Widget? second;
  final List<Widget> status;
  final String? restoreLabel;
  final VoidCallback? onRestore;
  final VoidCallback? onNotNow;
  final String? copyLine;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final credit = collectionCredit(collection);
    return Stack(
      children: [
        DesktopScrollHost(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 30, 28, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: CollectionPurchaseCoverMark(
                    coverUrl: collection.coverUrl,
                    kind: collection.kind,
                  ),
                ),
                const SizedBox(height: 18),
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(
                    collection.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 19,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (credit != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'by $credit',
                    key: const ValueKey('collection-purchase-author'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Semantics(
                  liveRegion: true,
                  child: Column(
                    children: [
                      if (headline != null)
                        Text(
                          headline!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 21,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else if (price != null)
                        Text(
                          price!,
                          key: const ValueKey('collection-purchase-price'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 44,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      if (premiumLine != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          premiumLine!,
                          key: const ValueKey(
                            'collection-purchase-premium-line',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 14,
                            height: 1.4,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                lead,
                if (second != null) ...[const SizedBox(height: 10), second!],
                for (final line in status) ...[
                  const SizedBox(height: 12),
                  line,
                ],
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    if (restoreLabel != null)
                      CollectionPurchaseQuietLink(
                        key: const ValueKey('collection-purchase-restore'),
                        label: restoreLabel!,
                        onTap: onRestore,
                      ),
                    CollectionPurchaseQuietLink(
                      key: const ValueKey('collection-purchase-not-now'),
                      label: 'Not now',
                      onTap: onNotNow,
                    ),
                  ],
                ),
                if (copyLine != null || footnote != null) ...[
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: context.chessColors.divider,
                  ),
                  const SizedBox(height: 12),
                ],
                if (copyLine != null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.content_copy_rounded,
                        size: 13,
                        color: context.chessColors.secondary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          copyLine!,
                          key: const ValueKey('collection-purchase-copy-rule'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (footnote != null) ...[
                  if (copyLine != null) const SizedBox(height: 4),
                  Text(
                    footnote!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.foreground.withValues(
                        alpha: 0.5,
                      ),
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: DesktopDialogIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            onPress: () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    );
  }
}

/// A line of what is happening now: a note, or an error in red.
class _StatusText extends StatelessWidget {
  const _StatusText(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(
      color: error ? context.chessColors.error : context.chessColors.secondary,
      fontSize: 12.5,
      height: 1.4,
    ),
  );
}

/// "Finish paying in your browser." with the way back to Checkout.
class _WaitingLine extends StatelessWidget {
  const _WaitingLine({this.onReopen});

  final VoidCallback? onReopen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: DesktopSpinner(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Finish paying in your browser. This unlocks as soon as the payment arrives.',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
          if (onReopen != null) ...[
            const SizedBox(width: 4),
            CollectionPurchaseQuietLink(
              label: 'Open checkout',
              onTap: onReopen,
            ),
          ],
        ],
      ),
    );
  }
}
