import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:timezone/data/latest.dart';
import 'package:timezone/timezone.dart';

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/web/web_mount.dart';

const giftCheckoutPath = '/api/gift/checkout';
const giftMessageMaxLength = 300;
const giftNameMaxLength = 80;
const giftEmailMaxLength = 254;
const giftScheduleLimit = Duration(days: 365);

final _giftEmailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _giftTimePattern = RegExp(r'^([01][0-9]|2[0-3]):([0-5][0-9])$');
final Map<String, Location> _giftTimeZones = _loadTimeZones();

Map<String, Location> _loadTimeZones() {
  initializeTimeZones();
  return timeZoneDatabase.locations;
}

const giftTimeZones = [
  'America/Los_Angeles',
  'America/Denver',
  'America/Chicago',
  'America/New_York',
  'America/Sao_Paulo',
  'Europe/London',
  'Europe/Paris',
  'Europe/Berlin',
  'Europe/Istanbul',
  'Europe/Moscow',
  'Asia/Dubai',
  'Asia/Kolkata',
  'Asia/Singapore',
  'Asia/Shanghai',
  'Asia/Tokyo',
  'Australia/Sydney',
  'Pacific/Auckland',
  'UTC',
];

DateTime giftDateInZone(DateTime instant, String zone) {
  final local = TZDateTime.from(instant, _giftTimeZones[zone] ?? UTC);
  return DateTime.utc(local.year, local.month, local.day);
}

/// The buyer's own zone, the best first guess for the receiver's: the one
/// the browser reports, or a listed one that keeps this computer's time.
String giftHomeZone(DateTime now, {String? reported}) {
  if (reported != null && _giftTimeZones.containsKey(reported)) return reported;
  for (final name in giftTimeZones) {
    if (TZDateTime.from(now, _giftTimeZones[name] ?? UTC).timeZoneOffset ==
        now.timeZoneOffset) {
      return name;
    }
  }
  return 'UTC';
}

/// When a gift can arrive. The two holiday mornings are offered from the
/// first of December until they have passed where the receiver lives.
enum GiftMoment { now, christmas, newYear, otherDay }

const giftMorning = '08:00';

/// The moments still ahead in [zone], each with its day there.
Map<GiftMoment, DateTime> giftMoments(DateTime instant, String zone) {
  final today = giftDateInZone(instant, zone);
  bool ahead(DateTime day) => TZDateTime(
    _giftTimeZones[zone] ?? UTC,
    day.year,
    day.month,
    day.day,
    8,
  ).isAfter(instant);
  final christmas = DateTime.utc(today.year, 12, 25);
  final newYear = DateTime.utc(today.year + (today.month == 12 ? 1 : 0));
  return {
    GiftMoment.now: today,
    if (today.month == 12 && ahead(christmas)) GiftMoment.christmas: christmas,
    if ((today.month == 12 || today == newYear) && ahead(newYear))
      GiftMoment.newYear: newYear,
    GiftMoment.otherDay: today.add(const Duration(days: 1)),
  };
}

/// The next holiday morning, or right away when none is near.
GiftMoment defaultGiftMoment(Iterable<GiftMoment> moments) => [
  GiftMoment.christmas,
  GiftMoment.newYear,
].firstWhere(moments.contains, orElse: () => GiftMoment.now);

/// The front of the card. It follows the day the gift arrives, so nobody has
/// to pick one and the website can show the same front without being told:
/// keep the dates in step with giftCardFront in the website's src/lib/gift.ts.
enum GiftCardFront {
  christmas,
  newYear,
  king;

  static GiftCardFront on(DateTime day) => switch ((day.month, day.day)) {
    (12, >= 20 && <= 28) => christmas,
    (12, >= 29) || (1, <= 7) => newYear,
    _ => king,
  };
}

class GiftDraft {
  const GiftDraft({
    required this.recipientName,
    required this.recipientEmail,
    required this.buyerName,
    required this.message,
    required this.sendNow,
    required this.day,
    required this.time,
    required this.zone,
  });

  final String recipientName;
  final String recipientEmail;
  final String buyerName;
  final String message;
  final bool sendNow;
  final DateTime? day;
  final String time;
  final String zone;

