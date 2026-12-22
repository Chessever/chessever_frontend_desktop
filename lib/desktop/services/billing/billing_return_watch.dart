/// Remembers that the reader was just sent to a page where their membership
/// can change, so coming back checks it at once instead of waiting for the
/// next allowed focus check (DesktopSubscriptionNotifier).
class BillingReturnWatch {
  BillingReturnWatch({DateTime Function() now = DateTime.now}) : _now = now;

  static final BillingReturnWatch instance = BillingReturnWatch();

  /// How long a checkout or billing page counts as still open. Readers switch
  /// back and forth while paying, so one return does not end it.
  static const window = Duration(minutes: 30);

  final DateTime Function() _now;
  DateTime? _openedAt;

  bool get isOpen {
    final openedAt = _openedAt;
    if (openedAt == null) return false;
    final age = _now().difference(openedAt);
    return !age.isNegative && age < window;
  }

  /// Call with every web page the app opens; other pages are ignored.
  void noteOpened(Uri uri) {
    if (isBillingPage(uri)) _openedAt = _now();
  }

  static bool isBillingPage(Uri uri) {
    final path = uri.path.toLowerCase();
    return switch (uri.host.toLowerCase()) {
      'checkout.stripe.com' || 'billing.stripe.com' => true,
      'chessever.com' || 'www.chessever.com' => RegExp(
        r'^/(?:account|pricing|premium|gift)(?:/|$)',
      ).hasMatch(path),
      'apps.apple.com' => path.startsWith('/account/subscriptions'),
      'play.google.com' => path.startsWith('/store/account/subscriptions'),
      _ => false,
    };
  }
}
