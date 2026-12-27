@TestOn('browser')
library;

import 'package:chessever/web/premium_plan_memory.dart';
import 'package:chessever/web/premium_return_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  const key = 'chessever.premium.plan.v1';
  final storage = web.window.sessionStorage;
  setUp(() {
    final previous = storage.getItem(key);
    storage.removeItem(key);
    addTearDown(() {
      storage.removeItem(key);
      if (previous != null) storage.setItem(key, previous);
    });
  });

  test('OAuth return restores each selected plan at most once', () {
    for (final plan in ['month', 'year', 'lifetime']) {
      rememberPendingPremiumPlan(plan);
      expect(storage.getItem(key), matches(RegExp('^[0-9]+:$plan\$')));
      expect(takePendingPremiumPlan(), plan);
      expect(takePendingPremiumPlan(), isNull);
    }
  });

  test(
    'a checkout returns only to the selected ranking game and account, once',
    () {
      final history = web.window.history;
      final page = Uri.base.toString();
      addTearDown(() => history.replaceState(null, '', page));
      for (final key in [
        'chessever.premium.return.v1',
        'chessever.premium.checkout.v1',
      ]) {
        final previous = storage.getItem(key);
        addTearDown(() {
          storage.removeItem(key);
          if (previous != null) storage.setItem(key, previous);
        });
      }
      const scotland = '/chess-players/country/scotland/games';
      const target = (gameId: 'board-1', federation: 'SCO');
      history.replaceState(null, '', '$scotland?code=discard');
      rememberPremiumReturn(rankingGame: target);
      expect(readPremiumReturn()?.path, scotland);
      history.replaceState(null, '', '/premium');
      expect(readRankingGameReturn(), (game: target, account: null));
      rememberPremiumCheckout(
        'year',
        rankingGame: target,
        account: 'buyer',
        checkout: Uri.parse(
          'https://checkout.stripe.com/c/pay/cs_test_country_ranking_fixture#private',
        ),
      );
      String saved() => storage.getItem('chessever.premium.return.v1')!;
      expect(
        saved(),
        contains(
          '3d8167ef67b0bf2f15c15e5e73c31877af716e3fc42278a717fa757e26454cd6',
        ),
      );
      expect(saved(), isNot(contains('cs_test')));
      expect(saved(), isNot(contains('private')));
      history.replaceState(null, '', '/chess-players/country/england/games');
      expect(takeRankingGameReturn('ENG'), isNull);
      expect(takeRankingGameReturn('SCO'), isNull);
      history.replaceState(null, '', scotland);
      expect(takeRankingGameReturn('SCO'), (game: target, account: 'buyer'));
      expect(saved(), isNot(contains('checkoutDigest')));
      expect(takeRankingGameReturn('SCO'), isNull);
      expect(readPremiumReturn()?.path, scotland);

      // In-app sign-in can reactivate an existing rankings tab before
      // WebUrlSync has replaced the previous /premium address.
      rememberPremiumReturn(rankingGame: target);
      history.replaceState(null, '', '/premium');
      expect(takeRankingGameReturn('SCO'), isNull);
      expect(takeRankingGameReturn('SCO', activePage: Uri.parse(scotland)), (
        game: target,
        account: null,
      ));
      history.replaceState(null, '', scotland);
      expect(takeRankingGameReturn('SCO'), isNull);

      rememberPremiumReturn(rankingGame: target);
      rememberPremiumCheckout('month');
      expect(takeRankingGameReturn('SCO'), isNull);
      history.replaceState(null, '', '/chess-players/country/scotland');
      rememberPremiumReturn(rankingGame: target);
      expect(readRankingGameReturn(), isNull);
    },
  );

  test('cancellation or invalid selection discards the previous plan', () {
    rememberPendingPremiumPlan('year');
    clearPendingPremiumPlan();
    expect(takePendingPremiumPlan(), isNull);
    rememberPendingPremiumPlan('month');
    rememberPendingPremiumPlan('annual');
    expect(storage.getItem(key), isNull);
  });

  test('malformed, future and stale hints are discarded', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final invalid in [
      'invalid',
      '0:year',
      '$now:week',
      '$now:month:year',
      '${now + 60000}:month',
      '${now - const Duration(minutes: 15).inMilliseconds}:lifetime',
    ]) {
      storage.setItem(key, invalid);
      expect(takePendingPremiumPlan(), isNull);
      expect(storage.getItem(key), isNull);
    }
  });
}
