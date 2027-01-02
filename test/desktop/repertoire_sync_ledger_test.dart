import 'dart:convert';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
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

DateTime _t(int seconds) =>
    DateTime.utc(2026, 12, 11, 12).add(Duration(seconds: seconds));

const _opn = RepertoireEntryKind.opening;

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


}
