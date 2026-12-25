import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/billing/mac_app_store_billing.dart';
import 'package:chessever/desktop/services/billing/premium_current_plan.dart';
import 'package:chessever/desktop/services/billing/premium_purchase.dart';
import 'package:chessever/desktop/services/desktop_subscription_stub.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/store_edition_legal.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Store prices and purchase actions. No web checkout or inferred trial price.
class MacAppStorePlans extends ConsumerStatefulWidget {
  const MacAppStorePlans({
    super.key,
    this.onAccountBound,
    this.benefits = true,
  });

  /// Names what every plan includes. Off where the screen already does.
  final bool benefits;

  final ValueChanged<String?>? onAccountBound;

  @override
  ConsumerState<MacAppStorePlans> createState() => _MacAppStorePlansState();
}

class _MacAppStorePlansState extends ConsumerState<MacAppStorePlans> {
  late Future<List<Package>> _packages;
  Package? _selected;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _packages =
        ref.read(desktopWindowRoleProvider) == DesktopWindowRole.main
            ? MacAppStoreBilling.instance.packages()
            : Future.value(const []);
  }

  Future<void> _run({Package? package}) async {
    if (_busy) return;
    if (!await ensureDesktopPermanentAccountForPurchase(context)) return;
    if (!mounted || _busy) return;
    final accountId = Supabase.instance.client.auth.currentUser?.id;
    if (accountId == null) return;
    widget.onAccountBound?.call(accountId);
    setState(() {
      _busy = true;
      _message = null;
    });
    final purchases = PremiumPurchases.instance..begin(accountId);
    try {
      final info =
          package == null
              ? await MacAppStoreBilling.instance.restore()
              : await MacAppStoreBilling.instance.purchase(package);
      final storeActive = MacAppStoreBilling.snapshotFrom(info).isActive;
      final confirmed = await DesktopSubscriptionNotifier.current
          ?.refreshAfterStoreTransaction(
            accountId: accountId,
            reconcile:
                () => MacAppStoreBilling.instance.reconcileStoreTransaction(
                  accountId: accountId,
                  expectActive: storeActive,
                ),
          );
      // Nothing was bought or found, so nothing is left to welcome.
      if (!storeActive && package == null) purchases.abandon(accountId);
      if (Supabase.instance.client.auth.currentUser?.id != accountId) return;
      if (mounted) {
        setState(() {
          _message =
              confirmed?.isActive == true
                  ? 'Premium is active on your ChessEver account.'
                  : storeActive
                  ? 'Your purchase has not been confirmed for this ChessEver account. Use Restore purchases to check again.'
                  : package == null
                  ? 'No active purchases were found for this Apple Account.'
                  : 'Your purchase is pending. Premium will appear when approved.';
        });
      }
    } on PlatformException catch (error) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      if (code != PurchasesErrorCode.paymentPendingError) {
        purchases.abandon(accountId);
      }
      if (mounted &&
          Supabase.instance.client.auth.currentUser?.id == accountId &&
          code != PurchasesErrorCode.purchaseCancelledError) {
        setState(
          () =>
              _message =
                  code == PurchasesErrorCode.paymentPendingError
                      ? 'Your purchase is awaiting approval from Apple.'
                      : 'The App Store could not complete this request. Please try again.',
        );
      }
    } catch (_) {
      if (mounted &&
          Supabase.instance.client.auth.currentUser?.id == accountId) {
        setState(
          () =>
              _message =
                  'Your membership could not be updated. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    BillingReturnWatch.instance.noteOpened(uri);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _message = 'This link could not be opened. Please retry.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(desktopWindowRoleProvider) == DesktopWindowRole.detached) {
      return Text(
        'Manage Premium in Settings in the main ChessEver window.',
        style: TextStyle(color: context.chessColors.secondary, height: 1.5),
      );
    }
    final subscription = ref.watch(subscriptionProvider);
    final subscribed = subscription.isSubscribed;
    final tone = PremiumTone.of(context);
    // An unknown membership is never a sale: no Subscribe until it is read.
    final checking =
        !subscribed && (subscription.isLoading || subscription.error != null);
    return FutureBuilder<List<Package>>(
      future: _packages,
      builder: (context, snapshot) {
        final packages = snapshot.data;
        final selected = _selected ?? packages?.last;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (subscribed)
              ..._memberPlans(subscription, packages)
            else if (checking)
              Text(
                subscription.isLoading
                    ? kPremiumCheckingPlanLabel
                    : 'Your membership could not be checked. Try again in '
                        'a moment.',
                style: TextStyle(color: context.chessColors.secondary),
              )
            else
              // App Review 3.1.2(c): say what the subscription is and unlocks
              // before the purchase button, and also while Apple's prices are
              // loading or missing.
              ..._subscriptionIntro(context),
            if (subscribed || checking)
              const SizedBox.shrink()
            else if (snapshot.hasError) ...[
              Text(
                'App Store prices could not be loaded.',
                style: TextStyle(color: context.chessColors.secondary),
              ),
              const SizedBox(height: 12),
              DesktopDialogButton(
                label: 'Retry loading prices',
                onPress:
                    () => setState(() {
                      _selected = null;
                      _packages = MacAppStoreBilling.instance.packages();
                    }),
              ),
            ] else if (packages == null)
              Text(
                'Loading App Store prices…',
                style: TextStyle(color: context.chessColors.secondary),
              )
            else ...[
              PremiumPlanSwitch<Package>(
                plans: packages.reversed.toList(),
                selected: selected!,
                title:
                    (package) =>
                        _MacAppStorePlan.of(package).unit == 'year'
                            ? 'Annual'
                            : 'Monthly',
                tone: tone,
                onChanged:
                    _busy
                        ? null
                        : (package) => setState(() => _selected = package),
              ),
              const SizedBox(height: 18),
              Text.rich(
                TextSpan(
                  text: _MacAppStorePlan.of(selected).price,
                  children: [
                    TextSpan(
                      text: ' per ${_MacAppStorePlan.of(selected).unit}',
                      style: TextStyle(
                        color: tone.quiet,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: tone.ink,
                  fontSize: 44,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _MacAppStorePlan.of(selected).summary,
                style: TextStyle(color: tone.quiet, fontSize: 13, height: 1.5),
              ),
            ],
            if (!subscribed && !checking && selected != null) ...[
              const SizedBox(height: 16),
              WebPremiumCheckoutButton(
                tone: tone,
                label:
                    _busy
                        ? 'Waiting for the App Store…'
                        : _MacAppStorePlan.of(selected).subscribeLabel,
                onPress: _busy ? null : () => _run(package: selected),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Payment is charged to your Apple Account at confirmation of '
              'purchase. The subscription renews automatically at the same '
              'price for the same period unless cancelled at least 24 hours '
              'before the current period ends. Manage or cancel in your App '
              'Store account settings.',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DesktopDialogButton(
                  label: 'Restore purchases',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress: _busy ? null : () => _run(),
                ),
                DesktopDialogButton(
                  label: kPremiumManageSubscriptionLabel,
                  tone: DesktopDialogButtonTone.ghost,
                  onPress:
                      () =>
                          _open('https://apps.apple.com/account/subscriptions'),
                ),
                DesktopDialogButton(
                  label: 'Privacy policy',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress:
                      () => unawaited(showLegalPage(context, SitePage.privacy)),
                ),
                DesktopDialogButton(
                  label: 'Terms of use',
                  tone: DesktopDialogButtonTone.ghost,
                  onPress:
                      () => unawaited(showLegalPage(context, SitePage.terms)),
                ),
              ],
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

extension on _MacAppStorePlansState {
  /// The subscription, its two lengths and what both unlock.
  List<Widget> _subscriptionIntro(BuildContext context) => [
    Text(
      'ChessEver Premium is an auto-renewable subscription, monthly or '
      'annual. ${widget.benefits ? 'Every plan includes:' : 'Both plans include everything.'}',
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
    ),
    const SizedBox(height: 10),
    if (widget.benefits)
      for (final benefit in kPremiumPlanBenefits) PremiumPlanBenefit(benefit),
    const SizedBox(height: 10),
  ];

  /// A member's view of the App Store plans: their own plan marked and off,
  /// the other one a switch Apple makes inside the subscription group. A
  /// member this Mac's products do not bill (the website, the phone, a
  /// Lifetime purchase) is told where they subscribed and buys nothing here.
  List<Widget> _memberPlans(
    SubscriptionState subscription,
    List<Package>? packages,
  ) {
    final productId = subscription.productId ?? '';
    Package? own;
    for (final package in packages ?? const <Package>[]) {
      if (package.storeProduct.identifier == productId) own = package;
    }
    final member = PremiumMembership.of(
      subscription,
      period: own == null ? null : _MacAppStorePlan.periodOf(own),
    );
    final note = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 12,
      height: 1.5,
    );
    if (member == null || packages == null || packages.isEmpty) {
      return [
        Text(
          'Your ChessEver Premium membership is active.',
          style: TextStyle(color: context.chessColors.secondary),
        ),
      ];
    }
    final now = DateTime.now();
    final rows = <Widget>[];
    String? shownNote;
    for (final package in packages) {
      final plan = _MacAppStorePlan.of(package);
      final offer = premiumPlanOffer(
        subscription: subscription,
        membership: member,
        plan: _MacAppStorePlan.periodOf(package),
        sellingStore: PremiumStore.appStore,
        // Only a product of this offering can be changed by Apple here.
        sameStore: own != null,
        buyLabel: plan.subscribeLabel,
        now: now,
        storeEdition: true,
      );
      final switching = offer.status == PremiumPlanStatus.switchTo;
      rows
        ..add(
          DesktopDialogButton(
            label:
                offer.isCurrent
                    ? '${plan.choiceLabel} · $kPremiumCurrentPlanLabel'
                    : switching
                    ? (_busy ? 'Waiting for App Store…' : offer.label)
                    : '${plan.choiceLabel} · ${offer.label}',
            tone:
                switching
                    ? DesktopDialogButtonTone.primary
                    : DesktopDialogButtonTone.ghost,
            fillWidth: true,
            icon: offer.isCurrent ? Icons.check_rounded : null,
            onPress: switching && !_busy ? () => _run(package: package) : null,
          ),
        )
        ..add(const SizedBox(height: 4));
      if (offer.isCurrent && offer.renewal != null) {
        rows.add(Text(offer.renewal!, style: note));
      }
      // App Review 3.1.2(c): a switch says what it buys before the button.
      if (switching) rows.add(Text(plan.summary, style: note));
      rows.add(const SizedBox(height: 8));
      shownNote ??= offer.note;
    }
    // Where the member subscribed is said once, under the plans.
    if (shownNote != null) rows.add(Text(shownNote, style: note));
    return rows;
  }
}

/// Names one App Store package in plain terms: the subscription, its length
/// and the localized price Apple bills, plus any introductory offer.
class _MacAppStorePlan {
  const _MacAppStorePlan({
    required this.name,
    required this.length,
    required this.unit,
    required this.price,
    this.introOffer,
  });

  factory _MacAppStorePlan.of(Package package) {
    final annual = package.packageType == PackageType.annual;
    final product = package.storeProduct;
    final intro = product.introductoryPrice;
    return _MacAppStorePlan(
      name: annual ? 'ChessEver Premium Annual' : 'ChessEver Premium Monthly',
      length: annual ? '1 year' : '1 month',
      unit: annual ? 'year' : 'month',
      price: product.priceString,
      introOffer:
          intro == null
              ? null
              : intro.price == 0
              ? 'Free for ${_period(intro.periodNumberOfUnits, intro.periodUnit)}'
              : '${intro.priceString} for the first '
                  '${_period(intro.periodNumberOfUnits * intro.cycles, intro.periodUnit)}',
    );
  }

  static PremiumPlanPeriod periodOf(Package package) =>
      package.packageType == PackageType.annual
          ? PremiumPlanPeriod.annual
          : PremiumPlanPeriod.monthly;

  final String name;
  final String length;
  final String unit;
  final String price;
  final String? introOffer;

  String get choiceLabel =>
      '${unit == 'year' ? 'Annual' : 'Monthly'}: $price per $unit';

  String get subscribeLabel => 'Subscribe for $price per $unit';

  String get summary {
    final offer = introOffer == null ? '' : '$introOffer, then ';
    return '$name: $length of ChessEver Premium, $offer$price per $unit. '
        'Renews automatically every $unit until cancelled.';
  }

  static String _period(int count, PeriodUnit unit) {
    final word = switch (unit) {
      PeriodUnit.day => 'day',
      PeriodUnit.week => 'week',
      PeriodUnit.month => 'month',
      PeriodUnit.year => 'year',
      PeriodUnit.unknown => 'period',
    };
    return '$count $word${count == 1 ? '' : 's'}';
  }
}
