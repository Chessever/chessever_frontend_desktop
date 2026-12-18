import 'dart:async';

import 'package:collection/collection.dart' show ListEquality;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/content/gift.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart'
    show sitePremiumClockProvider;
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

class SiteGiftPage extends StatelessWidget {
  const SiteGiftPage({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: kBackgroundColor,
    child: LayoutBuilder(
      builder: (context, page) {
        final inset = PageGrid.inset(page.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(inset, PageGrid.headerTop, inset, 64),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: kWhiteColor),
            child: LayoutBuilder(
              key: kSiteSectionBodyKey,
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 760;
                final titleSize = wide ? 44.0 : 32.0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PageGrid.space6,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        height: wide ? 205 : 140,
                        child: Image.asset(
                          'assets/site_pages/gift-winter-poster.png',
                          cacheWidth: 480,
                          cacheHeight: 216,
                          fit: BoxFit.cover,
                          semanticLabel: 'Winter gifts in a snowy chess square',
                        ),
                      ),
                    ),
                    Semantics(
                      header: true,
                      child: Text(
                        kGiftPage.title,
                        style: PageTitleRow.titleStyle.copyWith(
                          fontSize: titleSize,
                          height: 1.12,
                          letterSpacing: -titleSize * 0.015,
                        ),
                      ),
                    ),
                    Text(
                      kGiftPage.description,
                      style: _description.copyWith(fontSize: 16),
                    ),
                    if (isMacAppStore)
                      const Text(
                        'Gift checkout is available in the web app and direct-download editions.',
                        style: _description,
                      )
                    else
                      FTheme(
                        data: FThemes.zinc.dark,
                        child: _GiftComposer(wide: wide),
                      ),
                    const _DividerLine(),
                    const SiteFactsView(facts: kGiftFacts),
                  ],
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

const _description = TextStyle(color: kWhiteColor70, fontSize: 14, height: 1.5);

/// The composer field a checkout problem belongs to, so the message sits
/// under that field instead of beside the button.
@visibleForTesting
enum GiftProblemField { recipient, email, buyer, message, schedule }

/// The field [problem] (from [GiftDraft.problem]) is about, or null for a
/// problem that belongs to no one field (a server answer).
@visibleForTesting
GiftProblemField? giftProblemField(GiftDraft draft, String problem) {
  if (problem == 'Who is the gift for?') return GiftProblemField.recipient;
  if (problem.startsWith('Keep each name under')) {
    return draft.recipientName.trim().length > giftNameMaxLength
        ? GiftProblemField.recipient
        : GiftProblemField.buyer;
  }
  if (problem == 'Enter the email the gift should go to.') {
    return GiftProblemField.email;
  }
  if (problem == 'Sign the gift with your name.') {
    return GiftProblemField.buyer;
  }
  if (problem.startsWith('Keep the message to')) {
    return GiftProblemField.message;
  }
  if (problem.startsWith('Pick a') || problem.startsWith('Gifts can be')) {
    return GiftProblemField.schedule;
  }
  return null;
}

String _money(double value) => '\$${value.toStringAsFixed(2)}';

/// The price next to "A year of ChessEver Premium": the visitor's regional
/// annual price from the same quote as /premium, and while the holiday sale
/// runs, what HOLIDAYS27 takes it to (applied by checkout, with no code box).
/// Checkout reprices on the server, so a missing quote only says Stripe
/// shows the price.
class _GiftPrice extends ConsumerWidget {
  const _GiftPrice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices = ref.watch(sitePremiumPricesProvider);
    final now = ref.watch(sitePremiumClockProvider)();
    final sale = HolidayPhase.at(now) == HolidayPhase.sale;
    const priceStyle = TextStyle(
      color: kWhiteColor,
      fontSize: 17,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    const title = Expanded(
      child: Text(
        'A year of ChessEver Premium',
        style: PageTitleRow.sectionStyle,
      ),
    );
    final annual = prices.valueOrNull?.annual;
    if (annual == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(children: [title]),
          Text(
            prices.hasError
                ? 'One payment, it never renews. Stripe shows your price before you pay.'
                : 'One payment, it never renews.',
            style: _description,
          ),
        ],
      );
    }
    final discounted = SitePremiumPrices.holidayPrice(annual);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            title,
            if (sale)
              Row(
                key: const ValueKey('gift-price'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 8,
                children: [
                  Semantics(
                    label: 'Regular price ${_money(annual)}',
                    excludeSemantics: true,
                    child: Text(
                      _money(annual),
                      style: _description.copyWith(
                        decoration: TextDecoration.lineThrough,
                        decorationColor: kWhiteColor70,
                      ),
                    ),
                  ),
                  Text(_money(discounted), style: priceStyle),
                ],
              )
            else
              Text(
                _money(annual),
                key: const ValueKey('gift-price'),
                style: priceStyle,
              ),
          ],
        ),
        Text(
          sale
              // Gift checkout has no code box: the gift function applies
              // the campaign code itself, so the reader enters nothing.
              ? 'One payment, it never renews. ${HolidayPhase.saleCode} '
                  'brings it to ${_money(discounted)} at checkout, no code '
                  'to enter, until Dec 31.'
              : 'One payment, it never renews.',
          style: _description,
        ),
      ],
    );
  }
}

