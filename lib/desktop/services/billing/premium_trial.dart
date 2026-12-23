import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/services/billing/desktop_billing_service.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

/// The free trial a first-time subscriber gets on the plans sold through
/// Stripe. The server owns the lengths, the switch and who may have one; this
/// only repeats its answer. No answer means no trial is mentioned anywhere.
@immutable
class PremiumTrial {
  const PremiumTrial({
    required this.monthlyDays,
    required this.annualDays,
    required this.confirmed,
  });

  final int monthlyDays;
  final int annualDays;

  /// The server checked this account. False for a signed-out visitor, who is
  /// only told that new subscribers get one.
  final bool confirmed;

  /// 0 for a plan without a trial, such as Lifetime.
  int daysFor(String interval) => switch (interval) {
    'month' => monthlyDays,
    'year' => annualDays,
    _ => 0,
  };

  /// Reads the checkout service's answer; null when it offers nothing here.
  static PremiumTrial? fromAnswer(Object? body, {required bool signedIn}) {
    if (body is! Map) return null;
    if (signedIn && body['trial_available'] != true) return null;
    final offer = body['trial_offer'];
    if (offer is! Map) return null;
    final monthly = offer['monthly_days'], annual = offer['annual_days'];
    if (monthly is! int || annual is! int || monthly < 1 || annual < 1) {
      return null;
    }
    return PremiumTrial(
      monthlyDays: monthly,
      annualDays: annual,
      confirmed: signedIn,
    );
  }
}

/// Accounts checkout refused in this session. Stripe's records reach further
/// back than the ones the first answer is read from.
final premiumTrialRefusedProvider = StateProvider<Set<String>>((_) => {});

/// The trial to show this reader, or null for today's plain offer.
final premiumTrialProvider = FutureProvider<PremiumTrial?>((ref) async {
  // Apple bills the store edition and decides its own introductory offers.
  if (!kIsWeb && isMacAppStore) return null;
  final account = ref.watch(
    desktopEntitlementProvider.select(
      (e) => e.hasPermanentAccount ? e.accountId : null,
    ),
  );
  if (account != null &&
      ref.watch(premiumTrialRefusedProvider).contains(account)) {
    return null;
  }
  return DesktopBillingService.instance.fetchPremiumTrial(
    signedIn: account != null,
  );
});

/// Checkout would not give the trial the page had shown. Nothing was created
/// and nothing was charged.
class PremiumTrialRefused implements Exception {
  const PremiumTrialRefused(this.reason);

  /// The server's sentence, or null when it sent none.
  final String? reason;

  String get message =>
      '${reason ?? 'The free trial is not available for this account.'} '
      'You were not charged. If you subscribe now, billing starts today.';

  /// The refusal in a checkout answer, if that is what it is.
  static PremiumTrialRefused? fromAnswer(int status, Object? body) =>
      status == 409 && body is Map && body['error'] == 'trial_unavailable'
          ? PremiumTrialRefused(
            body['message'] is String ? body['message'] as String : null,
          )
          : null;
}

/// Stops a checkout that would not start the trial the page showed. A server
/// that predates the trial ignores the request and would bill today.
void requirePromisedTrial(int shown, Object? granted) {
  if (shown > 0 && granted != shown) throw const PremiumTrialRefused(null);
}

/// Why a trial that checkout did open ended at once, in the reader's words.
String premiumTrialDeclinedMessage(String reason) =>
    '${switch (reason) {
      'card_used' => 'This card was already used for a free trial, so the trial did not start.',
      'card_unreadable' => 'We could not check this card for the free trial, so the trial did not start. Another card may work.',
      'already_premium' => 'This account already has Premium, so the trial did not start.',
      _ => 'The free trial was already used, so it did not start.',
    }} You were not charged.';

/// The words every trial surface uses. Screens call these and never copy them,
/// so the length, the amount and the date cannot differ between two places.
extension PremiumTrialWords on PremiumTrial {
  /// Stands over the price, which is only charged after the free days.
  String lead(String interval) =>
      confirmed
          ? '${daysFor(interval)} days free, then'
          : '${daysFor(interval)} days free for new subscribers, then';

  /// The button. It names no amount, because nothing is charged today, and a
  /// visitor is not promised a trial before the account is known.
  String action(String interval, {required String plan}) =>
      confirmed
          ? 'Start ${daysFor(interval)}-day free trial'
          : 'Continue with $plan';

  /// What is charged, when, what follows and how to stop it. [first] is the
  /// first payment and [regular] every later one, both already formatted.
  /// [codeToEnter] is a sale code the buyer must still type at checkout:
  /// without it the first payment is the regular one, and this says so.
  String terms(
    String interval, {
    required String first,
    required String regular,
    required DateTime now,
    String? codeToEnter,
  }) {
    if (codeToEnter != null && first != regular) {
      first = '$first with the code $codeToEnter ($regular without it)';
    }
    final period = interval == 'year' ? 'year' : 'month';
    if (!confirmed) {
      final price =
          first == regular
              ? '$regular/$period'
              : '$first for the first $period and $regular/$period after';
      return 'For first-time subscribers, card required. '
          'Then $price until you cancel.';
    }
    final on = premiumTrialDate(
      now.add(Duration(days: daysFor(interval))),
      now: now,
    );
    final after = first == regular ? 'every $period' : '$regular/$period';
    return 'Pay nothing today. Your card is charged $first on $on, then '
        '$after. Cancel in your account before $on and you pay nothing.';
  }
}

/// The welcome after a trial began. [endsAt] is when the card is charged.
String premiumTrialStartedMessage(DateTime? endsAt, {required DateTime now}) =>
    endsAt == null
        ? 'Your free trial has started. You were not charged today.'
        : 'Your free trial has started. You were not charged today. The first '
            'payment is on ${premiumTrialDate(endsAt, now: now)}, unless you '
            'cancel in your account before then.';

/// "December 30" (with the year when it is not this one).
String premiumTrialDate(DateTime at, {required DateTime now}) {
  final local = at.toLocal();
  return DateFormat(
    local.year == now.toLocal().year ? 'MMMM d' : 'MMMM d, y',
    'en_US',
  ).format(local);
}
