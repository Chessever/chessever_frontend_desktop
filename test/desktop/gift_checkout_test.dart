import 'dart:convert';

import 'package:chessever/desktop/services/billing/gift_checkout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

GiftDraft draft({
  DateTime? day,
  String time = '08:00',
  String zone = 'America/New_York',
  bool sendNow = false,
}) => GiftDraft(
  recipientName: ' Recipient ',
  recipientEmail: ' recipient@example.test ',
  buyerName: ' Buyer ',
  message: ' Happy holidays! ',
  sendNow: sendNow,
  day: day,
  time: time,
  zone: zone,
);

void main() {
  test(
    'scheduled gifts serialize in the recipient zone in winter and summer',
    () {
      final winter = draft(day: DateTime.utc(2026, 12, 25));
      final summer = draft(day: DateTime.utc(2027, 7, 1));
      expect(winter.toCheckoutBody()['deliver_at'], '2026-12-25T13:00:00.000Z');
      expect(summer.toCheckoutBody()['deliver_at'], '2027-07-01T12:00:00.000Z');
      expect(winter.toCheckoutBody()['deliver_timezone'], 'America/New_York');
      expect(
        winter.toCheckoutBody()['recipient_email'],
        'recipient@example.test',
      );
    },
  );

  test(
    'skipped DST minutes, past dates and dates beyond one year are rejected',
    () {
      final now = DateTime.utc(2026, 12, 13);
      expect(
        draft(day: DateTime.utc(2027, 3, 14), time: '02:30').delivery,
        isNull,
      );
      expect(
        draft(day: DateTime.utc(2026, 12, 12)).problem(now),
        contains('future'),
      );
      expect(
        draft(day: DateTime.utc(2028, 1, 1)).problem(now),
        contains('year'),
      );
      expect(draft(sendNow: true).problem(now), isNull);
      expect(draft(sendNow: true).toCheckoutBody()['deliver_at'], isNull);
    },
  );

  test(
    'checkout sends only the gift data and uses an official Stripe URL',
    () async {
      final checkout = await http.runWithClient(
        () => createGiftCheckout(draft(sendNow: true)),
        () => MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url, Uri.https('chessever.com', giftCheckoutPath));
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], isNull);
          expect(
            jsonDecode(request.body),
            draft(sendNow: true).toCheckoutBody(),
          );
          return http.Response(
            '{"url":"https://checkout.stripe.com/c/pay/test"}',
            200,
          );
        }),
      );
      expect(checkout.host, 'checkout.stripe.com');
    },
  );

  test('checkout refuses links outside Stripe', () async {
    await expectLater(
      http.runWithClient(
        () => createGiftCheckout(draft(sendNow: true)),
        () => MockClient(
          (_) async => http.Response(
            '{"url":"https://checkout.stripe.com.example.test/pay"}',
            200,
          ),
        ),
      ),
      throwsA(isA<GiftCheckoutException>()),
    );
  });

  test('a guest in the app is asked to sign in', () async {
    await expectLater(
      http.runWithClient(
        () => createGiftCheckout(draft(sendNow: true)),
        () => MockClient((request) async {
          expect(request.headers.containsKey('authorization'), isFalse);
          return http.Response('{"error":"sign_in_required"}', 401);
        }),
      ),
      throwsA(
        isA<GiftCheckoutException>().having(
          (e) => e.message,
          'message',
          contains('Sign in to send a gift'),
        ),
      ),
    );
  });

  test('holiday mornings are offered until they pass where they live', () {
    Set<GiftMoment> at(String utc, [String zone = 'America/New_York']) =>
        giftMoments(DateTime.parse(utc), zone).keys.toSet();
    const holidays = {GiftMoment.christmas, GiftMoment.newYear};

    expect(at('2026-12-23T18:00:00Z'), containsAll(holidays));
    // 8 AM on the 25th has passed in Tokyo, not yet in New York.
    expect(at('2026-12-25T00:00:00Z', 'Asia/Tokyo').intersection(holidays), {
      GiftMoment.newYear,
    });
    expect(at('2026-12-25T00:00:00Z'), containsAll(holidays));
    expect(at('2027-01-01T12:59:00Z'), contains(GiftMoment.newYear));
    expect(at('2027-01-01T13:01:00Z').intersection(holidays), isEmpty);
    expect(at('2027-06-01T12:00:00Z').intersection(holidays), isEmpty);

    final eve = giftMoments(DateTime.utc(2026, 12, 23), 'UTC');
    expect(eve[GiftMoment.christmas], DateTime.utc(2026, 12, 25));
    expect(eve[GiftMoment.newYear], DateTime.utc(2027));
    expect(defaultGiftMoment(eve.keys), GiftMoment.christmas);
    expect(defaultGiftMoment(at('2027-06-01T12:00:00Z')), GiftMoment.now);
  });

  test('the card follows the day it arrives', () {
    GiftCardFront on(int month, int day) =>
        GiftCardFront.on(DateTime.utc(2026, month, day));
    expect(on(12, 19), GiftCardFront.king);
    expect(on(12, 20), GiftCardFront.christmas);
    expect(on(12, 28), GiftCardFront.christmas);
    expect(on(12, 29), GiftCardFront.newYear);
    expect(on(1, 7), GiftCardFront.newYear);
    expect(on(1, 8), GiftCardFront.king);
  });

  test('a draft survives the trip to Stripe and a broken one is dropped', () {
    final before = draft(day: DateTime.utc(2027), zone: 'Europe/Istanbul');
    final after = GiftDraft.decode(before.encode())!;
    expect(after.toCheckoutBody(), before.toCheckoutBody());
    expect(GiftDraft.decode(null), isNull);
    expect(GiftDraft.decode('{"recipient":1}'), isNull);
    expect(GiftDraft.decode('not json'), isNull);
    expect(
      GiftDraft.decode(before.encode().replaceAll('Istanbul', 'Nowhere')),
      isNull,
    );
  });

  test('the buyer starts in their own time zone', () {
    final now = DateTime.now();
    expect(giftHomeZone(now, reported: 'Europe/Rome'), 'Europe/Rome');
    final guessed = giftHomeZone(now, reported: 'Mars/Base');
    expect(
      giftDateInZone(now, guessed),
      DateTime.utc(now.year, now.month, now.day),
    );
  });
}
