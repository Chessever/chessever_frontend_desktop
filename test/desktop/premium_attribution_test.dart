import 'dart:convert';

import 'package:chessever/web/partner_attribution.dart';
import 'package:chessever/web/premium_attribution.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const promo = 'chessever_web_promo_code';
  const partner = 'chessever_web_affiliate_attribution';
  const pending = 'chessever_pending_stripe_checkout';
  const captured = '2026-12-01T00:00:00.000Z';
  final now = DateTime.utc(2026, 12, 15);
  final data = <String, String>{};
  setUp(data.clear);
  PremiumAttribution read() => PremiumAttribution.fromStorage(
    read: (key) => data[key],
    write: (key, value) => data[key] = value,
    now: now,
  );
  const affiliate = {
    'affiliate_code': 'rook',
    'af_status': 'Non-organic',
    'captured_at': captured,
    'af_sub1': 'rook',
    'af_sub2': 'chess10',
    'campaign': 'Winter 26',
  };

  test('valid stored promo wins, unrelated data never enters checkout', () {
    data[promo] = jsonEncode({'code': 'Save_20', 'captured_at': captured});
    data[partner] = jsonEncode({
      ...affiliate,
      'landing_url': 'https://example.org/?token=secret',
      'return_to': 'other',
      'af_ad': ['invalid'],
      'pid': 'a' * 129,
      'c': 'https://example.org',
    });
    final attribution = read();
    expect(attribution.hasPromo, isTrue);
    expect(attribution.checkoutFields, {
      'promo_code': 'save_20',
      'affiliate_attribution': {...affiliate, 'af_sub2': 'save_20'},
    });
    expect(data.keys, unorderedEquals([promo, partner]));
  });

  test(
    'partner discount survives malformed promo and pending record is minimal',
    () {
      data[promo] = 'malformed';
      data[partner] = jsonEncode(affiliate);
      final attribution = read();
      expect(attribution.hasPromo, isTrue);
      expect(attribution.checkoutFields, {'affiliate_attribution': affiliate});
      attribution.rememberCheckout(tier: 1, interval: 'year', amount: 99.99);
      final record = jsonDecode(data[pending]!) as Map<String, dynamic>;
      expect(
        DateTime.parse(record.remove('created_at') as String).isUtc,
        isTrue,
      );
      expect(record, {
        'tier': 1,
        'interval': 'year',
        'amount': 99.99,
        'currency': 'USD',
        'affiliate_code': 'rook',
      });
    },
  );

  test('promo alone survives invalid partner, time and slug limits apply', () {
    data[partner] = jsonEncode({...affiliate, 'affiliate_code': 'a/b'});
    data[promo] = jsonEncode({'code': 'save', 'captured_at': captured});
    expect(read().checkoutFields, {'promo_code': 'save'});
    for (final stamp in [
      '2026-11-30T23:59:59Z',
      '2026-12-15T00:01:01Z',
      'invalid',
      null,
    ]) {
      data[partner] = jsonEncode({...affiliate, 'captured_at': stamp});
      data[promo] = jsonEncode({'code': 'save', 'captured_at': stamp});
      expect(read().checkoutFields, isEmpty);
    }
    for (final code in ['ab', 'a' * 49, 'promo&x', 42]) {
      data[promo] = jsonEncode({'code': code, 'captured_at': captured});
      expect(read().hasPromo, isFalse);
    }
  });

  test('empty or unavailable storage cannot block a checkout', () {
    final denied = PremiumAttribution.fromStorage(
      read: (_) => throw StateError('denied'),
      write: (_, _) => throw StateError('denied'),
      now: now,
    );
    for (final attribution in [const PremiumAttribution(), denied, read()]) {
      expect(attribution.checkoutFields, isEmpty);
      expect(attribution.hasPromo, isFalse);
      attribution.rememberCheckout(tier: 3, interval: 'month', amount: 4.49);
    }
    expect(jsonDecode(data[pending]!), isNot(contains('affiliate_code')));
  });

  // A partner's visitor lands in this app, not on the old website, since the
  // December 2026 cutover. Until 24.0.140 nothing here recorded the partner, so
  // no web signup was credited to any partner.
  group('partner visits', () {
    const later = 'chessever_web_affiliate_later';
    const game = 'https://chessever.com/games/abc123';
    const search =
        'https://chessever.com/games/search?fen=8%2F8%2F8%2F8%2F8%2F8%2F8%2FK6k+w+-+-+0+1';
    var clock = now;
    late List<String> asked;
    late Map<String, String> answers;
    late PartnerAttribution site;
    setUp(() {
      clock = now;
      asked = [];
      answers = {'chessvision-ai': 'recorded', 'rook': 'recorded'};
      site = PartnerAttribution(
        read: (key) => data[key],
        write: (key, value) => data[key] = value,
        now: () => clock,
        post: (token, record) async {
          expect(token, 'token');
          expect(record.keys, isNot(contains('landing_url')));
          expect(jsonEncode(record), isNot(contains('8/8')));
          asked.add(record['affiliate_code']!);
          return answers[record['affiliate_code']] ?? 'ignored';
        },
      );
    });
    void visit(String address) => site.capture(Uri.parse(address));
    // An account opened an hour after [clock], or at [createdAt].
    Future<void> signIn({String user = 'new', DateTime? createdAt}) =>
        site.signedIn(
          userId: user,
          token: 'token',
          createdAt:
              (createdAt ?? clock.add(const Duration(hours: 1)))
                  .toIso8601String(),
        );
    String? credited() =>
        (read().checkoutFields['affiliate_attribution']
                as Map?)?['affiliate_code']
            as String?;

    test('a game link and a position search each credit one signup', () async {
      for (final address in [
        '$game?utm_source=chessvision-ai',
        '$search&referral=Chessvision-AI',
        '$game?fen=x&af_sub1=chessvision-ai',
        '$game?deep_link_sub1=chessvision-ai',
      ]) {
        data.clear();
        asked.clear();
        visit(address);
        expect(credited(), 'chessvision-ai', reason: address);
        // Sign-in, restored session and token refresh all report the account.
        final user = 'new ${address.length}';
        await Future.wait([for (var i = 0; i < 3; i++) signIn(user: user)]);
        await signIn(user: user);
        expect(asked, ['chessvision-ai'], reason: address);
        expect(data['chessever_web_affiliate_signup:$user'], '1');
        expect(data[partner], isNot(contains('fen')));
      }
    });

    test('no code, a code for another page, or a bad one records nothing', () {
      for (final address in [
        game,
        '$game?referral=rook',
        '$game?utm_source=',
        '$game?af_sub1=${'a' * 49}',
      ]) {
        visit(address);
      }
      expect(data, isEmpty);
    });

    test(
      'the first partner keeps the visitor for 14 days, not longer',
      () async {
        visit('$game?af_sub1=rook');
        visit('$game?utm_source=chessvision-ai');
        visit('$search&referral=chessvision-ai');
        expect(credited(), 'rook');
        await signIn();
        expect(asked, ['rook']);
        expect(credited(), 'rook');

        data.clear();
        asked.clear();
        visit('$game?af_sub1=rook');
        clock = now.add(const Duration(days: 15));
        visit('$game?utm_source=chessvision-ai');
        expect(credited(), isNull, reason: 'checkout reads at its own clock');
        await signIn();
        expect(asked, ['chessvision-ai']);
      },
    );

    test(
      'an ordinary campaign tag neither takes nor blocks a partner',
      () async {
        visit('$game?utm_source=instagram');
        visit('$game?utm_source=push');
        visit('$game?utm_source=chessvision-ai');
        await signIn();
        expect(asked, ['instagram', 'push', 'chessvision-ai']);
        expect(credited(), 'chessvision-ai');
        expect(jsonDecode(data[later]!), isEmpty);
        await signIn();
        expect(asked, hasLength(3));

        // Alone, it is asked once and credits nobody.
        data.clear();
        asked.clear();
        visit('$game?utm_source=instagram');
        await signIn(user: 'other');
        await signIn(user: 'other');
        expect(asked, ['instagram']);
        expect(data.keys, [partner]);
      },
    );

    test('an account older than the visit is never sent', () async {
      visit('$game?utm_source=chessvision-ai');
      await signIn(createdAt: now.subtract(const Duration(days: 30)));
      expect(asked, isEmpty);
      expect(credited(), 'chessvision-ai', reason: 'checkout still knows it');
    });

    test(
      'a failed request is asked again, blocked storage is harmless',
      () async {
        visit('$game?utm_source=chessvision-ai');
        answers.remove('chessvision-ai');
        site = PartnerAttribution(
          read: (key) => data[key],
          write: (key, value) => data[key] = value,
          now: () => clock,
          post: (_, record) async {
            asked.add(record['affiliate_code']!);
            return asked.length == 1 ? null : 'existing';
          },
        );
        await signIn();
        expect(data.keys, [partner]);
        await signIn();
        expect(asked, hasLength(2));
        expect(data['chessever_web_affiliate_signup:new'], '1');

        final blocked = PartnerAttribution(
          read: (_) => throw StateError('denied'),
          write: (_, _) => throw StateError('denied'),
          post: (_, _) => fail('nothing to send'),
        );
        blocked.capture(Uri.parse('$game?utm_source=chessvision-ai'));
        await blocked.signedIn(userId: 'new', token: 'token', createdAt: '');
      },
    );
  });
}
