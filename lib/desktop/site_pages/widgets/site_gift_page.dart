import 'dart:async';

import 'package:collection/collection.dart' show ListEquality;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/web/gift_draft_memory.dart';
import 'package:chessever/web/holiday_strip.dart';
import 'package:chessever/web/sign_in_preview_time_zone.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/content/gift.dart';
import 'package:chessever/desktop/site_pages/widgets/gift_card.dart';
import 'package:chessever/desktop/site_pages/widgets/gift_scene.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show PremiumHeadline;
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';

class SiteGiftPage extends HookConsumerWidget {
  const SiteGiftPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final composer = useMemoized(GlobalKey.new);
    final fields = useMemoized(GlobalKey.new);
    final season = seasonLookOn(ref.watch(sitePremiumClockProvider)());
    final page = context.chessColors.background;
    return ColoredBox(
      color: page,
      child: LayoutBuilder(
        builder: (context, box) {
          final inset = PageGrid.marketingInset(box.maxWidth);
          final wide = box.maxWidth - 2 * inset >= 760;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  GiftScene(
                    skyHeight: wide ? 156 : (isMacAppStore ? 190 : 292),
                    page: page,
                    fireworks: season,
                    words: Rect.fromLTWH(
                      inset - 8,
                      0,
                      wide ? 520 : box.maxWidth,
                      wide ? 236 : 260,
                    ),
                  ),
                  Positioned(
                    left: inset,
                    right: inset,
                    top: wide ? 36 : 28,
                    child: _Opening(
                      wide: wide,
                      write: () {
                        // On a phone the card stands above the fields: go
                        // straight to where the writing happens.
                        final target =
                            (wide ? composer : fields).currentContext;
                        if (target == null) return;
                        unawaited(
                          Scrollable.ensureVisible(
                            target,
                            duration:
                                MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 420),
                            curve: Curves.easeInOutCubic,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              Padding(
                key: composer,
                padding: EdgeInsets.fromLTRB(inset, wide ? 40 : 28, inset, 64),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: context.chessColors.foreground),
                  child: Column(
                    key: kSiteSectionBodyKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isMacAppStore)
                        Text(
                          'Gifts can’t be bought in this edition.',
                          style: _description(context),
                        )
                      else
                        FTheme(
                          data: context.chessColors.forui,
                          child: _GiftComposer(wide: wide, fields: fields),
                        ),
                      SizedBox(height: wide ? 64 : 48),
                      const SiteFactsView(facts: kGiftFacts),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

TextStyle _description(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 14, height: 1.5);

/// The words in the night sky: what this is, what it costs, where to start.
class _Opening extends StatelessWidget {
  const _Opening({required this.wide, required this.write});
  final bool wide;
  final VoidCallback write;

  @override
  Widget build(BuildContext context) {
    const quiet = Color(0xFFD5E0E7);
    // Clicks beside the button belong to the sky.
    final words = IgnorePointer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PremiumHeadline(
            kGiftPage.title,
            size: wide ? 72 : 46,
            color: const Color(0xFFFFFFFF),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              kGiftPage.description,
              style: TextStyle(
                color: quiet,
                fontSize: wide ? 17 : 16,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        words,
        if (!isMacAppStore) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 18,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _LampButton(label: 'Write the card', onPress: write),
              const IgnorePointer(
                child: _GiftPrice(color: Color(0xFFFFFFFF), quiet: quiet),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The page's one action, lit like the café windows and the season strip.
class _LampButton extends HookWidget {
  const _LampButton({required this.label, required this.onPress});
  final String label;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    return MouseRegion(
      cursor: onPress == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: DesktopKeyboardAction(
        label: label,
        focusRingRadius: 6,
        onPress: onPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            color:
                hovered.value && onPress != null
                    ? const Color(0xFFFFD08A)
                    : const Color(0xFFF2B65C),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF1A1206),
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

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

/// What the gift costs: the visitor's regional annual price from the same
/// quote as /premium. While the sale runs, gift checkout takes HOLIDAYS27
/// off by itself (GIFT_PROMOTION_CODES of the `gift` function), so this is
/// the price Stripe asks for. Without a quote nothing is guessed: Stripe
/// shows the price before payment.
class _GiftPrice extends ConsumerWidget {
  const _GiftPrice({required this.color, required this.quiet, this.size = 22});
  final Color color;
  final Color quiet;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final annual = ref.watch(sitePremiumPricesProvider).valueOrNull?.annual;
    final sale =
        HolidayPhase.at(ref.watch(sitePremiumClockProvider)()) ==
        HolidayPhase.sale;
    final note = TextStyle(color: quiet, fontSize: 14, height: 1.4);
    if (annual == null) {
      return Text('One payment. It never renews.', style: note);
    }
    final price = _money(
      sale ? SitePremiumPrices.holidayPrice(annual) : annual,
    );
    final until = DateFormat(
      'MMMM d',
      'en_US',
    ).format(HolidayPhase.saleEnd.toLocal());
    return Semantics(
      label:
          sale
              ? '$price for the year instead of ${_money(annual)}, until $until'
              : '$price for the year',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: price,
              children: [
                if (sale) const TextSpan(text: '  '),
                if (sale)
                  TextSpan(
                    text: _money(annual),
                    style: TextStyle(
                      color: quiet,
                      fontSize: size * .68,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: quiet,
                    ),
                  ),
              ],
            ),
            key: const ValueKey('gift-price'),
            style: TextStyle(
              color: color,
              fontSize: size,
              height: 1.2,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            sale ? 'Holiday price until $until' : 'For the whole year',
            style: note,
          ),
        ],
      ),
    );
  }
}

/// Words for someone who has none yet, for each front.
List<String> _ideas(GiftCardFront front, DateTime day) => switch (front) {
  GiftCardFront.christmas => const [
    'Merry Christmas! A year of every tournament, live. '
        'Save me a game over the holidays.',
    'Something for Christmas morning, and for every round after it.',
    'Merry Christmas to my favorite opponent.',
  ],
  GiftCardFront.newYear => [
    'Happy New Year! May ${day.month == 12 ? day.year + 1 : day.year} '
        'be your best year of chess.',
    'A new year, and every game in it.',
    'Happy New Year to my favorite opponent.',
  ],
  GiftCardFront.king => const [
    'Happy birthday! A year of every tournament, live.',
    'For all the games we still have to play.',
    'Thank you. Enjoy every move.',
  ],
};

/// Which suggestion [message] is, or null for the buyer's own words.
int? _suggested(String message) {
  if (message.isEmpty) return null;
  final today = DateTime.now();
  for (final front in GiftCardFront.values) {
    final index = _ideas(front, today).indexOf(message);
    if (index >= 0) return index;
  }
  return null;
}

List<String> _texts(GiftDraft draft) => [
  draft.recipientName,
  draft.recipientEmail,
  draft.message,
  draft.buyerName,
  draft.time,
];

String _clock(int hour) => switch (hour) {
  0 => 'Midnight',
  12 => 'Noon',
  < 12 => '$hour:00 AM',
  _ => '${hour - 12}:00 PM',
};

class _GiftComposer extends HookConsumerWidget {
  const _GiftComposer({required this.wide, required this.fields});
  final bool wide;

  /// Marks the first step, for the opening's button.
  final GlobalKey fields;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A member may give Premium too. Say plainly that this buys a gift for
    // someone else and leaves their own plan alone.
    final member = ref.watch(
      subscriptionProvider.select((state) => state.isSubscribed),
    );
    final now = ref.watch(sitePremiumClockProvider);
    // Back from Stripe without paying: the card is as it was left.
    final saved = useMemoized(() => GiftDraft.decode(takeGiftDraft()));
    final recipient = useTextEditingController(text: saved?.recipientName);
    final email = useTextEditingController(text: saved?.recipientEmail);
    final message = useTextEditingController(text: saved?.message);
    final buyer = useTextEditingController(text: saved?.buyerName);
    final zone = useState<String>(
      useMemoized(
        () =>
            saved?.zone ??
            giftHomeZone(
              now(),
              reported: kIsWeb ? signInPreviewTimeZone() : null,
            ),
      ),
    );
    final moments = giftMoments(now(), zone.value);
    final picked = useState(
      saved == null
          ? defaultGiftMoment(moments.keys)
          : saved.sendNow
          ? GiftMoment.now
          : moments.entries
                  .where(
                    (entry) =>
                        entry.key != GiftMoment.now &&
                        entry.key != GiftMoment.otherDay &&
                        entry.value == saved.day &&
                        saved.time == giftMorning,
                  )
                  .firstOrNull
                  ?.key ??
              GiftMoment.otherDay,
    );
    // A holiday morning can pass while the page is open.
    final moment =
        moments.containsKey(picked.value) ? picked.value : GiftMoment.now;
    final otherDay = useState<DateTime?>(
      saved?.day ?? moments[GiftMoment.otherDay],
    );
    final otherTime = useState(saved?.time ?? giftMorning);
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

    final day =
        moment == GiftMoment.otherDay ? otherDay.value : moments[moment];
    GiftDraft currentDraft() => GiftDraft(
      recipientName: recipient.text,
      recipientEmail: email.text,
      buyerName: buyer.text,
      message: message.text,
      sendNow: moment == GiftMoment.now,
      day: day,
      time: moment == GiftMoment.otherDay ? otherTime.value : giftMorning,
      zone: zone.value,
    );
    final front = GiftCardFront.on(day ?? moments[GiftMoment.now]!);
    final ideas = _ideas(front, day ?? moments[GiftMoment.now]!);

    Future<void> checkout() async {
      if (submitting.value) return;
      final draft = currentDraft();
      final problem = draft.problem(now());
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
        rememberGiftDraft(draft.encode());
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
            // The kit's dark theme draws errors in a red too dark to read.
            ? Text(
              error.value!,
              style: TextStyle(color: context.chessColors.error),
            )
            : null;
    Widget anchor(GiftProblemField field, Widget child) =>
        KeyedSubtree(key: anchors[field], child: child);

    // Offered only while it cannot replace the buyer's own words.
    final canSuggest =
        message.text.trim().isEmpty || _suggested(message.text) != null;
    void suggest() {
      final next = ideas[(ideas.indexOf(message.text) + 1) % ideas.length];
      message.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      edited();
    }

    final words = Column(
      key: fields,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const _StepTitle('Write the card'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Expanded(
              child: anchor(
                GiftProblemField.recipient,
                FTextField(
                  label: const Text('To'),
                  hint: 'Their name',
                  controller: recipient,
                  focusNode: focus[GiftProblemField.recipient],
                  error: fieldError(GiftProblemField.recipient),
                  enabled: !submitting.value,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(giftNameMaxLength),
                  ],
                  onChange: (_) => edited(),
                ),
              ),
            ),
            Expanded(
              child: anchor(
                GiftProblemField.buyer,
                FTextField(
                  label: const Text('From'),
                  hint: 'Your name',
                  controller: buyer,
                  focusNode: focus[GiftProblemField.buyer],
                  error: fieldError(GiftProblemField.buyer),
                  enabled: !submitting.value,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(giftNameMaxLength),
                  ],
                  onChange: (_) => edited(),
                ),
              ),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            anchor(
              GiftProblemField.message,
              FTextField(
                label: const Text('Message'),
                hint: 'In your own words',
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
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  if (canSuggest && !submitting.value)
                    DesktopKeyboardAction(
                      label: 'Suggest a message',
                      focusRingRadius: 4,
                      onPress: suggest,
                      child: Text(
                        message.text.isEmpty
                            ? 'Suggest a message'
                            : 'Suggest another',
                        style: TextStyle(
                          color: context.chessColors.accent,
                          fontSize: 14,
                          height: 2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '${message.text.length}/$giftMessageMaxLength',
                    style: _description(context).copyWith(
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );

    final delivery = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const _StepTitle('Choose when it arrives'),
        _MomentPicker(
          moments: moments,
          selected: moment,
          onSelect: (value) {
            if (submitting.value) return;
            picked.value = value;
            // A suggestion follows the card; the buyer's own words stay.
            if (_suggested(message.text) case final index?) {
              final arrival =
                  (value == GiftMoment.otherDay ? otherDay.value : null) ??
                  moments[value]!;
              message.text = _ideas(GiftCardFront.on(arrival), arrival)[index];
            }
            clearError();
          },
        ),
        if (moment == GiftMoment.otherDay)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Expanded(
                child: anchor(
                  GiftProblemField.schedule,
                  FDateField.calendar(
                    label: const Text('Day'),
                    initialDate: otherDay.value,
                    focusNode: focus[GiftProblemField.schedule],
                    enabled: !submitting.value,
                    onChange: (date) {
                      otherDay.value = date;
                      clearError();
                    },
                  ),
                ),
              ),
              Expanded(
                child: FSelect<String>(
                  label: const Text('Time'),
                  initialValue: otherTime.value,
                  enabled: !submitting.value,
                  items: {
                    for (var hour = 0; hour < 24; hour++)
                      _clock(hour): '${hour.toString().padLeft(2, '0')}:00',
                  },
                  onChange: (time) {
                    if (time != null) otherTime.value = time;
                    clearError();
                  },
                ),
              ),
            ],
          ),
        if (errorField.value == GiftProblemField.schedule)
          Semantics(
            liveRegion: true,
            child: Text(
              error.value ?? '',
              style: TextStyle(color: context.chessColors.error, fontSize: 14),
            ),
          ),
        if (moment != GiftMoment.now)
          FSelect<String>(
            label: const Text('Their time zone'),
            initialValue: zone.value,
            enabled: !submitting.value,
            items: {
              for (final name in {zone.value, ...giftTimeZones})
                name.replaceAll('_', ' '): name,
            },
            onChange: (name) {
              if (name != null) zone.value = name;
              clearError();
            },
          ),
        anchor(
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
      ],
    );

    final pay = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        const _DividerLine(),
        _GiftPrice(
          color: context.chessColors.foreground,
          quiet: context.chessColors.secondary,
          size: 30,
        ),
        if (error.value case final failure? when errorField.value == null)
          Semantics(
            liveRegion: true,
            child: Text(
              failure,
              style: TextStyle(color: context.chessColors.error),
            ),
          ),
        _LampButton(
          label:
              submitting.value ? 'Opening checkout…' : 'Continue to checkout',
          onPress: submitting.value ? null : checkout,
        ),
        Text(
          member
              ? 'This is a gift for someone else. Your own plan doesn’t change.'
              : 'One payment, it never renews. Pay with Stripe, no account '
                  'needed.',
          style: _description(context),
        ),
      ],
    );

    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 18,
      children: [
        GiftCard(
          front: front,
          to: recipient.text,
          message: message.text,
          from: buyer.text,
          idea: ideas.first,
        ),
        _Arrival(draft: currentDraft()),
      ],
    );

    return AutofillGroup(
      child:
          wide
              ? LayoutBuilder(
                builder: (context, box) {
                  final width = GiftCard.widthFor(
                    box.maxWidth * .5,
                    MediaQuery.devicePixelRatioOf(context),
                  );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: width, child: card),
                      const SizedBox(width: 56),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 28,
                              children: [words, delivery, pay],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 32,
                children: [card, words, delivery, pay],
              ),
    );
  }
}

/// Under the card: when it lands, and how else it can be given.
class _Arrival extends StatelessWidget {
  const _Arrival({required this.draft});
  final GiftDraft draft;

  @override
  Widget build(BuildContext context) {
    final at = draft.delivery;
    return Text.rich(
      TextSpan(
        text: switch ((draft.sendNow, at)) {
          (true, _) => 'Emailed as soon as you pay.',
          (_, final time?) =>
            'Emailed ${DateFormat("EEEE, MMMM d 'at' h:mm a", 'en_US').format(time)}, their time.',
          _ => 'Choose a day and a time.',
        },
        style: TextStyle(
          color: context.chessColors.foreground,
          fontWeight: FontWeight.w600,
        ),
        children: [
          TextSpan(
            text:
                ' The email leads to this card. You can also print it, or '
                'give the code by hand.',
            style: _description(context).copyWith(fontWeight: FontWeight.w400),
          ),
        ],
      ),
      style: _description(context),
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: PageTitleRow.sectionStyle.copyWith(
        color: context.chessColors.foreground,
        fontSize: 20,
      ),
    ),
  );
}

/// One row for each moment, with its day spelled out.
class _MomentPicker extends StatelessWidget {
  const _MomentPicker({
    required this.moments,
    required this.selected,
    required this.onSelect,
  });

  final Map<GiftMoment, DateTime> moments;
  final GiftMoment selected;
  final ValueChanged<GiftMoment> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, MapEntry(key: moment, value: day))
              in moments.entries.indexed) ...[
            if (index > 0) const _DividerLine(),
            _row(context, moment, day),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, GiftMoment moment, DateTime day) {
    final colors = context.chessColors;
    final on = moment == selected;
    final title = switch (moment) {
      GiftMoment.now => 'Right after I pay',
      GiftMoment.christmas => 'Christmas morning',
      GiftMoment.newYear => 'New Year’s morning',
      GiftMoment.otherDay => 'Another day',
    };
    final when = switch (moment) {
      GiftMoment.christmas || GiftMoment.newYear =>
        '${DateFormat('EEE, MMM d', 'en_US').format(day)}, 8 AM',
      GiftMoment.otherDay => 'A birthday, a big game',
      GiftMoment.now => '',
    };
    return DesktopKeyboardAction(
      label: when.isEmpty ? title : '$title, $when',
      selected: on,
      focusRingRadius: 8,
      onPress: () => onSelect(moment),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            spacing: 12,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on ? colors.accent : colors.secondary,
                    width: 1.5,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 16,
                  child:
                      on
                          ? Padding(
                            padding: const EdgeInsets.all(3.5),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.accent,
                              ),
                            ),
                          )
                          : null,
                ),
              ),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (when.isNotEmpty)
                Text(
                  when,
                  style: _description(context).copyWith(fontSize: 13.5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DividerLine extends StatelessWidget {
  const _DividerLine();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    child: ColoredBox(color: context.chessColors.divider),
  );
}
