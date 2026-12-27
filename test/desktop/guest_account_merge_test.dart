import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:chessever/desktop/services/auth/desktop_guest_account_merger.dart';
import 'package:chessever/desktop/services/auth/guest_account_merge.dart';

const _guest = 'guest-user';
const _member = 'member-user';

class _Account {
  final players = <GuestMergeRow>[];
  final events = <GuestMergeRow>[];
  final folders = <GuestMergeRow>[];
  final analyses = <GuestMergeRow>[];
  final books = <GuestMergeRow>[];
  GuestMergeRow? engine;
  GuestMergeRow? notifications;

  GuestAccountRows rows() => GuestAccountRows(
    favoritePlayers: List.of(players),
    favoriteEvents: List.of(events),
    folders: List.of(folders),
    savedAnalyses: List.of(analyses),
    bookSubscriptions: List.of(books),
    engineSettings: engine,
    notificationPreferences: notifications,
  );
}

/// In-memory stand-in with the same conflict semantics as the Supabase
/// gateway: every write ignores rows whose conflict key already exists.
class _FakeGateway implements GuestAccountMergeGateway {
  final accounts = <String, _Account>{};
  bool failReads = false;
  bool failAfterFolders = false;
  int applyCalls = 0;

  _Account account(String id) => accounts.putIfAbsent(id, _Account.new);

  @override
  Future<GuestAccountRows> readAccountRows(String userId) async {
    if (failReads) throw const SocketException('offline');
    return account(userId).rows();
  }

  @override
  Future<GuestAccountRows> readGuestRows(String userId) =>
      readAccountRows(userId);

  void _insert(
    List<GuestMergeRow> into,
    GuestMergeRow row,
    String Function(GuestMergeRow) key,
  ) {
    if (into.any((existing) => key(existing) == key(row))) return;
    into.add(Map.of(row));
  }

  @override
  Future<GuestMergeWrite> applyPlan(
    GuestMergePlan plan, {
    required void Function() goOn,
    required Future<void> Function(GuestMergePlan left) save,
  }) async {
    applyCalls++;
    String owner(GuestMergeRow row) =>
        (row['user_id'] ?? row['subscriber_id']).toString();
    for (final row in plan.folders) {
      _insert(account(owner(row)).folders, row, (r) => '${r['id']}');
    }
    if (failAfterFolders) {
      final left = plan.withRows('user_folders', const []);
      await save(left);
      return (left: left, error: const SocketException('dropped'));
    }
    for (final row in plan.savedAnalyses) {
      _insert(account(owner(row)).analyses, row, (r) => '${r['id']}');
    }
    for (final row in plan.favoritePlayers) {
      _insert(account(owner(row)).players, row, (r) => '${r['player_name']}');
    }
    for (final row in plan.favoriteEvents) {
      _insert(account(owner(row)).events, row, (r) => '${r['event_id']}');
    }
    for (final row in plan.bookSubscriptions) {
      _insert(account(owner(row)).books, row, (r) => '${r['folder_id']}');
    }
    final engine = plan.engineSettings;
    if (engine != null) account(owner(engine)).engine ??= engine;
    final notifications = plan.notificationPreferences;
    if (notifications != null) {
      account(owner(notifications)).notifications ??= notifications;
    }
    await save(const GuestMergePlan());
    return (left: const GuestMergePlan(), error: null);
  }
}

class _MemoryStore extends GuestMergePendingStore {
  final files = <String, String>{};

  @override
  Future<String?> load(String name) async => files[name];

  @override
  Future<void> save(String name, String text) async => files[name] = text;

  @override
  Future<void> remove(String name) async => files.remove(name);

  Future<GuestAccountSnapshot?> get only async => (await read()).firstOrNull;
}

GuestMergeRow _folder(
  String id,
  String name, {
  String? parentId,
  bool? liked,
  String? shareToken,
}) => {
  'id': id,
  'user_id': _guest,
  'name': name,
  'color': '#0FB4E5',
  'icon': 'folder',
  'order_index': 0,
  'parent_id': parentId,
  if (liked != null) 'is_liked_games': liked,
  if (shareToken != null) 'share_token': shareToken,
  'created_at': '2026-09-01T00:00:00Z',
  'updated_at': '2026-09-01T00:00:00Z',
};

