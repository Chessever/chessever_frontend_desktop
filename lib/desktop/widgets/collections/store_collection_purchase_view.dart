part of 'collection_purchase_dialog.dart';

/// The buy dialog's content in the Mac App Store edition (CONTRACT §9): the
/// same layout as the Stripe dialog ([_PurchaseLayout]), with the store's
/// own localized price and Apple in-app purchase. It never names Stripe, a
/// browser or the web, and never shows the ladder's dollars.
class StoreCollectionPurchaseView extends ConsumerStatefulWidget {
  const StoreCollectionPurchaseView({
    super.key,
    required this.collection,
    this.surface = 'collection',
  });

  final Collection collection;
  final String surface;

  @override
  ConsumerState<StoreCollectionPurchaseView> createState() =>
      _StoreCollectionPurchaseViewState();
}

enum _StorePhase { loading, idle, buying, restoring }

class _StoreCollectionPurchaseViewState
    extends ConsumerState<StoreCollectionPurchaseView> {
  _StorePhase _phase = _StorePhase.loading;
  StoreCollectionQuote? _quote;
  bool _owned = false;
  bool _salesClosed = false;
  bool _premiumOpening = false;
  String? _note;
  String? _error;

  /// Set once this dialog has asked to close (see the Stripe view).
  bool _closing = false;

  Collection get _collection => widget.collection;

  @override
  void initState() {
    super.initState();
    desktopCollectionPurchaseAnalytics('Collection Purchase Popup Shown', {
      ...collectionPurchaseEventProps(
        collection: _collection,
        provider: kCollectionOffersMacAppStore,
        surface: widget.surface,
      ),
      // The store edition never logs the ladder's dollars as a price shown.
      'usd_cents': null,
    });
    unawaited(_loadQuote());
  }

  Future<void> _loadQuote() async {
    if (mounted && _phase != _StorePhase.loading) {
      setState(() {
        _phase = _StorePhase.loading;
        _error = null;
      });
    }
    try {
      final quote = await ref
          .read(storeCollectionPurchaseFlowProvider)
          .quote(_collection);
      if (!mounted) return;
      final status = quote.status;
      // premium_or_paid for a Premium member: their membership opens it.
      if (status.mode == CollectionMode.premiumOrPaid &&
          status.premiumEligible &&
          !status.owned) {
        _close(const _PremiumIncluded());
        return;
      }
      setState(() {
        _quote = quote;
        _phase = _StorePhase.idle;
        _owned = quote.owned;
        _salesClosed = !quote.owned && quote.forSale && !quote.salesOpen;
        if (!quote.owned && !quote.forSale) {
          _error = 'This collection is not for sale right now.';
        } else if (quote.storeUnavailable && quote.salesOpen) {
          _error = "The App Store didn't return a price. Please try again.";
        }
      });
    } on CollectionPurchaseException catch (e) {
      if (!mounted) return;
      if (e.premiumIncluded) {
        _close(const _PremiumIncluded());
        return;
      }
      setState(() {
        _phase = _StorePhase.idle;
        if (e.alreadyOwned) {
          _owned = true;
        } else if (e.signInRequired) {
          _error = 'Sign in to buy this collection.';
        } else {
          _error = "Couldn't load the price. Please try again.";
        }
      });
    } catch (e) {
      debugPrint('[Collections] store quote unavailable: $e');
      if (!mounted) return;
      setState(() {
        _phase = _StorePhase.idle;
        _error = "Couldn't load the price. Please try again.";
      });
    }
  }

  void _close(_DialogResult result) {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop(result);
  }

  bool get _canBuy {
    final quote = _quote;
    if (quote == null || _owned || _salesClosed) return false;
    if (!quote.forSale || !quote.salesOpen) return false;
    return quote.buy != null || quote.hasCredit;
  }

  void _granted(StoreCollectionQuote? quote) => _close(
    _Granted(
      CollectionPurchaseConfirmation(
        state: CollectionConfirmState.granted,
        collection: quote?.status.collection,
      ),
    ),
  );

  Future<void> _buy() async {
    final quote = _quote;
    if (quote == null || _phase != _StorePhase.idle || !_canBuy) return;
    setState(() {
      _phase = _StorePhase.buying;
      _error = null;
      _note = null;
    });
    final result = await ref
        .read(storeCollectionPurchaseFlowProvider)
        .buy(_collection, quote, surface: widget.surface);
    if (!mounted || _closing) return;
    _settle(result, quote);
  }

  Future<void> _restore() async {
    if (_phase != _StorePhase.idle) return;
    setState(() {
      _phase = _StorePhase.restoring;
      _error = null;
      _note = null;
    });
    final result = await ref
        .read(storeCollectionPurchaseFlowProvider)
        .restore(_collection);
    if (!mounted || _closing) return;
    _settle(result, _quote);
  }

  void _settle(CollectionBuyResult result, StoreCollectionQuote? quote) {
    switch (result) {
      case CollectionBuyResult.granted:
        _granted(quote);
        return;
      case CollectionBuyResult.premiumIncluded:
        _close(const _PremiumIncluded());
        return;
      case CollectionBuyResult.cancelled:
        setState(() => _phase = _StorePhase.idle);
      case CollectionBuyResult.awaitingStore:
        setState(() {
          _phase = _StorePhase.idle;
          _note =
              'Your payment went through. It unlocks as soon as the App '
              'Store confirms it.';
        });
      case CollectionBuyResult.paymentPending:
        setState(() {
          _phase = _StorePhase.idle;
          _note =
              'Your payment is pending. It unlocks when the store '
              'approves it.';
        });
      case CollectionBuyResult.salesClosed:
        setState(() {
          _phase = _StorePhase.idle;
          _salesClosed = true;
        });
      case CollectionBuyResult.notForSale:
        setState(() {
          _phase = _StorePhase.idle;
          _error = 'This collection is not for sale right now.';
        });
      case CollectionBuyResult.signInRequired:
        setState(() {
          _phase = _StorePhase.idle;
          _error = 'Sign in to buy this collection.';
        });
      case CollectionBuyResult.nothingToRestore:
        setState(() {
          _phase = _StorePhase.idle;
          _note = 'No purchase to restore for this collection.';
        });
      case CollectionBuyResult.storeUnavailable:
        setState(() {
          _phase = _StorePhase.idle;
          _error =
              "The App Store couldn't complete the purchase. Please try again.";
        });
      case CollectionBuyResult.failed:
        setState(() {
          _phase = _StorePhase.idle;
          _error = "Couldn't complete the purchase. Please try again.";
        });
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
    final mode = _quote?.status.mode ?? _collection.mode;
    if (mode.premiumReads) {
      _close(const _PremiumIncluded());
      return;
    }
    await _loadQuote();
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final quote = _quote;
    final mode = quote?.status.mode ?? collection.mode;
    final price = quote?.buy?.priceString;
    final fullPrice = quote?.full?.priceString;
    final premiumPrice = quote?.premium?.priceString;
    final paysPremium =
        quote?.status.viewerPrice == CollectionViewerPrice.premium;
    final subscribed = ref.watch(subscriptionProvider).isSubscribed;
    final discount =
        mode == CollectionMode.paidDiscount &&
        fullPrice != null &&
        premiumPrice != null;
    final retry =
        quote == null ||
        (quote.forSale &&
            quote.salesOpen &&
            !quote.owned &&
            quote.buy == null &&
            !quote.hasCredit);
    final (String label, VoidCallback? onPress, bool busy) = switch (_phase) {
      _ when _owned => (
        'Open the collection',
        () => _close(const _AlreadyOwned()),
        false,
      ),
      _StorePhase.loading => ('Loading the price…', null, true),
      _StorePhase.buying => ('Completing your purchase…', null, true),
      _StorePhase.restoring => ('Restoring your purchase…', null, true),
      _ when _salesClosed => ('Sales are paused', null, false),
      _StorePhase.idle when _canBuy && price != null => (
        'Buy for $price',
        () => unawaited(_buy()),
        false,
      ),
      _StorePhase.idle when _canBuy => (
        'Unlock with your earlier purchase',
        () => unawaited(_buy()),
        false,
      ),
      _StorePhase.idle when retry => (
        'Try again',
        () => unawaited(_loadQuote()),
        false,
      ),
      _StorePhase.idle => ('Buy this collection', null, false),
    };
    final premiumLine = switch (mode) {
      _ when _owned => null,
      CollectionMode.premiumOrPaid => 'Free with Premium',
      CollectionMode.paidDiscount when discount && paysPremium =>
        'Your Premium price. $fullPrice without Premium.',
      CollectionMode.paidDiscount when discount =>
        '$premiumPrice with Premium',
      _ => 'Yours to keep, on every device.',
    };
    final String? premiumPlate;
    if (_owned || subscribed || _salesClosed) {
      premiumPlate = null;
    } else if (mode == CollectionMode.premiumOrPaid) {
      premiumPlate = 'Get Premium, read free';
    } else if (discount && !paysPremium) {
      premiumPlate = 'Get Premium, pay $premiumPrice';
    } else {
      premiumPlate = null;
    }
    final idle = _phase == _StorePhase.idle;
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
          premiumPlate == null || !idle
              ? null
              : CollectionPurchasePlate(
                key: const ValueKey('collection-purchase-premium'),
                label: premiumPlate,
                tone: CollectionPurchasePlateTone.tinted,
                icon: Icons.workspace_premium_outlined,
                busy: _premiumOpening,
                busyLabel: 'Opening Premium…',
                onPress:
                    _premiumOpening ? null : () => unawaited(_getPremium()),
              ),
      status: [
        if (_note != null) _StatusText(_note!),
        if (_salesClosed && !_owned)
          const _StatusText('Sales are paused. Please try again later.'),
        if (_error != null) _StatusText(_error!, error: true),
      ],
      restoreLabel:
          _owned
              ? null
              : (_phase == _StorePhase.restoring
                  ? 'Restoring…'
                  : 'Restore purchase'),
      onRestore: _owned || !idle ? null : () => unawaited(_restore()),
      onNotNow:
          _phase == _StorePhase.buying || _phase == _StorePhase.restoring
              ? null
              : () => Navigator.of(context).maybePop(),
      copyLine: collectionBuyerCopyLine(collection),
    );
  }
}
