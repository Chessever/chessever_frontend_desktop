import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_nudge.dart';
import 'package:chessever/desktop/setup/web_setup.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/location/location_repository_provider.dart';
import 'package:chessever/utils/favorite_constants.dart';
import 'package:chessever/web/game_view_storage.dart';
import 'package:chessever/web/web_analytics.dart';

void main() {
  late Map<String, String> store;
  late DateTime now;
  late List<(WebEvent, WebPlacement)> hits;

  VisitorNudgeMemory memory() => VisitorNudgeMemory(
    read: (k) => store[k],
    write: (k, v) => store[k] = v,
    now: () => now,
  );

  setUp(() {
    store = {};
    now = DateTime(2026, 12, 18, 12);
    hits = [];
    WebEvent.debugSink = (event, placement) => hits.add((event, placement));
    debugVisitorGateNeedsAccount = true;
    VisitorNudgeMemory.debugReset();
  });

  tearDown(() {
    WebEvent.debugSink = null;
    debugVisitorGateNeedsAccount = null;
    VisitorNudgeMemory.debugReset();
  });

  group('VisitorNudgeMemory', () {
    test('never on the first two games', () {
      final m = memory();
      expect(m.eligible(0), isFalse);
      expect(m.eligible(1), isFalse);
      expect(m.eligible(2), isFalse);
      expect(m.eligible(3), isTrue);
      expect(m.eligible(GameViewAllowance.limit), isFalse);
    });

    test('at most once per 24 hours', () {
      final m = memory()..markShown();
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(hours: 23, minutes: 59));
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(m.eligible(5), isTrue);
    });

    test('never again after three dismissals', () {
      final m = memory();
      for (var i = 0; i < 3; i++) {
        expect(m.eligible(5), isTrue, reason: 'round $i');
        m
          ..markShown()
          ..markDismissed();
        now = now.add(const Duration(days: 2));
      }
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(days: 365));
      expect(memory().eligible(5), isFalse);
    });

    test('denied storage falls back to page memory', () {
      final m = VisitorNudgeMemory(
        read: (_) => throw StateError('denied'),
        write: (_, __) => throw StateError('denied'),
        now: () => now,
      );
      expect(m.eligible(3), isTrue);
      m.markShown();
      expect(m.eligible(3), isFalse);
    });

    test('a corrupt value reads as never shown', () {
      store[VisitorNudgeMemory.key] = '{not json';
      expect(memory().eligible(3), isTrue);
    });
  });

  group('Website setup', () {
    WebSetupStore setup() => WebSetupStore(
      read: (k) => store[k],
      write: (k, v) => store[k] = v,
      now: () => now,
    );

    const picks = WebSetupPicks(
      country: 'AZ',
      players: [
        WebSetupPlayer(fideId: '1', name: 'First, A', federation: 'AZE'),
        WebSetupPlayer(fideId: '2', name: 'Second, B', rating: 2700),
      ],
    );

    test('a closed card returns once after two weeks; done ends it', () {
      setup().closeCard();
      expect(setup().offered, isFalse);
      now = now.add(const Duration(days: 14));
      expect(setup().offered, isTrue);
      setup().closeCard();
      now = now.add(const Duration(days: 400));
      expect(setup().offered, isFalse);

      store.clear();
      expect(setup().offered, isTrue);
      setup().markDone();
      expect(setup().offered, isFalse);
    });

    test('picks survive a sign-in that leaves the page, once', () {
      setup().keepPicks(picks);
      final back = setup().takePicks()!;
      expect(back.country, 'AZ');
      expect(back.players.map((p) => p.fideId), ['1', '2']);
      expect(back.players.last.rating, 2700);
      expect(setup().takePicks(), isNull);

      setup().keepPicks(picks);
      now = now.add(const Duration(minutes: 31));
      expect(setup().takePicks(), isNull);

      store[WebSetupStore.picksKey] = '{not json';
      expect(setup().takePicks(), isNull);
    });

    late _Favorites favorites;
    late Completer<String> found;

    ProviderContainer account({String? country, bool unknown = false}) {
      favorites = _Favorites();
      found = Completer<String>();
      final container = ProviderContainer(
        overrides: [
          favoritePlayersProviderNew.overrideWith(() => favorites),
          locationRepositoryProvider.overrideWithValue(_Location(found)),
          webSetupOwnCountryProvider.overrideWithValue(
            () async => unknown ? throw StateError('offline') : country,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(countryDropdownProvider);
      return container;
    }

    test('a new account gets the picks, the first one on top', () async {
      final container = account();
      expect(
        await saveWebSetup(container.read, picks, fresh: true),
        WebSetupSaved.all,
      );
      expect(favorites.added, ['2', '1']);
      // The country found for the reader arrives later and does not win.
      found.complete('US');
      await pumpEventQueue();
      expect(
        container.read(countryDropdownProvider).valueOrNull?.countryCode,
        'AZ',
      );
    });

    test('an account keeps the country it has', () async {
      for (final unknown in [false, true]) {
        final container = account(country: 'NO', unknown: unknown);
        await saveWebSetup(container.read, picks, fresh: true);
        found.complete('NO');
        await pumpEventQueue();
        expect(
          container.read(countryDropdownProvider).valueOrNull?.countryCode,
          isNot('AZ'),
        );
        expect(favorites.added, ['2', '1']);
      }
    });

    test('a full account and a failure are told apart', () async {
      final container = account();
      favorites.problem = const FavoriteLimitExceededException(3);
      expect(await saveWebSetup(container.read, picks), WebSetupSaved.full);
      favorites.problem = StateError('offline');
      expect(await saveWebSetup(container.read, picks), WebSetupSaved.failed);
    });
  });
}

class _Location implements LocationRepository {
  _Location(this.found);
  final Completer<String> found;

  @override
  Future<String> getCountryCode() => found.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends FavoritePlayersNotifierNew {
  final added = <String>[];
  Object? problem;

  @override
  Future<List<FavoritePlayer>> build() async => const [];

  @override
  Future<void> addFavorite({
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
  }) async {
    if (problem case final problem?) throw problem;
    added.add(fideId!);
  }
}
