import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/content/gift.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart'
    show kSiteSectionBodyKey;
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

class SiteGiftPage extends StatelessWidget {
  const SiteGiftPage({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.chessColors.background,
    child: LayoutBuilder(
      builder: (context, page) {
        final inset = PageGrid.inset(page.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(inset, PageGrid.headerTop, inset, 64),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: context.chessColors.foreground),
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
                        style: PageTitleRow.titleStyle
                            .copyWith(color: context.chessColors.foreground)
                            .copyWith(
                              fontSize: titleSize,
                              height: 1.12,
                              letterSpacing: -titleSize * 0.015,
                            ),
                      ),
                    ),
                    Text(
                      kGiftPage.description,
                      style: _description(context).copyWith(fontSize: 16),
                    ),
                    if (isMacAppStore)
                      Text(
                        'Gift checkout is available in the web app and direct-download editions.',
                        style: _description(context),
                      )
                    else
                      FTheme(
                        data: context.chessColors.forui,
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

TextStyle _description(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 14, height: 1.5);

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
      error.value = draft.problem(DateTime.now());
      if (error.value != null) return;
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

    void clearError() => error.value = null;
    final form = _GiftPanel(
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            _FieldPair(
              wide: wide,
              first: FTextField(
                label: const Text('Their name'),
                controller: recipient,
                enabled: !submitting.value,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(giftNameMaxLength),
                ],
                onChange: (_) => clearError(),
              ),
              second: FTextField(
                label: const Text('Their email'),
                controller: email,
                keyboardType: TextInputType.emailAddress,
                enabled: !submitting.value,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(giftEmailMaxLength),
                ],
                onChange: (_) => clearError(),
              ),
            ),
            FTextField(
              label: const Text('Your message'),
              hint: 'A year of every tournament, live. Merry Christmas.',
              controller: message,
              minLines: 3,
              maxLines: 5,
              enabled: !submitting.value,
              inputFormatters: [
                LengthLimitingTextInputFormatter(giftMessageMaxLength),
              ],
              onChange: (_) => clearError(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${message.text.length}/$giftMessageMaxLength',
                style: _description(context),
              ),
            ),
            FTextField(
              label: const Text('Signed'),
              controller: buyer,
              hint: 'Your name',
              enabled: !submitting.value,
              inputFormatters: [
                LengthLimitingTextInputFormatter(giftNameMaxLength),
              ],
              onChange: (_) => clearError(),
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
                second: FTextField(
                  label: const Text('Time (24-hour)'),
                  hint: '08:00',
                  controller: clock,
                  enabled: !submitting.value,
                  onChange: (_) => clearError(),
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
            Text(
              'A year of ChessEver Premium',
              style: PageTitleRow.sectionStyle.copyWith(
                color: context.chessColors.foreground,
              ),
            ),
            Text('One payment, it never renews.', style: _description(context)),
            if (error.value case final failure?)
              Semantics(
                liveRegion: true,
                child: Text(
                  failure,
                  style: TextStyle(color: context.chessColors.error),
                ),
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
            Text(
              'Secure checkout by Stripe. You get a receipt, a link and a code to give by hand.',
              style: _description(context),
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
            style: PageTitleRow.sectionStyle.copyWith(
              color: context.chessColors.foreground,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: context.chessColors.background,
              border: Border.all(color: context.chessColors.divider),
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
                          '${sender.isEmpty ? 'You' : sender} gave you a year of ChessEver Premium.',
                          style: _description(context),
                        ),
                        if (draft.message.trim().isNotEmpty)
                          Text(
                            draft.message.trim(),
                            style: _description(context),
                          ),
                        Text(
                          'Open your gift',
                          style: TextStyle(
                            color: context.chessColors.accent,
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
          Text(arrival, style: _description(context)),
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
      color: context.chessColors.panel,
      border: Border.all(color: context.chessColors.divider),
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
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    child: ColoredBox(color: context.chessColors.divider),
  );
}
