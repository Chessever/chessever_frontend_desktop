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

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/services/billing/collection_checkout_return.dart';
import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/billing/store_collection_purchase.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart'
    show CollectionCoverThumb;
import 'package:chessever/desktop/widgets/collections/collection_celebration.dart';
import 'package:chessever/desktop/widgets/collections/collection_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart'
    show showDesktopPremiumPaywall;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/services/analytics/analytics_service.dart';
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
    maxWidth: 520,
    maxHeight: (MediaQuery.sizeOf(context).height * 0.9).clamp(0.0, 640.0),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: kDividerColor),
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
      );
      return CollectionPurchaseOutcome.purchased;
    case _AlreadyOwned():
      container.invalidate(ownedCollectionIdsProvider);
      unawaited(confirmCollectionAccess(container, collection.slug));
      return CollectionPurchaseOutcome.owned;
    case _LeftPage():
      return CollectionPurchaseOutcome.leftForCheckout;
    case null:
      return CollectionPurchaseOutcome.dismissed;
  }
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
}) async {
  if (!confirmation.granted) return;
  final target = confirmation.collection;
  final slug = target?.slug ?? fallback?.slug;
  final title = target?.title ?? fallback?.title ?? 'Your collection';
  if (recordPurchase) {
    AnalyticsService.instance.trackEventDetached(
      'Collection Purchased',
      properties: {
        if (slug != null) 'collection_slug': slug,
        'provider': 'stripe',
        if (confirmation.amountMinor != null)
          'amount_minor': confirmation.amountMinor,
        if (confirmation.currency != null) 'currency': confirmation.currency,
      },
    );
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
  String? _error;
  String? _note;
  String? _sessionId;
  String? _checkoutUrl;
  bool _owned = false;

  /// Set once this dialog has asked to close. A popped route stays mounted
  /// through its exit transition, so a second answer arriving then (the
  /// poll and a return link both reporting "granted") must not pop again:
  /// that would close whatever lies under the dialog.
  bool _closing = false;
  StreamSubscription<CollectionPurchaseConfirmation>? _poll;
  StreamSubscription<CollectionCheckoutReturn>? _returns;

  Collection get _collection => widget.collection;

  @override
  void initState() {
    super.initState();
    AnalyticsService.instance.trackEventDetached(
      'Collection Purchase Popup Shown',
      properties: {
        'collection_slug': _collection.slug,
        'mode': _collection.mode.apiValue,
        'surface': widget.surface,
      },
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
    try {
      final status = await ref
          .read(collectionPurchaseClientProvider)
          .status(_collection.slug);
      if (!mounted) return;
      setState(() {
        _status = status;
        if (status.owned) _owned = true;
      });
    } catch (e) {
      // The offer on screen came from the catalog; checkout checks again.
      debugPrint('[Collections] purchase status unavailable: $e');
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
    AnalyticsService.instance.trackEventDetached(
      'Collection Purchase Started',
      properties: {
        'collection_slug': _collection.slug,
        'provider': 'stripe',
        'surface': widget.surface,
      },
    );
    final leavesPage = ref.read(collectionCheckoutLeavesPageProvider);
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
      setState(() {
        _phase = _Phase.idle;
        if (e.alreadyOwned) {
          _owned = true;
        } else {
          _error = e.userMessage;
        }
      });
    } catch (e) {
      if (!mounted) return;
      _failed('unexpected');
      setState(() {
        _phase = _Phase.idle;
        _error = "Couldn't start checkout. Please try again.";
      });
    }
  }

  void _failed(String code) => AnalyticsService.instance.trackEventDetached(
    'Collection Purchase Failed',
    properties: {
      'collection_slug': _collection.slug,
      'provider': 'stripe',
      'reason': code,
    },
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

  Future<void> _seePremium() async {
    final premium = await showDesktopPremiumPaywall(
      context,
      surface: 'collection_purchase',
    );
    if (!mounted || !premium) return;
    await _loadStatus();
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final price = _priceLabel;
    final discount =
        collection.mode == CollectionMode.paidDiscount &&
        _premiumLabel != null &&
        _fullLabel != null;
    final (String label, VoidCallback? onPress) = switch (_phase) {
      _ when _owned => (
        'Open the collection',
        () => _close(const _AlreadyOwned()),
      ),
      _ when _salesClosed => ('Sales are paused', null),
      _Phase.idle => (
        price == null ? 'Buy this collection' : 'Buy for $price',
        _buy,
      ),
      _Phase.opening => ('Opening checkout…', null),
      _Phase.waiting => ("I've paid, check again", _checkNow),
      _Phase.checking => ('Checking your payment…', null),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 14, 0),
          child: Row(
            children: [
              CollectionCoverThumb(
                coverUrl: collection.coverUrl,
                kind: collection.kind,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  collection.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kWhiteColor,
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              DesktopDialogIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Close',
                onPress: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: DesktopScrollHost(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_owned)
                          const Text(
                            'You own this collection.',
                            style: TextStyle(
                              color: kWhiteColor,
                              fontSize: 21,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        else ...[
                          if (price != null) ...[
                            Text(
                              price,
                              key: const ValueKey('collection-purchase-price'),
                              style: const TextStyle(
                                color: kWhiteColor,
                                fontSize: 46,
                                height: 1.1,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (discount && !_paysPremiumPrice)
                            _PremiumPriceLine(
                              premiumPrice: _premiumLabel!,
                              onSeePremium: () => unawaited(_seePremium()),
                            )
                          else if (discount && _paysPremiumPrice)
                            Text(
                              'Your Premium price. ${_fullLabel!} without Premium.',
                              style: const TextStyle(
                                color: kWhiteColor70,
                                fontSize: 14,
                                height: 1.4,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            )
                          else
                            const Text(
                              'Yours to keep, on every device.',
                              style: TextStyle(
                                color: kWhiteColor70,
                                fontSize: 14,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  WebPremiumCheckoutButton(label: label, onPress: onPress),
                  if (_phase == _Phase.waiting ||
                      _phase == _Phase.checking) ...[
                    const SizedBox(height: 14),
                    _WaitingLine(
                      onReopen:
                          _checkoutUrl == null
                              ? null
                              : () => unawaited(_reopenCheckout()),
                    ),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _note!,
                      style: const TextStyle(
                        color: kWhiteColor70,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (_salesClosed) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Sales are paused. Please try again later.',
                      style: TextStyle(
                        color: kWhiteColor70,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: kRedColor,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (!_owned) ...[
                    const SizedBox(height: 18),
                    const Text(
                      'Prices in USD. Checkout may show your currency.',
                      style: TextStyle(
                        color: kWhiteColor70,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "$19.99 with Premium. See Premium", the second half a quiet text link.
class _PremiumPriceLine extends StatelessWidget {
  const _PremiumPriceLine({
    required this.premiumPrice,
    required this.onSeePremium,
  });

  final String premiumPrice;
  final VoidCallback onSeePremium;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(
          '$premiumPrice with Premium.',
          style: const TextStyle(
            color: kWhiteColor70,
            fontSize: 14,
            height: 1.4,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        _TextLink(label: 'See Premium', onTap: onSeePremium),
      ],
    );
  }
}

/// "Finish paying in your browser." with the way back to Checkout.
class _WaitingLine extends StatelessWidget {
  const _WaitingLine({this.onReopen});

  final VoidCallback? onReopen;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(kWhiteColor70),
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Finish paying in your browser. This unlocks as soon as the payment arrives.',
            style: TextStyle(color: kWhiteColor70, fontSize: 12.5, height: 1.4),
          ),
        ),
        if (onReopen != null) ...[
          const SizedBox(width: 10),
          _TextLink(label: 'Open checkout', onTap: onReopen!),
        ],
      ],
    );
  }
}

/// A plain text link: a colour step on hover, no underline animation.
class _TextLink extends StatefulWidget {
  const _TextLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_TextLink> createState() => _TextLinkState();
}

class _TextLinkState extends State<_TextLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      link: true,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _hovered = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Text(
            widget.label,
            style: TextStyle(
              color: _hovered ? kWhiteColor70 : kWhiteColor,
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