GuestMergeRow _analysis(String id, String? folderId, {String? gameId}) => {
  'id': id,
  'user_id': _guest,
  'folder_id': folderId,
  'title': 'Analysis $id',
  'source_game_id': gameId,
  'chess_game': {'pgn': '1. e4 e5'},
  'is_favorite': false,
};

void _seedGuest(_FakeGateway gateway) {
  final guest = gateway.account(_guest);
  guest.folders.addAll([
    _folder('g-root', 'Openings'),
    _folder('g-child', 'Sicilian', parentId: 'g-root', shareToken: 'tok'),
  ]);
  guest.analyses.addAll([
    _analysis('g-a1', 'g-child'),
    _analysis('g-a2', 'g-child'),
  ]);
  guest.players.add({
    'user_id': _guest,
    'fide_id': '1503014',
    'player_name': 'Carlsen, Magnus',
    'metadata': null,
  });
  guest.events.add({
    'user_id': _guest,
    'event_id': 'ev-1',
    'event_name': 'Candidates',
    'metadata': null,
  });
  guest.books.add({'folder_id': 'shared-1', 'subscriber_id': _guest});
  guest.engine = {'user_id': _guest, 'selected_country_code': 'NO'};
}

DesktopGuestAccountMerger _merger(_FakeGateway gateway, _MemoryStore store) =>
    DesktopGuestAccountMerger(gateway: gateway, pendingStore: store);

