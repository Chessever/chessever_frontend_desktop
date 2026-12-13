import 'dart:convert';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_ledger.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

const _najdorfMoves = [
  'e4',
  'c5',
  'Nf3',
  'd6',
  'd4',
  'cxd4',
  'Nxd4',
  'Nf6',
  'Nc3',
  'a6',
];

RepertoireOpening _opening(
  String eco,
  String label, {
  List<String> moves = const [],
  bool aggregate = false,
}) =>
    RepertoireOpening.fromJson({
      'eco': eco,
      'label': label,
      'moves': moves,
      'aggregate': aggregate,
    })!;

final _najdorf = _opening('B90', 'Sicilian Najdorf', moves: _najdorfMoves);
final _petrov = _opening('C42', 'Petrov Defense', aggregate: true);
final _caro = _opening(
  'B12',
  'Caro-Kann Advance',
  moves: ['e4', 'c6', 'd4', 'd5', 'e5'],
);
final _london = _opening('D02', 'London System', aggregate: true);
// A named line whose moves do not replay: matched by its ECO code.
final _broken = _opening('C15', 'French Winawer odd', moves: ['e4', 'Ne2-g3']);

String _fenAfter(List<String> sans) {
  Position position = Chess.initial;
  for (final san in sans) {
    position = position.play(position.parseSan(san)!);
  }
  return position.fen;
}

final _italian =
    RepertoirePosition.fromJson({
      'fen': _fenAfter(['e4', 'e5', 'Nf3', 'Nc6', 'Bc4']),
      'title': 'Italian',
      'moves': ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4'],
    })!;
final _queensGambit =
    RepertoirePosition.fromJson({
      'fen': _fenAfter(['d4', 'd5', 'c4']),
      'title': "Queen's Gambit",
      'moves': ['d4', 'd5', 'c4'],
    })!;

DateTime _t(int seconds) =>
    DateTime.utc(2026, 12, 11, 12).add(Duration(seconds: seconds));

const _opn = RepertoireEntryKind.opening;
const _pos = RepertoireEntryKind.position;

List<String> _ids(List<RepertoireOpening> openings) => [
  for (final opening in openings) opening.id,
];

/// The server's §3.1 write rule: an update applies only when its
/// `updated_at` is later than the stored one; `created_at` stays.
class _FakeServer {
  final rows = <String, Map<String, Object?>>{};

  void upsert(Iterable<RepertoireSyncEntry> sent) {
    for (final entry in sent) {
      final row = entry.toRow('user');
      final id = '${row['kind']}|${row['entry_key']}';
      final stored = rows[id];
      if (stored != null) {
        final incoming = DateTime.parse(row['updated_at']! as String);
        final current = DateTime.parse(stored['updated_at']! as String);
        if (!incoming.isAfter(current)) continue;
        row['created_at'] = stored['created_at'];
      }
      rows[id] = row;
    }
  }

  List<RepertoireSyncEntry> pull() => [
    for (final row in rows.values)
      if (RepertoireSyncEntry.fromRow(jsonDecode(jsonEncode(row)))
          case final e?)
        e,
  ];
}

/// One sync: push the dirty rows, mark them pushed, then pull.
RepertoireSyncLedger _sync(RepertoireSyncLedger ledger, _FakeServer server) {
  final sent = ledger.dirtyEntries;
  server.upsert(sent);
  return ledger.markPushed(sent).mergePull(server.pull());
}