  TZDateTime? get delivery {
    final date = day;
    final clock = _giftTimePattern.firstMatch(time.trim());
    final location = _giftTimeZones[zone];
    if (sendNow || date == null || clock == null || location == null) {
      return null;
    }
    final hour = int.parse(clock[1]!);
    final minute = int.parse(clock[2]!);
    final instant = TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    );
    // A clock change can skip the selected local time entirely.
    if (instant.day != date.day ||
        instant.hour != hour ||
        instant.minute != minute) {
      return null;
    }
    return instant;
  }

  String? problem(DateTime now) {
    if (recipientName.trim().isEmpty) return 'Who is the gift for?';
    if (recipientName.trim().length > giftNameMaxLength ||
        buyerName.trim().length > giftNameMaxLength) {
      return 'Keep each name under ${giftNameMaxLength + 1} characters.';
    }
    final email = recipientEmail.trim();
    if (email.length > giftEmailMaxLength ||
        !_giftEmailPattern.hasMatch(email)) {
      return 'Enter the email the gift should go to.';
    }
    if (buyerName.trim().isEmpty) return 'Sign the gift with your name.';
    if (message.length > giftMessageMaxLength) {
      return 'Keep the message to $giftMessageMaxLength characters.';
    }
    if (sendNow) return null;
    final at = delivery;
    if (at == null) return 'Pick a valid day and time in their time zone.';
    if (!at.isAfter(now)) {
      return 'Pick a time in the future or send it right after payment.';
    }
    if (at.isAfter(now.add(giftScheduleLimit))) {
      return 'Gifts can be scheduled up to a year ahead.';
    }
    return null;
  }

  /// What the page keeps while Stripe has the tab.
  String encode() => jsonEncode({
    'recipient': recipientName,
    'email': recipientEmail,
    'buyer': buyerName,
    'message': message,
    'now': sendNow,
    'day': day?.toIso8601String(),
    'time': time,
    'zone': zone,
  });

  static GiftDraft? decode(String? saved) {
    if (saved == null) return null;
    try {
      if (jsonDecode(saved) case {
        'recipient': final String recipient,
        'email': final String email,
        'buyer': final String buyer,
        'message': final String message,
        'now': final bool now,
        'day': final String? day,
        'time': final String time,
        'zone': final String zone,
      } when _giftTimeZones.containsKey(zone)) {
        return GiftDraft(
          recipientName: recipient,
          recipientEmail: email,
          buyerName: buyer,
          message: message,
          sendNow: now,
          day: day == null ? null : DateTime.tryParse(day),
          time: time,
          zone: zone,
        );
      }
    } on FormatException {
      // An unreadable draft is an empty form.
    }
    return null;
  }

  Map<String, Object?> toCheckoutBody() => {
    'buyer_name': buyerName.trim(),
    'recipient_name': recipientName.trim(),
    'recipient_email': recipientEmail.trim(),
    'message': message.trim(),
    'deliver_at': delivery?.toUtc().toIso8601String(),
    'deliver_timezone': zone,
  };
}

class GiftCheckoutException implements Exception {
  const GiftCheckoutException(this.message);
  final String message;
}

/// The website determines regional pricing and creates the Stripe session.
Future<Uri> createGiftCheckout(GiftDraft draft, {String? accessToken}) async {
  if (isMacAppStore) {
    throw const GiftCheckoutException(
      'Gift checkout is unavailable in this edition.',
    );
  }
  final problem = draft.problem(DateTime.now());
  if (problem != null) throw GiftCheckoutException(problem);
  final endpoint =
      kIsWeb
          ? webOwnUrl(Uri.base, giftCheckoutPath, webMountPath)
          : Uri.https('chessever.com', giftCheckoutPath);
  final request =
      http.Request('POST', endpoint)
        ..followRedirects = false
        ..headers['content-type'] = 'application/json'
        ..headers['accept'] = 'application/json'
        ..body = jsonEncode(draft.toCheckoutBody());
  if (accessToken != null) {
    request.headers['authorization'] = 'Bearer $accessToken';
  }
  final client = http.Client();
  try {
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const GiftCheckoutException(
        'Gift checkout is temporarily unavailable.',
      );
    }
    final url = decoded['url'];
    final checkout = url is String ? Uri.tryParse(url) : null;
    if (response.statusCode == 200 &&
        checkout != null &&
        checkout.scheme == 'https' &&
        checkout.host == 'checkout.stripe.com' &&
        checkout.port == 443 &&
        checkout.userInfo.isEmpty) {
      return checkout;
    }
    throw GiftCheckoutException(switch (decoded['error']) {
      'invalid_field' =>
        'Check the recipient and delivery details and try again.',
      'price_not_found' =>
        'Gift checkout is unavailable right now. Try again in a minute.',
      // The app sends no browser Origin, so the website asks for a session.
      'sign_in_required' =>
        'Sign in to send a gift from the app, or send it from chessever.com/gift.',
      _ => 'Could not open gift checkout. Try again in a moment.',
    });
  } finally {
    client.close();
  }
}
