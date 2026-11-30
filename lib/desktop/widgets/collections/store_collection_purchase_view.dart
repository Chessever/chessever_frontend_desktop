part of 'collection_purchase_dialog.dart';

/// The buy dialog's content in the Mac App Store edition (CONTRACT §9): the
/// same frame, header and type as the Stripe dialog, with the store's own
/// localized price and Apple in-app purchase. It never names Stripe, a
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

enum _StorePhase { loading, idle, buying }

class _StoreCollectionPurchaseViewState
    extends ConsumerState<StoreCollectionPurchaseView> {
  _StorePhase _phase = _StorePhase.loading;
  StoreCollectionQuote? _quote;
  bool _owned = false;
  bool _salesClosed = false;
  String? _note;
  String? _error;

  /// Set once this dialog has asked to close (see the Stripe view).
  bool _closing = false;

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
        'provider': kCollectionOffersMacAppStore,
      },
    );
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
        .buy(_collection, quote);
    if (!mounted || _closing) return;
    switch (result) {
      case CollectionBuyResult.granted:
        _close(
          _Granted(
            CollectionPurchaseConfirmation(
              state: CollectionConfirmState.granted,
              collection: quote.status.collection,
            ),
          ),
        );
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

  Future<void> _seePremium() async {
    final premium = await showDesktopPremiumPaywall(
      context,
      surface: 'collection_purchase',
    );
    if (!mounted || !premium) return;
    await _loadQuote();
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final quote = _quote;
    final price = quote?.buy?.priceString;
    final fullPrice = quote?.full?.priceString;
    final premiumPrice = quote?.premium?.priceString;
    final paysPremium =
        quote?.status.viewerPrice == CollectionViewerPrice.premium;
    final discount =
        (quote?.status.mode ?? collection.mode) ==
            CollectionMode.paidDiscount &&
        fullPrice != null &&
        premiumPrice != null;
    final retry =
        quote == null ||
        (quote.forSale &&
            quote.salesOpen &&
            !quote.owned &&
            quote.buy == null &&
            !quote.hasCredit);
    final (String label, VoidCallback? onPress) = switch (_phase) {
      _ when _owned => (
        'Open the collection',
        () => _close(const _AlreadyOwned()),
      ),
      _StorePhase.loading => ('Loading the price…', null),
      _StorePhase.buying => ('Completing your purchase…', null),
      _ when _salesClosed => ('Sales are paused', null),
      _StorePhase.idle when _canBuy && price != null => (
        'Buy for $price',
        () => unawaited(_buy()),
      ),
      _StorePhase.idle when _canBuy => (
        'Unlock with your earlier purchase',
        () => unawaited(_buy()),
      ),
      _StorePhase.idle when retry => (
        'Try again',
        () => unawaited(_loadQuote()),
      ),
      _StorePhase.idle => ('Buy this collection', null),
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
                          if (discount && !paysPremium)
                            _PremiumPriceLine(
                              premiumPrice: premiumPrice,
                              onSeePremium: () => unawaited(_seePremium()),
                            )
                          else if (discount && paysPremium)
                            Text(
                              'Your Premium price. $fullPrice without Premium.',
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
                  if (_salesClosed && !_owned) ...[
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
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