List<String> _texts(GiftDraft draft) => [
  draft.recipientName,
  draft.recipientEmail,
  draft.message,
  draft.buyerName,
  draft.time,
];

class _GiftComposer extends HookWidget {
  const _GiftComposer({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final recipient = useTextEditingController();
    final email = useTextEditingController();
    final message = useTextEditingController();
    final buyer = useTextEditingController();
    final clock = useTextEditingController(text: '08:00');
    final zone = useState('America/New_York');
    final day = useState<DateTime?>(
      defaultGiftDate(DateTime.now(), zone.value),
    );
    final sendNow = useState(false);
    final submitting = useState(false);
    final error = useState<String?>(null);
    final errorField = useState<GiftProblemField?>(null);
    // The texts the shown problem was found in. forui reports caret moves
    // (a field taking focus) through onChange too, so only a real edit
    // clears the problem.
    final errorTexts = useRef<List<String>?>(null);
    final focus = {
      for (final field in GiftProblemField.values) field: useFocusNode(),
    };
    final anchors = useMemoized(
      () => {for (final field in GiftProblemField.values) field: GlobalKey()},
    );
    useListenable(recipient);
    useListenable(message);
    useListenable(buyer);
    useListenable(clock);

    GiftDraft currentDraft() => GiftDraft(
      recipientName: recipient.text,
      recipientEmail: email.text,
      buyerName: buyer.text,
      message: message.text,
      sendNow: sendNow.value,
      day: day.value,
      time: clock.text,
      zone: zone.value,
    );

    Future<void> checkout() async {
      if (submitting.value) return;
      final draft = currentDraft();
      final problem = draft.problem(DateTime.now());
      final field = problem == null ? null : giftProblemField(draft, problem);
      error.value = problem;
      errorField.value = field;
      errorTexts.value = _texts(draft);
      if (problem != null) {
        // Bring the field the problem is about into view and put the caret
        // in it, so the message is read where it can be fixed.
        if (field != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = anchors[field]?.currentContext;
            if (target != null && target.mounted) {
              unawaited(
                Scrollable.ensureVisible(
                  target,
                  alignment: 0.2,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                ),
              );
            }
            focus[field]?.requestFocus();
          });
        }
        return;
      }
      submitting.value = true;
      try {
        final session =
            DesktopSupabaseInit.isInitialized
                ? Supabase.instance.client.auth.currentSession
                : null;
        WebEvent.beginCheckout.track(WebPlacement.gift);
        final uri = await createGiftCheckout(
          draft,
          accessToken:
              session?.user.isAnonymous == false ? session?.accessToken : null,
        );
        if (!context.mounted) return;
        if (!await launchDesktopAttachmentWebsite(uri) && context.mounted) {
          WebEvent.checkoutError.track(WebPlacement.gift);
          error.value = 'Could not open Stripe Checkout.';
        }
      } on GiftCheckoutException catch (failure) {
        WebEvent.checkoutError.track(WebPlacement.gift);
        if (context.mounted) error.value = failure.message;
      } catch (_) {
        WebEvent.checkoutError.track(WebPlacement.gift);
        if (context.mounted) {
          error.value = 'Could not reach ChessEver. Try again in a moment.';
        }
      } finally {
        if (context.mounted) submitting.value = false;
      }
    }

    void clearError() {
      error.value = null;
      errorField.value = null;
      errorTexts.value = null;
    }

    void edited() {
      final before = errorTexts.value;
      final now = _texts(currentDraft());
      if (before == null || !const ListEquality<String>().equals(before, now)) {
        clearError();
      }
    }