void main() {
  group('entries and rows', () {
    test('an opening row carries the contract columns', () {
      final entry = RepertoireSyncEntry.fromOpening(
        _najdorf,
        now: _t(0),
        sortOrder: 3,
      );
      expect(
        entry.entryKey,
        '["B90","Sicilian Najdorf",["e4","c5","Nf3","d6","d4","cxd4","Nxd4","Nf6","Nc3","a6"]]',
      );
      expect(entry.positionKey, _najdorf.match.positionKeys.single);
      expect(entry.matchPositionKeys, _najdorf.match.positionKeys);
      expect(entry.matchEcoCodes, isEmpty);
      expect(entry.matchUnindexedEcoCodes, ['B90']);
      expect(entry.dirty, isTrue);

      final row = entry.toRow('user-1');
      expect(row.keys.toSet(), {
        'user_id',
        'kind',
        'entry_key',
        'data',
        'position_key',
        'match_position_keys',
        'match_eco_codes',
        'match_unindexed_eco_codes',
        'sort_order',
        'created_at',
        'updated_at',
        'deleted_at',
      });
      expect(row['user_id'], 'user-1');
      expect(row['kind'], 'opening');
      expect(row['data'], _najdorf.toJson());
      expect(row['sort_order'], 3.0);
      expect(row['updated_at'], '2026-12-11T12:00:00.000Z');
      expect(row['deleted_at'], isNull);
      expect(row.containsKey('deleted_at'), isTrue);
    });

    test(
      'an aggregate opening and a non-replaying line have no position key',
      () {
        final petrov = RepertoireSyncEntry.fromOpening(
          _petrov,
          now: _t(0),
          sortOrder: 1,
        );
        expect(petrov.positionKey, isNull);
        expect(petrov.matchEcoCodes, ['C42']);
        final broken = RepertoireSyncEntry.fromOpening(
          _broken,
          now: _t(0),
          sortOrder: 1,
        );
        expect(broken.positionKey, isNull);
        expect(broken.matchEcoCodes, ['C15']);
      },
    );

    test('a position row is keyed by its four-field key', () {
      final entry = RepertoireSyncEntry.fromPosition(
        _italian,
        now: _t(0),
        sortOrder: 1,
      );
      expect(entry.entryKey, _italian.id);
      expect(entry.positionKey, _italian.id);
      expect(entry.matchPositionKeys, [_italian.id]);
      expect(entry.toRow('u')['data'], _italian.toJson());
    });

    test('fromRow reads a server row and tolerates odd values', () {
      final entry =
          RepertoireSyncEntry.fromRow({
            'user_id': 'u',
            'kind': 'opening',
            'entry_key': _najdorf.id,
            'data': _najdorf.toJson(),
            'position_key': null,
            'match_position_keys': ['x', 3],
            'match_eco_codes': null,
            'sort_order': '2.5',
            'created_at': '2026-12-11T12:00:00.123456+00:00',
            'updated_at': '2026-12-11T13:00:00.000001+00:00',
            'deleted_at': null,
            'server_updated_at': 'not a time',
          })!;
      expect(entry.kind, _opn);
      expect(entry.sortOrder, 2.5);
      expect(entry.matchPositionKeys, ['x']);
      expect(entry.matchEcoCodes, isEmpty);
      expect(entry.createdAt, DateTime.utc(2026, 12, 11, 12, 0, 0, 123, 456));
      expect(entry.updatedAt, DateTime.utc(2026, 12, 11, 13, 0, 0, 0, 1));
      expect(entry.serverUpdatedAt, isNull);
      expect(entry.dirty, isFalse);
      expect(entry.opening!.id, _najdorf.id);

      expect(
        RepertoireSyncEntry.fromRow({'kind': 'color', 'entry_key': 'x'}),
        isNull,
      );
      expect(RepertoireSyncEntry.fromRow({'kind': 'opening'}), isNull);
      expect(RepertoireSyncEntry.fromRow('nope'), isNull);
    });

    test('timestamps keep microseconds through a row', () {
      final now = DateTime.utc(2026, 12, 11, 12, 0, 0, 1, 2);
      final entry = RepertoireSyncEntry.fromOpening(
        _petrov,
        now: now,
        sortOrder: 1,
      );
      final back = RepertoireSyncEntry.fromRow(entry.toRow('u'))!;
      expect(back.updatedAt, now);
      expect(back.sameContent(entry), isTrue);
    });

    test('settings rows drop sorts the server does not take', () {
      final settings = RepertoireSyncSettings(
        star: RepertoireStarChoice.notify,
        starUpdatedAt: _t(1),
        pace: GameTimeControlFilter.blitz,
        minRating: 2000,
        maxRating: 4000,
        sorts: const [
          GameSortCriterion(field: GamebaseSortField.date),
          GameSortCriterion(field: GamebaseSortField.event),
          GameSortCriterion(
            field: GamebaseSortField.avgElo,
            direction: GamebaseSortDirection.asc,
          ),
        ],
        filtersUpdatedAt: _t(2),
      );
      final row = settings.toRow('u');
      expect(row, {
        'user_id': 'u',
        'star': 'notify',
        'star_updated_at': _t(1).toIso8601String(),
        'pace': 'blitz',
        'min_rating': 2000,
        'max_rating': 3500,
        'sorts': [
          {'field': 'date', 'direction': 'desc'},
          {'field': 'avgElo', 'direction': 'asc'},
        ],
        'filters_updated_at': _t(2).toIso8601String(),
      });
      final back = RepertoireSyncSettings.fromRow(row)!;
      expect(back.star, RepertoireStarChoice.notify);
      expect(back.pace, GameTimeControlFilter.blitz);
      expect(back.maxRating, 3500);
      expect(back.sorts, hasLength(2));
      expect(back.starUpdatedAt, _t(1));
      expect(back.dirty, isFalse);
    });
  });

  group('last writer wins', () {
    RepertoireSyncEntry remote(
      RepertoireOpening opening,
      DateTime updatedAt, {
      DateTime? deletedAt,
      double sortOrder = 1,
    }) => RepertoireSyncEntry.fromOpening(
      opening,
      now: _t(0),
      sortOrder: sortOrder,
    ).copyWith(updatedAt: updatedAt, deletedAt: deletedAt, dirty: false);

    test('a clean local row takes the remote row', () {
      final added = RepertoireSyncLedger.empty.addOpening(_najdorf, now: _t(5));
      final ledger = added.markPushed(added.dirtyEntries);
      expect(ledger.dirtyEntries, isEmpty);
      final merged = ledger.mergePull([
        remote(_najdorf, _t(1), deletedAt: _t(1)),
      ]);
      // Even an older remote row replaces a clean one: the server decided.
      expect(merged.liveOpenings(), isEmpty);
      expect(merged.entry(_opn, _najdorf.id)!.dirty, isFalse);
    });

    test('a dirty local row loses to a later remote row', () {
      final ledger = RepertoireSyncLedger.empty.addOpening(
        _najdorf,
        now: _t(5),
      );
      final merged = ledger.mergePull([
        remote(_najdorf, _t(9), deletedAt: _t(9)),
      ]);
      final row = merged.entry(_opn, _najdorf.id)!;
      expect(row.isLive, isFalse);
      expect(row.dirty, isFalse);
    });

    test('a dirty local row beats an earlier remote row', () {
      final ledger = RepertoireSyncLedger.empty.addOpening(
        _najdorf,
        now: _t(9),
      );
      final merged = ledger.mergePull([
        remote(_najdorf, _t(5), deletedAt: _t(5)),
      ]);
      final row = merged.entry(_opn, _najdorf.id)!;
      expect(row.isLive, isTrue);
      expect(row.dirty, isTrue);
      expect(row.updatedAt, _t(9));
    });

    test('a tie goes to the server', () {
      final ledger = RepertoireSyncLedger.empty.addOpening(
        _najdorf,
        now: _t(5),
      );
      final merged = ledger.mergePull([
        remote(_najdorf, _t(5), deletedAt: _t(5)),
      ]);
      final row = merged.entry(_opn, _najdorf.id)!;
      expect(row.isLive, isFalse);
      expect(row.dirty, isFalse);
    });

    test('a local row the server lacks stays only while dirty', () {
      final dirty = RepertoireSyncLedger.empty.addOpening(_najdorf, now: _t(1));
      expect(dirty.mergePull(const []).liveOpenings(), hasLength(1));

      final clean = dirty.markPushed(dirty.dirtyEntries);
      expect(clean.mergePull(const []).entries, isEmpty);
    });

    test('remote-only rows are added, clean', () {
      final merged = RepertoireSyncLedger.empty.mergePull([
        remote(_petrov, _t(1)),
      ]);
      expect(_ids(merged.liveOpenings()), [_petrov.id]);
      expect(merged.dirtyEntries, isEmpty);
    });

    test('settings merge star and filters on their own clocks', () {
      final local = RepertoireSyncLedger(
            settings: RepertoireSyncSettings(starUpdatedAt: _t(0)),
          )
          .setStar(RepertoireStarChoice.notify, now: _t(10))
          .setFilters(
            GameFilter(timeControl: GameTimeControlFilter.rapid),
            now: _t(10),
          );
      final remote = RepertoireSyncSettings(
        star: RepertoireStarChoice.quiet,
        starUpdatedAt: _t(5),
        pace: GameTimeControlFilter.classical,
        minRating: 2200,
        filtersUpdatedAt: _t(20),
      );
      final merged = local.mergePull(const [], remote).settings!;
      expect(merged.star, RepertoireStarChoice.notify);
      expect(merged.starDirty, isTrue);
      expect(merged.starUpdatedAt, _t(10));
      expect(merged.pace, GameTimeControlFilter.classical);
      expect(merged.minRating, 2200);
      expect(merged.filtersDirty, isFalse);

      // Not dirty: the remote group is taken whatever its clock.
      final pushed = local.markPushed(const [], local.settings);
      final taken = pushed.mergePull(const [], remote).settings!;
      expect(taken.star, RepertoireStarChoice.quiet);
      expect(taken.dirty, isFalse);

      // No remote row: kept while dirty, dropped when clean.
      expect(local.mergePull(const []).settings, isNotNull);
      expect(pushed.mergePull(const []).settings, isNull);
    });

    test('a settings tie goes to the server', () {
      final local = RepertoireSyncLedger.empty.setStar(
        RepertoireStarChoice.notify,
        now: _t(5),
      );
      final merged = local.mergePull(
        const [],
        RepertoireSyncSettings(
          star: RepertoireStarChoice.off,
          starUpdatedAt: _t(5),
        ),
      );
      expect(merged.settings!.star, RepertoireStarChoice.off);
      expect(merged.settings!.starDirty, isFalse);
    });
  });

  group('tombstones', () {
    test('remove keeps the data and marks the row dirty', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .remove(_opn, _najdorf.id, now: _t(2));
      final row = ledger.entry(_opn, _najdorf.id)!;
      expect(row.deletedAt, _t(2));
      expect(row.updatedAt, _t(2));
      expect(row.data, _najdorf.toJson());
      expect(row.dirty, isTrue);
      expect(ledger.liveOpenings(), isEmpty);
      expect(ledger.remove(_opn, 'missing', now: _t(3)), same(ledger));
    });

    test('re-adding a tombstoned key revives it at the end', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(2))
          .remove(_opn, _najdorf.id, now: _t(3))
          .addOpening(_najdorf, now: _t(4));
      final row = ledger.entry(_opn, _najdorf.id)!;
      expect(row.isLive, isTrue);
      expect(row.updatedAt, _t(4));
      expect(row.createdAt, _t(1));
      expect(row.sortOrder, 3);
      expect(_ids(ledger.liveOpenings()), [_petrov.id, _najdorf.id]);
    });

    test('adding a live key changes nothing', () {
      final ledger = RepertoireSyncLedger.empty.addOpening(
        _najdorf,
        now: _t(1),
      );
      expect(ledger.addOpening(_najdorf, now: _t(2)), same(ledger));
    });

    test('an offline removal and a re-add elsewhere resolve by the later '
        'updated_at', () {
      for (final removeLater in [true, false]) {
        final server = _FakeServer();
        var phone = _sync(
          RepertoireSyncLedger.empty.addOpening(_najdorf, now: _t(1)),
          server,
        );
        // The desktop sees it, removes it and syncs.
        var desktop = _sync(RepertoireSyncLedger.empty, server);
        desktop = _sync(desktop.remove(_opn, _najdorf.id, now: _t(2)), server);
        // Now the phone (offline, still thinking it is live) removes it, and
        // the desktop (offline) adds it back.
        phone = phone.remove(
          _opn,
          _najdorf.id,
          now: removeLater ? _t(20) : _t(10),
        );
        desktop = desktop.addOpening(
          _najdorf,
          now: removeLater ? _t(10) : _t(20),
        );
        // Both come online, in either order, and sync twice.
        desktop = _sync(desktop, server);
        phone = _sync(phone, server);
        desktop = _sync(desktop, server);
        phone = _sync(phone, server);

        final expected = removeLater ? <String>[] : [_najdorf.id];
        expect(_ids(phone.liveOpenings()), expected, reason: '$removeLater');
        expect(_ids(desktop.liveOpenings()), expected, reason: '$removeLater');
        expect(phone.dirtyEntries, isEmpty);
        expect(desktop.dirtyEntries, isEmpty);
      }
    });
  });

  group('ordering', () {
    test('new entries are appended per kind', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addPosition(_italian, now: _t(2))
          .addOpening(_petrov, now: _t(3))
          .addOpening(_caro, now: _t(4));
      expect(
        [for (final entry in ledger.liveEntries(_opn)) entry.sortOrder],
        [1, 2, 3],
      );
      expect(ledger.entry(_pos, _italian.id)!.sortOrder, 1);
      expect(_ids(ledger.liveOpenings()), [_najdorf.id, _petrov.id, _caro.id]);
    });

    test('a replaced opening keeps its slot', () {
      final base = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(2))
          .addOpening(_caro, now: _t(3));

      final middle = base.replaceOpening(_petrov.id, _london, now: _t(4));
      expect(_ids(middle.liveOpenings()), [_najdorf.id, _london.id, _caro.id]);
      expect(middle.entry(_opn, _london.id)!.sortOrder, 2);
      final old = middle.entry(_opn, _petrov.id)!;
      expect(old.isLive, isFalse);
      expect(old.deletedAt, _t(4));
      expect(old.data, _petrov.toJson());
      expect(old.dirty, isTrue);
      expect(old.sortOrder, 2);

      final first = base.replaceOpening(_najdorf.id, _london, now: _t(4));
      expect(_ids(first.liveOpenings()), [_london.id, _petrov.id, _caro.id]);
      expect(first.entry(_opn, _london.id)!.sortOrder, 1);

      final last = base.replaceOpening(_caro.id, _london, now: _t(4));
      expect(_ids(last.liveOpenings()), [_najdorf.id, _petrov.id, _london.id]);
      expect(last.entry(_opn, _london.id)!.sortOrder, 3);

      final single = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .replaceOpening(_najdorf.id, _london, now: _t(2));
      expect(_ids(single.liveOpenings()), [_london.id]);
      expect(single.entry(_opn, _london.id)!.sortOrder, 1);
    });

    test('a replacement between neighbours takes their midpoint', () {
      final ledger = RepertoireSyncLedger.fromEntries([
        for (final (opening, sort) in [
          (_najdorf, 1.0),
          (_petrov, 2.0),
          (_caro, 5.0),
        ])
          RepertoireSyncEntry.fromOpening(opening, now: _t(0), sortOrder: sort),
      ]).replaceOpening(_petrov.id, _london, now: _t(1));
      expect(ledger.entry(_opn, _london.id)!.sortOrder, 3);
      expect(_ids(ledger.liveOpenings()), [_najdorf.id, _london.id, _caro.id]);
    });

    test('replacing with the same key only bumps data and clock', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(2))
          .replaceOpening(_najdorf.id, _najdorf, now: _t(3));
      final row = ledger.entry(_opn, _najdorf.id)!;
      expect(row.isLive, isTrue);
      expect(row.sortOrder, 1);
      expect(row.updatedAt, _t(3));
      expect(row.createdAt, _t(1));
      expect(ledger.entries, hasLength(2));
    });

    test('ties are broken by created_at, then entry_key', () {
      final ledger = RepertoireSyncLedger.fromEntries([
        RepertoireSyncEntry.fromOpening(_petrov, now: _t(2), sortOrder: 1),
        RepertoireSyncEntry.fromOpening(_najdorf, now: _t(1), sortOrder: 1),
        RepertoireSyncEntry.fromOpening(_london, now: _t(1), sortOrder: 1),
        RepertoireSyncEntry.fromOpening(_caro, now: _t(9), sortOrder: 0.5),
      ]);
      final keys = [_najdorf.id, _london.id]..sort();
      expect(_ids(ledger.liveOpenings()), [_caro.id, ...keys, _petrov.id]);
    });
  });

  group('unparseable rows', () {
    test('are skipped, kept and never tombstoned', () {
      final odd =
          RepertoireSyncEntry.fromRow({
            'kind': 'opening',
            'entry_key': '["Z99"]',
            'data': {'label': 'from a future client'},
            'match_eco_codes': ['A00'],
            'sort_order': 1,
            'created_at': _t(0).toIso8601String(),
            'updated_at': _t(0).toIso8601String(),
          })!;
      final ledger = RepertoireSyncLedger.empty
          .mergePull([odd])
          .addOpening(_najdorf, now: _t(1));
      expect(_ids(ledger.liveOpenings()), [_najdorf.id]);
      final kept = ledger.entry(_opn, '["Z99"]')!;
      expect(kept.isLive, isTrue);
      expect(kept.dirty, isFalse);
      expect(ledger.dirtyEntries.map((entry) => entry.entryKey), [_najdorf.id]);
      // The new opening is placed after it.
      expect(ledger.entry(_opn, _najdorf.id)!.sortOrder, 2);
      // A later pull still has it, untouched.
      final pulled = ledger.mergePull([odd]);
      expect(pulled.entry(_opn, '["Z99"]')!.sameContent(odd), isTrue);
    });
  });

  group('markPushed', () {
    test('clears only rows not changed again since the push', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(1));
      final sent = ledger.dirtyEntries;
      final changed = ledger.remove(_opn, _petrov.id, now: _t(2));
      final pushed = changed.markPushed(sent);
      expect(pushed.entry(_opn, _najdorf.id)!.dirty, isFalse);
      expect(pushed.entry(_opn, _petrov.id)!.dirty, isTrue);
      expect(pushed.dirtyEntries.single.entryKey, _petrov.id);
    });

    test('clears each settings group on its own', () {
      final ledger = RepertoireSyncLedger.empty
          .setStar(RepertoireStarChoice.quiet, now: _t(1))
          .setFilters(GameFilter(minRating: 1800), now: _t(1));
      final sent = ledger.dirtySettings!;
      final changed = ledger.setStar(RepertoireStarChoice.notify, now: _t(2));
      final pushed = changed.markPushed(const [], sent);
      expect(pushed.settings!.starDirty, isTrue);
      expect(pushed.settings!.filtersDirty, isFalse);
      expect(pushed.settings!.star, RepertoireStarChoice.notify);
    });
  });

  group('adoption', () {
    RepertoireSyncEntry remoteRow(
      RepertoireOpening opening,
      double sort, {
      bool deleted = false,
    }) => RepertoireSyncEntry.fromOpening(
      opening,
      now: _t(-100),
      sortOrder: sort,
    ).copyWith(deletedAt: deleted ? _t(-50) : null, dirty: false);

    test('merges local, remote and guest entries, dropping nothing', () {
      final ledger = RepertoireSyncLedger.adopt(
        remote: [
          remoteRow(_petrov, 1),
          remoteRow(_najdorf, 2),
          remoteRow(_london, 3, deleted: true),
        ],
        // The account's own list, then a guest scope's, merged by the caller.
        localOpenings: [_najdorf, _caro, _london],
        localPositions: [_italian],
        localState: RepertoireState(openings: [_najdorf, _caro]),
        now: _t(0),
      );
      expect(ledger.adopted, isTrue);
      expect(_ids(ledger.liveOpenings()), [
        _petrov.id,
        _najdorf.id,
        _caro.id,
        _london.id,
      ]);
      expect(ledger.livePositions().single.id, _italian.id);

      // Remote overlap and remote-only rows stay clean, in remote order.
      expect(ledger.entry(_opn, _petrov.id)!.dirty, isFalse);
      final najdorf = ledger.entry(_opn, _najdorf.id)!;
      expect(najdorf.dirty, isFalse);
      expect(najdorf.sortOrder, 2);
      expect(najdorf.updatedAt, _t(-100));

      // Local-only rows are appended at now, dirty.
      final caro = ledger.entry(_opn, _caro.id)!;
      expect(caro.dirty, isTrue);
      expect(caro.sortOrder, 3);
      expect(caro.createdAt, _t(0));
      expect(caro.updatedAt, _t(0));

      // A remote tombstone of a local entry is revived, never the reverse.
      final london = ledger.entry(_opn, _london.id)!;
      expect(london.isLive, isTrue);
      expect(london.dirty, isTrue);
      expect(london.sortOrder, 4);
      expect(london.createdAt, _t(0));
      expect(london.updatedAt, _t(0));
      expect(ledger.entries.values.where((entry) => !entry.isLive), isEmpty);
    });

    test('with no remote settings, the local star and filters are dirty', () {
      final filters = GameFilter(
        timeControl: GameTimeControlFilter.blitz,
        minRating: 2100,
      );
      final ledger = RepertoireSyncLedger.adopt(
        remote: const [],
        localOpenings: [_najdorf],
        localPositions: const [],
        localState: RepertoireState(
          openings: [_najdorf],
          star: RepertoireStarChoice.quiet,
          filters: filters,
        ),
        now: _t(0),
      );
      final settings = ledger.settings!;
      expect(settings.star, RepertoireStarChoice.quiet);
      expect(settings.pace, GameTimeControlFilter.blitz);
      expect(settings.minRating, 2100);
      expect(settings.starDirty, isTrue);
      expect(settings.filtersDirty, isTrue);
      expect(settings.starUpdatedAt, _t(0));
      expect(settings.filtersUpdatedAt, _t(0));
    });

    test('takes the stronger star and the remote filters', () {
      RepertoireSyncSettings adopted(
        RepertoireStarChoice local,
        RepertoireStarChoice remote,
      ) =>
          RepertoireSyncLedger.adopt(
            remote: const [],
            remoteSettings: RepertoireSyncSettings(
              star: remote,
              starUpdatedAt: _t(-10),
              pace: GameTimeControlFilter.classical,
              filtersUpdatedAt: _t(-10),
            ),
            localOpenings: [_najdorf],
            localPositions: const [],
            localState: RepertoireState(
              openings: [_najdorf],
              star: local,
              filters: GameFilter(timeControl: GameTimeControlFilter.rapid),
            ),
            now: _t(0),
          ).settings!;

      const off = RepertoireStarChoice.off;
      const quiet = RepertoireStarChoice.quiet;
      const notify = RepertoireStarChoice.notify;
      for (final (local, remote, expected) in [
        (notify, off, notify),
        (notify, quiet, notify),
        (quiet, off, quiet),
        (off, notify, notify),
        (quiet, notify, notify),
        (off, quiet, quiet),
        (quiet, quiet, quiet),
      ]) {
        final settings = adopted(local, remote);
        expect(settings.star, expected, reason: '$local vs $remote');
        expect(settings.starDirty, expected != remote);
        expect(settings.starUpdatedAt, expected != remote ? _t(0) : _t(-10));
        expect(settings.pace, GameTimeControlFilter.classical);
        expect(settings.filtersDirty, isFalse);
      }
    });

    test('pushes what it adopted and converges', () {
      final server =
          _FakeServer()..upsert([remoteRow(_petrov, 1).copyWith(dirty: true)]);
      var ledger = RepertoireSyncLedger.adopt(
        remote: server.pull(),
        localOpenings: [_najdorf],
        localPositions: [_queensGambit],
        localState: RepertoireState(openings: [_najdorf]),
        now: _t(0),
      );
      ledger = _sync(ledger, server);
      expect(ledger.dirtyEntries, isEmpty);
      expect(_ids(ledger.liveOpenings()), [_petrov.id, _najdorf.id]);
      expect(server.rows, hasLength(3));
    });
  });

  group('local JSON', () {
    test('round-trips the whole ledger', () {
      final ledger = RepertoireSyncLedger.adopt(
        remote: [
          RepertoireSyncEntry.fromOpening(
            _petrov,
            now: _t(-5),
            sortOrder: 1,
          ).copyWith(dirty: false),
        ],
        localOpenings: [_najdorf],
        localPositions: [_italian],
        localState: RepertoireState(
          openings: [_najdorf],
          star: RepertoireStarChoice.notify,
          filters: GameFilter(
            sorts: const [
              GameSortCriterion(
                field: GamebaseSortField.whiteElo,
                direction: GamebaseSortDirection.asc,
              ),
            ],
          ),
        ),
        now: DateTime.utc(2026, 12, 11, 12, 0, 0, 0, 7),
      ).remove(_opn, _petrov.id, now: _t(3));

      final encoded = ledger.encode();
      final doc = jsonDecode(encoded) as Map;
      expect(doc['v'], 1);
      expect(doc['adopted'], isTrue);
      expect((doc['entries'] as List).first, contains('entryKey'));
      expect((doc['entries'] as List).first, contains('dirty'));

      final back = RepertoireSyncLedger.decode(encoded);
      expect(back.encode(), encoded);
      expect(back.adopted, isTrue);
      expect(back.entries, hasLength(3));
      for (final entry in ledger.entries.values) {
        final copy = back.entry(entry.kind, entry.entryKey)!;
        expect(copy.sameContent(entry), isTrue);
        expect(copy.dirty, entry.dirty);
      }
      expect(back.settings!.star, RepertoireStarChoice.notify);
      expect(back.settings!.sorts.single.field, GamebaseSortField.whiteElo);
      expect(back.settings!.starDirty, isTrue);
    });

    test('garbage decodes to an empty ledger', () {
      for (final raw in [
        null,
        '',
        'not json',
        '[]',
        '{"v":2,"adopted":true}',
        '{"v":1,"adopted":"yes","entries":"x","settings":5}',
      ]) {
        final ledger = RepertoireSyncLedger.decode(raw);
        expect(ledger.entries, isEmpty, reason: raw);
        expect(ledger.adopted, isFalse, reason: raw);
        expect(ledger.settings, isNull, reason: raw);
      }
      final partial = RepertoireSyncLedger.decode(
        jsonEncode({
          'v': 1,
          'adopted': true,
          'entries': [
            7,
            {'kind': 'opening'},
            RepertoireSyncEntry.fromOpening(
              _petrov,
              now: _t(0),
              sortOrder: 1,
            ).toJson(),
          ],
        }),
      );
      expect(partial.adopted, isTrue);
      expect(_ids(partial.liveOpenings()), [_petrov.id]);
    });
  });

  group('alert criteria', () {
    test('equal RepertoireMatch.union of the live entries', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(2))
          .addOpening(_broken, now: _t(3))
          .addOpening(_caro, now: _t(4))
          .addPosition(_italian, now: _t(5))
          .addPosition(_queensGambit, now: _t(6))
          .remove(_opn, _caro.id, now: _t(7))
          .setStar(RepertoireStarChoice.notify, now: _t(8))
          .setFilters(
            GameFilter(
              timeControl: GameTimeControlFilter.rapid,
              minRating: 2000,
            ),
            now: _t(8),
          );
      final criteria = ledger.alertCriteria();
      final union = repertoireMatchOf(
        openings: ledger.liveOpenings(),
        positions: ledger.livePositions(),
      );
      expect(criteria.ecoCodes, union.ecoCodes);
      expect(criteria.positionKeys, union.positionKeys);
      expect(criteria.unindexedEcoCodes, union.unindexedEcoCodes);
      expect(criteria.ecoCodes, ['C15', 'C42']);
      expect(criteria.unindexedEcoCodes, ['B90']);
      expect(criteria.positionKeys, hasLength(3));
      expect(
        criteria.positionKeys,
        isNot(contains(_caro.match.positionKeys.single)),
      );
      expect(criteria.enabled, isTrue);
      expect(criteria.pace, GameTimeControlFilter.rapid);
      expect(criteria.minRating, 2000);

      expect(
        ledger
            .setStar(RepertoireStarChoice.quiet, now: _t(9))
            .alertCriteria()
            .enabled,
        isFalse,
      );
      expect(RepertoireSyncLedger.empty.alertCriteria().enabled, isFalse);
    });

    test('unindexed codes exclude codes matched exactly elsewhere', () {
      final wholeB90 = _opening(
        'B90',
        'Sicilian Najdorf family',
        aggregate: true,
      );
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(wholeB90, now: _t(2));
      final union = RepertoireMatch.union([_najdorf.match, wholeB90.match]);
      final criteria = ledger.alertCriteria();
      expect(criteria.unindexedEcoCodes, union.unindexedEcoCodes);
      expect(criteria.unindexedEcoCodes, isEmpty);
      expect(criteria.ecoCodes, ['B90']);
    });
  });

  group('visible state', () {
    test('rebuilds openings, star, filters and positions from the ledger', () {
      final ledger = RepertoireSyncLedger.empty
          .addOpening(_najdorf, now: _t(1))
          .addOpening(_petrov, now: _t(2))
          .addPosition(_italian, now: _t(3))
          .setStar(RepertoireStarChoice.quiet, now: _t(4))
          .setFilters(GameFilter(maxRating: 2700), now: _t(4));
      final state = ledger.visibleState();
      expect(_ids(state.openings), [_najdorf.id, _petrov.id]);
      expect(state.star, RepertoireStarChoice.quiet);
      expect(state.filters.maxRating, 2700);
      expect(ledger.visiblePositions().single.id, _italian.id);
      // Same JSON as the legacy cache key holds.
      final legacy = RepertoireState.decode(state.encode());
      expect(_ids(legacy.openings), _ids(state.openings));
    });

    test('setStar and setFilters with no change write nothing', () {
      final ledger = RepertoireSyncLedger.empty
          .setStar(RepertoireStarChoice.quiet, now: _t(1))
          .setFilters(GameFilter(minRating: 1500), now: _t(1));
      expect(
        ledger.setStar(RepertoireStarChoice.quiet, now: _t(2)),
        same(ledger),
      );
      expect(
        ledger.setFilters(GameFilter(minRating: 1500), now: _t(2)),
        same(ledger),
      );
    });
  });
}