void main() {
  group('guest account merge', () {
    test('running the merge twice produces one copy of each record', () async {
      final gateway = _FakeGateway();
      final store = _MemoryStore();
      _seedGuest(gateway);
      final merger = _merger(gateway, store);

      await merger.captureGuest(_guest);
      final snapshot = (await store.only)!;
      final first = await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );
      expect(first.status, GuestMergeStatus.merged);

      // Simulate a retry of the very same snapshot (e.g. a crash before the
      // clear landed).
      await store.write([snapshot]);
      final second = await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );
      expect(second.status, GuestMergeStatus.merged);
      expect(second.writeCount, 0);

      final member = gateway.account(_member);
      expect(member.folders, hasLength(2));
      expect(member.analyses, hasLength(2));
      expect(member.players, hasLength(1));
      expect(member.events, hasLength(1));
      expect(member.books, hasLength(1));
      expect(member.engine?['selected_country_code'], 'NO');
      expect(await store.only, isNull);

      final replan = planGuestAccountMerge(
        snapshot: snapshot,
        destination: member.rows(),
        targetUserId: _member,
      );
      expect(replan.isEmpty, isTrue);
    });

    test('keeps hierarchy and folder links under the new ids', () async {
      final gateway = _FakeGateway();
      final store = _MemoryStore();
      _seedGuest(gateway);
      final merger = _merger(gateway, store);
      await merger.captureGuest(_guest);
      await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );

      final member = gateway.account(_member);
      final root = member.folders.singleWhere((f) => f['name'] == 'Openings');
      final child = member.folders.singleWhere((f) => f['name'] == 'Sicilian');
      expect(child['parent_id'], root['id']);
      expect(
        member.analyses.every((a) => a['folder_id'] == child['id']),
        isTrue,
      );
      expect(child['user_id'], _member);
      expect(child.containsKey('share_token'), isFalse);
      expect(child['created_at'], '2026-09-01T00:00:00Z');
    });

    test('a guest\'s uploaded games keep their times, so their order', () {
      final times = [
        for (var i = 0; i < 60; i++)
          '2026-12-27T19:00:00.${(999999 - i).toString().padLeft(6, '0')}+00:00',
      ];
      final plan = planGuestAccountMerge(
        snapshot: GuestAccountSnapshot(
          guestUserId: _guest,
          capturedAt: DateTime.utc(2026, 12, 27, 20),
          rows: GuestAccountRows(
            folders: [_folder('g-file', 'My file')],
            savedAnalyses: [
              for (var i = 0; i < 60; i++)
                {
                  ..._analysis('g-$i', 'g-file'),
                  'created_at': times[i],
                  'updated_at': times[i],
                },
            ],
          ),
        ),
        destination: const GuestAccountRows(),
        targetUserId: _member,
      );

      for (final column in ['created_at', 'updated_at']) {
        expect([for (final row in plan.savedAnalyses) row[column]], times);
      }
    });

    test('an over-quota result is preserved, never trimmed', () async {
      final gateway = _FakeGateway();
      final store = _MemoryStore();
      final guest = gateway.account(_guest);
      guest.folders.add(_folder('g-db', 'Prep'));
      for (var i = 0; i < 60; i++) {
        guest.analyses.add(_analysis('g-a$i', 'g-db'));
      }
      for (var i = 0; i < 30; i++) {
        guest.players.add({
          'user_id': _guest,
          'fide_id': null,
          'player_name': 'Player $i',
        });
      }
      final member = gateway.account(_member);
      for (var i = 0; i < 25; i++) {
        member.analyses.add({'id': 'm-a$i', 'user_id': _member});
      }

      final merger = _merger(gateway, store);
      await merger.captureGuest(_guest);
      final outcome = await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );

      expect(outcome.status, GuestMergeStatus.merged);
      expect(member.analyses, hasLength(85));
      expect(member.players, hasLength(30));
    });

    test('a failed merge leaves the guest snapshot intact for retry', () async {
      final gateway = _FakeGateway()..failAfterFolders = true;
      final store = _MemoryStore();
      _seedGuest(gateway);
      final merger = _merger(gateway, store);
      await merger.captureGuest(_guest);

      final failed = await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );
      expect(failed.status, GuestMergeStatus.failed);
      expect(failed.retryPending, isTrue);
      expect((await store.only)?.guestUserId, _guest);
      expect(gateway.account(_guest).analyses, hasLength(2));

      gateway.failAfterFolders = false;
      final retried = await merger.replayPending(
        targetUserId: _member,
        signedInFromGuestId: _guest,
      );
      expect(retried.status, GuestMergeStatus.merged);
      expect(gateway.account(_member).folders, hasLength(2));
      expect(gateway.account(_member).analyses, hasLength(2));
      expect(await store.only, isNull);
    });

    test(
      'capture failure throws and keeps an earlier pending snapshot',
      () async {
        final gateway = _FakeGateway();
        final store = _MemoryStore();
        _seedGuest(gateway);
        final merger = _merger(gateway, store);
        await merger.captureGuest(_guest);

        gateway.failReads = true;
        await expectLater(
          merger.captureGuest(_guest),
          throwsA(isA<SocketException>()),
        );
        expect((await store.only)?.rows.folders, hasLength(2));
      },
    );

    test('an in-place link keeps the rows and clears the snapshot', () async {
      final gateway = _FakeGateway();
      final store = _MemoryStore();
      _seedGuest(gateway);
      final merger = _merger(gateway, store);
      await merger.captureGuest(_guest);

      final outcome = await merger.replayPending(
        targetUserId: _guest,
        signedInFromGuestId: _guest,
      );
      expect(outcome.status, GuestMergeStatus.nothingPending);
      expect(gateway.applyCalls, 0);
      expect(await store.only, isNull);
    });
  });

  group('the server the copy is written to', () {
    GuestMergeRow game(String title, String folder) => {
      ..._analysis(title, folder, gameId: 'game-$title'),
      'title': title,
      'tags': ['tactics'],
      'primary_tag': 'tactics',
    };

    GuestAccountSnapshot guest() => GuestAccountSnapshot(
      guestUserId: _guest,
      capturedAt: DateTime.utc(2026, 12, 27),
      rows: GuestAccountRows(
        folders: [
          _folder('likes', 'My Likes', liked: true),
          _folder('prep', 'Prep'),
        ],
        savedAnalyses: [game('liked', 'likes'), game('saved', 'prep')],
        favoritePlayers: const [
          {'player_name': 'Carlsen, Magnus', 'fide_id': '1503014'},
        ],
        favoriteEvents: const [
          {'event_id': 'ev-1', 'event_name': 'World Blitz'},
        ],
        bookSubscriptions: const [
          {'folder_id': 'gone-book', 'subscriber_id': _guest},
        ],
      ),
    );

    /// Refuses [computed] as the database does with a column it computes, and
    /// answers every read with no rows.
    ({SupabaseClient client, Map<String, List<Map>> tables}) server({
      Set<String> computed = const {'primary_tag'},
      Map<String, String> refused = const {},
      Map<String, String> broken = const {},
      void Function(String request)? onRequest,
    }) {
      final tables = <String, List<Map>>{};
      final client = SupabaseClient(
        'http://local.test',
        'anon',
        httpClient: MockClient((request) async {
          http.Response answer(Object body, int status) => http.Response(
            jsonEncode(body),
            status,
            headers: {'content-type': 'application/json'},
            request: request,
          );
          final table = request.url.pathSegments.last;
          onRequest?.call('${request.method} $table');
          if (request.method == 'GET') {
            final code = broken[table];
            return code != null
                ? answer({'code': code, 'message': 'broken'}, 400)
                : answer(
                  table == 'user_favorite_events' &&
                          request.url.query.contains(_guest)
                      ? guest().rows.favoriteEvents
                      : const [],
                  200,
                );
          }
          final body = jsonDecode(request.body);
          final rows = (body is List ? body : [body]).cast<Map>();
          for (final column in computed) {
            if (rows.any((row) => row.containsKey(column))) {
              return answer({
                'code': '428C9',
                'message':
                    'cannot insert a non-DEFAULT value into column "$column"',
              }, 400);
            }
          }
          for (final row in rows) {
            if (refused[row['title'] ?? row['name'] ?? row['folder_id']]
                case final code?) {
              return answer({'code': code, 'message': 'refused'}, 403);
            }
          }
          (tables[request.url.pathSegments.last] ??= []).addAll(rows);
          return answer(const [], 201);
        }),
      );
      addTearDown(client.dispose);
      return (client: client, tables: tables);
    }

    Future<GuestMergeOutcome> join(
      SupabaseClient client,
      _MemoryStore store, {
      int day = 0,
    }) => DesktopGuestAccountMerger(
      gateway: SupabaseGuestAccountMergeGateway(
        client,
        now: () => DateTime.utc(2026, 12, 27 + day),
      ),
      pendingStore: store,
      adoptPlayData: null,
    ).replayPending(targetUserId: _member, signedInFromGuestId: _guest);

    Future<_MemoryStore> waiting() async {
      final store = _MemoryStore();
      await store.write([guest()]);
      return store;
    }

    List<Object?> titles(Map<String, List<Map>> tables) => [
      for (final row in tables['user_saved_analyses'] ?? const <Map>[])
        row['title'],
    ];

    test('a liked game arrives, without the computed column', () async {
      final (:client, :tables) = server(computed: {'primary_tag', 'color'});
      final store = await waiting();

      expect((await join(client, store)).status, GuestMergeStatus.merged);
      expect(titles(tables), ['liked', 'saved']);
      expect(tables['user_folders'], hasLength(2));
      expect(tables['user_favorite_players'], hasLength(1));
      expect(tables['user_favorite_events'], hasLength(1));
      expect(await store.only, isNull);
    });

    test('a followed book that is gone ends there: a like removed since does '
        'not come back', () async {
      final (:client, :tables) = server(refused: {'gone-book': '42501'});
      final store = await waiting();

      expect((await join(client, store)).status, GuestMergeStatus.merged);
      expect(titles(tables), ['liked', 'saved']);

      tables.clear(); // The person removes everything that was copied.
      await join(client, store);
      expect(tables, isEmpty);
    });

    test('a refused game keeps nothing else away, is given three days, and '
        'brings nothing back', () async {
      final refused = {'liked': '23514'};
      final (:client, :tables) = server(refused: refused);
      final store = await waiting();

      expect((await join(client, store)).status, GuestMergeStatus.failed);
      expect(titles(tables), ['saved']);
      expect(tables['user_favorite_players'], hasLength(1));
      expect(tables['user_favorite_events'], hasLength(1));

      // One sign-in asks several times: that is one day.
      tables.clear();
      for (var i = 0; i < 5; i++) {
        await join(client, store);
      }
      expect(tables, isEmpty);
      expect(await store.only, isNotNull);
      await join(client, store, day: 1);
      expect(await store.only, isNotNull);

      // The server takes it after all: that one game, and no more.
      final kept = Map.of(store.files);
      refused.clear();
      await join(client, store, day: 2);
      expect(tables.keys, ['user_saved_analyses']);
      expect(titles(tables), ['liked']);

      store.files.addAll(kept);
      refused['liked'] = '23514';
      await join(client, store, day: 2);
      expect(await store.only, isNull);
    });

    test('a fault on our side is no refusal', () async {
      final refused = {'saved': '42P01'};
      final (:client, :tables) = server(refused: refused);
      final store = await waiting();
      for (var day = 0; day < 9; day++) {
        await join(client, store, day: day);
      }
      expect(tables['user_favorite_events'], hasLength(1));
      refused.clear();
      expect((await join(client, store)).status, GuestMergeStatus.merged);
      expect(titles(tables), ['liked', 'saved']);
    });

    test('a refused folder takes only its own games along', () async {
      final (:client, :tables) = server(refused: {'Prep': '23514'});
      final store = await waiting();
      expect((await join(client, store)).status, GuestMergeStatus.failed);
      expect(titles(tables), ['liked']);
      expect(tables['user_folders'], hasLength(1));
    });

    test('a busy server stops the sign-in, a broken table does not', () async {
      Future<_MemoryStore> capture(Map<String, String> broken) async {
        final store = _MemoryStore();
        await DesktopGuestAccountMerger(
          gateway: SupabaseGuestAccountMergeGateway(
            server(broken: broken).client,
          ),
          pendingStore: store,
        ).captureGuest(_guest);
        return store;
      }

      for (final table in ['user_folders', 'user_saved_analyses']) {
        await expectLater(capture({table: '57014'}), throwsA(anything));
        final store = await capture({table: '42P01'});
        expect((await store.only)?.rows.favoriteEvents, hasLength(1));
      }
    });

    test('signed out while the copy is written: nothing is planned or counted '
        'as someone else', () async {
      var signedIn = true;
      String? signsOutAt;
      final refused = <String, String>{};
      final (:client, :tables) = server(
        refused: refused,
        onRequest: (request) {
          if (request != signsOutAt) return;
          // From here on the server sees someone else.
          signedIn = false;
          refused.addAll({'My Likes': '42501'});
        },
      );
      final store = await waiting();
      Future<GuestMergeOutcome> start() => DesktopGuestAccountMerger(
        gateway: SupabaseGuestAccountMergeGateway(client),
        pendingStore: store,
        adoptPlayData: null,
        isSignedIn: (_) => signedIn,
      ).replayPending(targetUserId: _member, signedInFromGuestId: _guest);

      signsOutAt = 'GET user_folders';
      await start();
      expect(tables, isEmpty);
      expect((await store.only)?.rest, isNull);

      signedIn = true;
      signsOutAt = 'POST user_folders';
      final stopped = await start();
      expect((stopped.status, stopped.error), (GuestMergeStatus.failed, null));
      final rest = (await store.only)!.rest!;
      expect(rest.folders, hasLength(2));
      expect(rest.folders.any((row) => row.containsKey('_tries')), isFalse);

      signedIn = true;
      signsOutAt = null;
      refused.clear();
      expect((await start()).status, GuestMergeStatus.merged);
      expect(titles(tables), ['liked', 'saved']);
    });
  });

  group('who a waiting copy is for', () {
    const someone = 'someone-else';
    final noon = DateTime.utc(2026, 12, 1, 12);
    late _FakeGateway gateway;
    late _MemoryStore store;

    setUp(() {
      gateway = _FakeGateway();
      store = _MemoryStore();
      _seedGuest(gateway);
    });

    /// A start of the app, with nothing left in memory.
    DesktopGuestAccountMerger app() => _merger(gateway, store);

    Future<void> signIn(String user, {String? from, required Duration after}) =>
        app().replayPending(
          targetUserId: user,
          signedInFromGuestId: from,
          now: noon.add(after),
        );

    int things(String user) {
      final account = gateway.account(user);
      return account.players.length +
          account.events.length +
          account.folders.length +
          account.analyses.length;
    }

    test('website: given up, and someone signs in much later', () async {
      await app().captureGuest(_guest, leavesPage: true, now: noon);
      await signIn(someone, after: const Duration(minutes: 15));
      await signIn(someone, after: const Duration(days: 365));
      expect(things(someone), 0);
      expect(await store.only, isNull);
    });

    test('website: the page that comes back knows whose it is', () async {
      await app().captureGuest(_guest, leavesPage: true, now: noon);
      gateway.failAfterFolders = true;
      await signIn(_member, after: const Duration(minutes: 14));
      gateway.failAfterFolders = false;
      // From here on it has its owner, whoever signs in and whenever.
      await signIn(someone, after: const Duration(minutes: 14));
      expect(things(someone), 0);
      await signIn(_member, after: const Duration(days: 40));
      expect(things(_member), 6);
      expect(await store.only, isNull);
    });

    test('app: quit during the sign-in, and another guest signs in', () async {
      gateway.account('guest-2').events.add({
        'event_id': 'ev-2',
        'event_name': 'Tata Steel',
      });
      await app().captureGuest(_guest, now: noon);
      await app().captureGuest('guest-2', now: noon);
      await signIn(someone, from: 'guest-2', after: Duration.zero);
      await signIn(someone, after: const Duration(minutes: 1));
      expect(things(someone), 1);
      expect(gateway.account(someone).events.single['event_id'], 'ev-2');
    });

    test('a cancelled sign-in, a deleted guest or account, and a guest '
        'without anything leave no copy', () async {
      await app().captureGuest(_guest, leavesPage: true, now: noon);
      await app().signInCancelled(_guest);
      expect(await store.only, isNull);

      await app().captureGuest(_guest, now: noon);
      await app().forgetUser(_guest);
      expect(await store.only, isNull);

      await app().captureGuest(_guest, now: noon);
      gateway.failAfterFolders = true;
      await signIn(_member, from: _guest, after: Duration.zero);
      await app().captureGuest(_guest, now: noon);
      await app().signInCancelled(_guest);
      expect((await store.only)?.targetUserId, _member);
      await app().forgetUser(_member);
      expect(await store.only, isNull);

      await app().captureGuest(_guest, now: noon);
      gateway.accounts.remove(_guest);
      await app().captureGuest(_guest, now: noon);
      expect(await store.only, isNull);
    });

    test('a copy of an older build goes to nobody, and ends', () async {
      store.files['guest_merge_pending_v1'] =
          GuestAccountSnapshot(
            guestUserId: _guest,
            capturedAt: noon,
            leavesPage: true,
            rows: gateway.account(_guest).rows(),
          ).encode();
      await signIn(_member, after: const Duration(minutes: 1));
      expect(things(_member), 0);
      expect(await store.only, isNotNull);
      await signIn(_member, after: const Duration(days: 31));
      expect(things(_member), 0);
      expect(await store.only, isNull);
      expect(store.files.keys, ['guest_merge_pending_v2']);
    });

    test('the likes go into the Likes the app made meanwhile', () {
      final plan = GuestMergePlan(
        folders: [_folder('likes', 'My Likes', liked: true)],
        savedAnalyses: [_analysis('like', 'likes')],
      );
      final resolved = resolveGuestFolderClash(plan, plan.folders.single, [
        _folder('own', 'My Likes', liked: true),
      ]);
      expect(resolved.folders, isEmpty);
      expect(resolved.savedAnalyses.single['folder_id'], 'own');
    });
  });

  group('merge planning rules', () {
    test('the default folders every account has are not copied when empty, or '
        'when the account has its own', () {
      List<GuestMergeRow> defaults(String owner) => [
        _folder('$owner-db', 'My Database'),
        _folder('$owner-sub', 'My Subdatabase', parentId: '$owner-db'),
        _folder('$owner-likes', 'My Likes', liked: true),
      ];
      GuestMergePlan plan({
        List<GuestMergeRow> games = const [],
        List<GuestMergeRow>? own,
      }) => planGuestAccountMerge(
        snapshot: GuestAccountSnapshot(
          guestUserId: _guest,
          capturedAt: DateTime.utc(2026, 12, 28),
          rows: GuestAccountRows(
            folders: [...defaults('g'), _folder('g-prep', 'Prep')],
            savedAnalyses: games,
          ),
        ),
        destination: GuestAccountRows(folders: own ?? defaults('m')),
        targetUserId: _member,
      );

      expect(plan().folders.map((f) => f['name']), ['Prep']);
      expect(plan(own: const []).folders.map((f) => f['name']), ['Prep']);

      final games = [_analysis('g-a', 'g-sub', gameId: 'game-1')];
      final joined = plan(games: games);
      expect(joined.folders.map((f) => f['name']), ['Prep']);
      expect(joined.savedAnalyses.single['folder_id'], 'm-sub');
      expect(plan(games: games, own: const []).folders.map((f) => f['name']), [
        'My Database',
        'My Subdatabase',
        'Prep',
      ]);
    });

    GuestAccountSnapshot snapshotOf(GuestAccountRows rows) =>
        GuestAccountSnapshot(
          guestUserId: _guest,
          capturedAt: DateTime.utc(2026, 9, 1),
          rows: rows,
        );

    test('likes are matched by flag, duplicates merged, distinct kept', () {
      final plan = planGuestAccountMerge(
        snapshot: snapshotOf(
          GuestAccountRows(
            folders: [
              _folder('g-likes', 'Hearts', liked: true),
              _folder('g-named', 'Liked Games', liked: false),
            ],
            savedAnalyses: [
              _analysis('g-l1', 'g-likes', gameId: 'game-1'),
              _analysis('g-l2', 'g-likes', gameId: 'game-2'),
            ],
          ),
        ),
        destination: GuestAccountRows(
          folders: [
            {'id': 'm-likes', 'name': 'Favourites', 'is_liked_games': true},
          ],
          savedAnalyses: [
            {'id': 'm-l1', 'folder_id': 'm-likes', 'source_game_id': 'game-1'},
          ],
        ),
        targetUserId: _member,
      );

      // The flagged guest folder maps onto the destination's; the folder that
      // only shares the display name is copied as its own document.
      expect(plan.folders, hasLength(1));
      expect(plan.folders.single['name'], 'Liked Games');
      expect(plan.savedAnalyses, hasLength(1));
      expect(plan.savedAnalyses.single['source_game_id'], 'game-2');
      expect(plan.savedAnalyses.single['folder_id'], 'm-likes');
    });

    test('a copied folder never reuses a name the destination holds', () {
      final plan = planGuestAccountMerge(
        snapshot: snapshotOf(
          GuestAccountRows(
            folders: [
              _folder('g-open', 'Openings'),
              _folder('g-end', 'Endgames'),
            ],
          ),
        ),
        destination: const GuestAccountRows(
          folders: [
            {'id': 'm-open', 'name': 'Openings'},
            {'id': 'm-open-2', 'name': 'Openings 2'},
          ],
        ),
        targetUserId: _member,
      );
      // UNIQUE(user_id, name) spans the whole tree: a same-named copy failed
      // the write and aborted the merge (CHESSEVER-1Z7).
      expect(plan.folders.map((f) => f['name']), ['Openings 3', 'Endgames']);
    });

    test('permanent folders map onto the destination defaults', () {
      final plan = planGuestAccountMerge(
        snapshot: snapshotOf(
          GuestAccountRows(
            folders: [
              _folder('g-my-folder', 'My Folder'),
              _folder('g-my-db', 'My Database', parentId: 'g-my-folder'),
            ],
            savedAnalyses: [_analysis('g-a', 'g-my-db')],
          ),
        ),
        destination: const GuestAccountRows(
          folders: [
            {'id': 'm-my-folder', 'name': 'My Folder', 'parent_id': null},
            {
              'id': 'm-my-db',
              'name': 'My Database',
              'parent_id': 'm-my-folder',
            },
          ],
        ),
        targetUserId: _member,
      );
      expect(plan.folders, isEmpty);
      expect(plan.savedAnalyses.single['folder_id'], 'm-my-db');
    });

    test('destination preferences win on conflict', () {
      final withDestination = planGuestAccountMerge(
        snapshot: snapshotOf(
          const GuestAccountRows(
            engineSettings: {'user_id': _guest, 'selected_country_code': 'NO'},
            notificationPreferences: {'user_id': _guest, 'daily_digest': true},
          ),
        ),
        destination: const GuestAccountRows(
          engineSettings: {'user_id': _member, 'selected_country_code': 'IN'},
        ),
        targetUserId: _member,
      );
      expect(withDestination.engineSettings, isNull);
      expect(withDestination.notificationPreferences?['user_id'], _member);
      expect(withDestination.notificationPreferences?['daily_digest'], isTrue);
    });

    test('a guest favourite the destination already has is not duplicated', () {
      final plan = planGuestAccountMerge(
        snapshot: snapshotOf(
          const GuestAccountRows(
            favoritePlayers: [
              {'fide_id': '1503014', 'player_name': 'Carlsen, M.'},
              {'fide_id': null, 'player_name': 'Firouzja, Alireza'},
            ],
          ),
        ),
        destination: const GuestAccountRows(
          favoritePlayers: [
            {'fide_id': '1503014', 'player_name': 'Carlsen, Magnus'},
          ],
        ),
        targetUserId: _member,
      );
      expect(plan.favoritePlayers.single['player_name'], 'Firouzja, Alireza');
    });

    test('purchased entitlements are not part of the carried data', () {
      final json = const GuestAccountRows().toJson();
      expect(
        json.keys.where(
          (k) => k.contains('subscri') && k != 'book_subscriptions',
        ),
        isEmpty,
      );
      expect(json.keys.any((k) => k.contains('entitlement')), isFalse);
    });

    test('never plans a merge into the guest itself or an empty target', () {
      final snapshot = snapshotOf(
        GuestAccountRows(folders: [_folder('g', 'Prep')]),
      );
      expect(
        planGuestAccountMerge(
          snapshot: snapshot,
          destination: const GuestAccountRows(),
          targetUserId: _guest,
        ).isEmpty,
        isTrue,
      );
      expect(
        planGuestAccountMerge(
          snapshot: snapshot,
          destination: const GuestAccountRows(),
          targetUserId: ' ',
        ).isEmpty,
        isTrue,
      );
    });

    test('derived ids are deterministic, distinct and uuid shaped', () {
      final a = deriveGuestMergeRowId(targetUserId: _member, guestRowId: 'x');
      final again = deriveGuestMergeRowId(
        targetUserId: _member,
        guestRowId: 'x',
      );
      final b = deriveGuestMergeRowId(targetUserId: _member, guestRowId: 'y');
      expect(a, again);
      expect(a, isNot(b));
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(a),
        isTrue,
      );
    });

    test('cyclic parent links do not recurse forever', () {
      final plan = planGuestAccountMerge(
        snapshot: snapshotOf(
          GuestAccountRows(
            folders: [
              _folder('c1', 'One', parentId: 'c2'),
              _folder('c2', 'Two', parentId: 'c1'),
            ],
          ),
        ),
        destination: const GuestAccountRows(),
        targetUserId: _member,
      );
      expect(plan.folders, hasLength(2));
    });
  });

  group('pending snapshot storage', () {
    test('file store round-trips and clears', () async {
      final dir = await Directory.systemTemp.createTemp('guest_merge_test');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileGuestMergePendingStore(directory: () async => dir);

      expect(await store.read(), isEmpty);
      await store.write([
        GuestAccountSnapshot(
          guestUserId: _guest,
          capturedAt: DateTime.utc(2026, 9, 1),
          rows: GuestAccountRows(folders: [_folder('g', 'Prep')]),
        ),
      ]);
      final read = await store.read();
      expect(read.single.guestUserId, _guest);
      expect(read.single.rows.folders.single['name'], 'Prep');
      await store.write(const []);
      expect(await store.read(), isEmpty);
    });
  });
}