    Widget? fieldError(GiftProblemField field) =>
        errorField.value == field && error.value != null
            ? Text(error.value!)
            : null;
    Widget anchor(GiftProblemField field, Widget child) =>
        KeyedSubtree(key: anchors[field], child: child);
    final form = _GiftPanel(
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            _FieldPair(
              wide: wide,
              first: anchor(
                GiftProblemField.recipient,
                FTextField(
                  label: const Text('Their name'),
                  controller: recipient,
                  focusNode: focus[GiftProblemField.recipient],
                  error: fieldError(GiftProblemField.recipient),
                  enabled: !submitting.value,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(giftNameMaxLength),
                  ],
                  onChange: (_) => edited(),
                ),
              ),
              second: anchor(
                GiftProblemField.email,
                FTextField(
                  label: const Text('Their email'),
                  controller: email,
                  focusNode: focus[GiftProblemField.email],
                  error: fieldError(GiftProblemField.email),
                  keyboardType: TextInputType.emailAddress,
                  enabled: !submitting.value,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(giftEmailMaxLength),
                  ],
                  onChange: (_) => edited(),
                ),
              ),
            ),
            anchor(
              GiftProblemField.message,
              FTextField(
                label: const Text('Your message'),
                hint: 'A year of every tournament, live. Merry Christmas.',
                controller: message,
                focusNode: focus[GiftProblemField.message],
                error: fieldError(GiftProblemField.message),
                minLines: 3,
                maxLines: 5,
                enabled: !submitting.value,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(giftMessageMaxLength),
                ],
                onChange: (_) => edited(),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${message.text.length}/$giftMessageMaxLength',
                style: _description,
              ),
            ),
            anchor(
              GiftProblemField.buyer,
              FTextField(
                label: const Text('Signed'),
                controller: buyer,
                hint: 'Your name',
                focusNode: focus[GiftProblemField.buyer],
                error: fieldError(GiftProblemField.buyer),
                enabled: !submitting.value,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(giftNameMaxLength),
                ],
                onChange: (_) => edited(),
              ),
            ),
            const Text(
              'When should it arrive?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            DesktopSegmentedTabs<bool>(
              tabs: const [
                DesktopSegmentedTab(value: false, label: 'On a date'),
                DesktopSegmentedTab(value: true, label: 'Right after I pay'),
              ],
              selected: sendNow.value,
              wrap: true,
              onChanged: (value) {
                if (submitting.value) return;
                sendNow.value = value;
                clearError();
              },
            ),
            if (!sendNow.value) ...[
              _FieldPair(
                wide: wide,
                first: FDateField.calendar(
                  label: const Text('Day'),
                  initialDate: day.value,
                  enabled: !submitting.value,
                  onChange: (date) {
                    day.value = date;
                    clearError();
                  },
                ),
                second: anchor(
                  GiftProblemField.schedule,
                  FTextField(
                    label: const Text('Time (24-hour)'),
                    hint: '08:00',
                    controller: clock,
                    focusNode: focus[GiftProblemField.schedule],
                    error: fieldError(GiftProblemField.schedule),
                    enabled: !submitting.value,
                    onChange: (_) => edited(),
                  ),
                ),
              ),
              FSelect<String>(
                label: const Text('Their time zone'),
                initialValue: zone.value,
                enabled: !submitting.value,
                items: {
                  for (final name in giftTimeZones)
                    name.replaceAll('_', ' '): name,
                },
                onChange: (name) {
                  if (name != null) zone.value = name;
                  clearError();
                },
              ),
            ],
            const _DividerLine(),
            const _GiftPrice(),
            if (error.value case final failure? when errorField.value == null)
              Semantics(
                liveRegion: true,
                child: Text(failure, style: const TextStyle(color: kRedColor)),
              ),
            DesktopDialogButton(
              label:
                  submitting.value
                      ? 'Opening checkout…'
                      : 'Continue to checkout',
              tone: DesktopDialogButtonTone.primary,
              icon: FIcons.gift,
              onPress: submitting.value ? null : checkout,
            ),
            const Text(
              'Secure checkout by Stripe. You get a receipt, a link and a code to give by hand.',
              style: _description,
            ),
          ],
        ),
      ),
    );
    final preview = _GiftPreview(draft: currentDraft());
    return _FieldPair(wide: wide, first: form, second: preview);
  }
}

class _GiftPreview extends StatelessWidget {
  const _GiftPreview({required this.draft});
  final GiftDraft draft;

  @override
  Widget build(BuildContext context) {
    final at = draft.delivery;
    final arrival = switch ((draft.sendNow, at)) {
      (true, _) => 'Arrives as soon as you pay.',
      (_, final time?) =>
        'Arrives ${DateFormat("EEEE, MMMM d 'at' h:mm a").format(time)} ${time.timeZoneName}',
      _ => 'Choose a delivery date and time.',
    };
    final recipient = draft.recipientName.trim();
    final sender = draft.buyerName.trim();
    return _GiftPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(
            'What ${recipient.isEmpty ? 'they' : recipient} will open',
            style: PageTitleRow.sectionStyle,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: kBackgroundColor,
              border: Border.all(color: kDividerColor),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/site_pages/gift-king.png',
                    cacheWidth: 1200,
                    cacheHeight: 720,
                    semanticLabel:
                        'A chess king drawn in dots, snow drifting from its crown',
                    fit: BoxFit.fitWidth,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Text(
                          recipient.isEmpty ? 'Their name,' : '$recipient,',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${sender.isEmpty ? 'Someone who loves chess' : sender} gave you a year of ChessEver Premium.',
                          style: _description,
                        ),
                        if (draft.message.trim().isNotEmpty)
                          Text(draft.message.trim(), style: _description),
                        const Text(
                          'Open your gift',
                          style: TextStyle(
                            color: kPrimaryColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Text(arrival, style: _description),
        ],
      ),
    );
  }
}

class _FieldPair extends StatelessWidget {
  const _FieldPair({
    required this.wide,
    required this.first,
    required this.second,
  });
  final bool wide;
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) =>
      wide
          ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [Expanded(child: first), Expanded(child: second)],
          )
          : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [first, second],
          );
}

class _GiftPanel extends StatelessWidget {
  const _GiftPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: kBlack2Color,
      border: Border.all(color: kDividerColor),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(PageGrid.space5),
      child: child,
    ),
  );
}

class _DividerLine extends StatelessWidget {
  const _DividerLine();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 1, child: ColoredBox(color: kDividerColor));
}
