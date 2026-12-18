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

DateTime defaultGiftDate(DateTime instant, String zone) {
  final today = giftDateInZone(instant, zone);
  final holiday = DateTime.utc(today.year, 12, 25);
  return today.isBefore(holiday) ? holiday : today.add(const Duration(days: 1));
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
