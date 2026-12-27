import 'package:chessever/desktop/state/smart_event_keep.dart';
import 'package:chessever/desktop/state/smart_event_space_pins.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:flutter/material.dart' show RangeValues;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

SmartEventRequest _request({
  Set<String> formats = const {},
  double min = kFilterMinElo,
}) =>
    smartEventRequestFromFilterState(
      FilterPopupState(
        formatsAndStates: formats,
        eloRange: RangeValues(min, kFilterMaxElo),
      ),
    )!;

/// `user_space_shortcuts` for one account, with the table's unique key.
class _FakeStore implements SmartEventSpacePinStore {
  _FakeStore({this.uid = 'user-1'});

  String? uid;
  final List<Map<String, dynamic>> rows = [];
  double otherKindsTop = 0;
  int _ids = 0;
  void Function()? onChange;
  bool failWrites = false;

  @override
  String? get userId => uid;

  @override
  Future<List<Map<String, dynamic>>> read(String userId) async {
    final own = [
      for (final row in rows)
        if (row['user_id'] == userId && row['kind'] == kSmartEventSpaceKind)
          Map<String, dynamic>.from(row),
    ];
    own.sort(
      (a, b) => (b['sort_index'] as num).compareTo(a['sort_index'] as num),
    );
    return own;
  }

  @override
  Future<double> topSortIndex(String userId) async {
    var top = otherKindsTop;
    for (final row in rows) {
      final index = (row['sort_index'] as num).toDouble();
      if (index > top) top = index;
    }
    return top;
  }

  @override
  Future<Map<String, dynamic>> insert(
    String userId,
    Map<String, dynamic> row,
  ) async {
    if (failWrites) throw StateError('offline');
    for (final existing in rows) {
      if (existing['target_id'] == row['target_id']) return existing;
    }
    final written = {
      ...row,
      'id': 'row-${_ids++}',
      'user_id': userId,
      'created_at': '2026-12-21T10:00:00Z',
    };
    rows.add(written);
    return written;
  }

  @override
  Future<void> delete(String userId, String targetId) async {
    if (failWrites) throw StateError('offline');
    rows.removeWhere((row) => row['target_id'] == targetId);
  }

  @override
  Future<void> update(
    String userId,
    String targetId,
    Map<String, dynamic> fields,
  ) async {
    if (failWrites) throw StateError('offline');
    for (final row in rows) {
      if (row['target_id'] == targetId) row.addAll(fields);
    }
  }

  @override
  void Function() watch(String userId, void Function() onChange) {
    this.onChange = onChange;
    return () => this.onChange = null;
  }
}

ProviderContainer _container(_FakeStore store) {
  final container = ProviderContainer(
    overrides: [
      smartEventSpacePinStoreProvider.overrideWithValue(store),
      currentUserProvider.overrideWithValue(null),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// A row exactly as the phone writes one for GM + Rapid.
Map<String, dynamic> _phoneRow() => {
  'id': 'phone-row',
  'user_id': 'user-1',
  'kind': 'smartEvent',
  'target_id': '2500-3200:rapid',
  'title': 'GM Rapid Games',
  'subtitle': 'From your 2500+ Rapid filter',
  'sort_index': 7,
  'created_at': '2026-12-20T09:00:00Z',
  'params': <String, dynamic>{
    'request': <String, dynamic>{
      'type': 'smart_event',
      'source': 'forYou',
      'tierLabel': 'GM Rapid',
      'titleSuffix': 'Games',
      'minElo': 2500,
      'maxElo': 3200,
      'caption': 'From your 2500+ Rapid filter',
      'countSingular': 'event',
      'countPlural': 'events',
      'formatsAndStates': ['rapid'],
      'savedAt': '2026-12-20T09:00:00.000',
    },
  },
};

void main() {
  group('row shape is the phone\'s', () {
    test('a pin written here is the row the phone writes', () {
      final request = _request(formats: {'rapid'}, min: 2500);
      final row = smartEventSpaceRow(request, sortIndex: 8);
      final phone = _phoneRow();

      expect(row['kind'], phone['kind']);
      expect(row['target_id'], phone['target_id']);
      expect(row['title'], phone['title']);
      expect(row['subtitle'], phone['subtitle']);
      expect(row['sort_index'], 8);

      final written =
          (row['params'] as Map<String, dynamic>)['request']
              as Map<String, dynamic>;
      final expected =
          (phone['params'] as Map<String, dynamic>)['request']
              as Map<String, dynamic>;
      expect(written.keys.toSet(), expected.keys.toSet());
      for (final key in expected.keys) {
        if (key == 'savedAt') continue;
        expect(written[key], expected[key], reason: key);
      }
      // The pin shares criteria, never the event snapshot or a push flag.
      expect(written.containsKey('events'), isFalse);
      expect(written.containsKey('notificationsEnabled'), isFalse);
    });

    test('a phone row reads back as the same smart event', () {
      final pin = SmartEventSpacePin.fromRow(_phoneRow())!;
      expect(pin.targetId, '2500-3200:rapid');
      expect(pin.request.criteriaKey, '2500-3200:rapid');
      expect(pin.request.displayName, 'GM Rapid Games');
      expect(pin.request.minElo, 2500);
      expect(pin.request.formatsAndStates, {'rapid'});
      expect(pin.request.events, isEmpty);
    });

    test('other kinds and unreadable rows are left alone', () {
      expect(
        SmartEventSpacePin.fromRow({..._phoneRow(), 'kind': 'event'}),
        isNull,
      );
      expect(
        SmartEventSpacePin.fromRow({..._phoneRow(), 'params': {}}),
        isNull,
      );
      // Criteria this build cannot read (the key holds more than the
      // request it parses to): never open the wrong games.
      expect(
        SmartEventSpacePin.fromRow({
          ..._phoneRow(),
          'target_id': '2500-3200:rapid:eco=B90,B91',
        }),
        isNull,
      );
    });
  });

  group('pins', () {
    test('a visitor has none and reads nothing', () async {
      final store = _FakeStore(uid: null)..rows.add(_phoneRow());
      final container = _container(store);
      expect(await container.read(smartEventSpacePinsProvider.future), isEmpty);
    });

    test('a pin made on the phone is listed here', () async {
      final store = _FakeStore()..rows.add(_phoneRow());
      final container = _container(store);
      final pins = await container.read(smartEventSpacePinsProvider.future);
      expect(pins.single.title, 'GM Rapid Games');
      expect(
        container.read(smartEventSpacePinnedProvider('2500-3200:rapid')),
        isTrue,
      );
    });

    test('a new pin goes first in My Space, above every other kind', () async {
      final store =
          _FakeStore()
            ..rows.add(_phoneRow())
            ..otherKindsTop = 40;
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);

      await container
          .read(smartEventSpacePinsProvider.notifier)
          .add(_request(formats: {'standard'}));

      final written = store.rows.last;
      expect(written['target_id'], '0-3200:standard');
      expect(written['sort_index'], 41);
      final pins = container.read(smartEventSpacePinsProvider).requireValue;
      expect(pins.map((pin) => pin.targetId), [
        '0-3200:standard',
        '2500-3200:rapid',
      ]);
    });

    test('pinning what is pinned already writes nothing', () async {
      final store = _FakeStore()..rows.add(_phoneRow());
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);
      await container
          .read(smartEventSpacePinsProvider.notifier)
          .add(_request(formats: {'rapid'}, min: 2500));
      expect(store.rows, hasLength(1));
      expect(store.rows.single['id'], 'phone-row');
    });

    test('removing takes only that pin', () async {
      final store = _FakeStore()..rows.add(_phoneRow());
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);
      final notifier = container.read(smartEventSpacePinsProvider.notifier);
      await notifier.add(_request(formats: {'blitz'}));
      await notifier.remove('2500-3200:rapid');
      expect(store.rows.map((row) => row['target_id']), ['0-3200:blitz']);
      expect(
        container
            .read(smartEventSpacePinsProvider)
            .requireValue
            .single
            .targetId,
        '0-3200:blitz',
      );
    });

    test('a failed write leaves the list as it was', () async {
      final store = _FakeStore()..rows.add(_phoneRow());
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);
      store.failWrites = true;
      final notifier = container.read(smartEventSpacePinsProvider.notifier);
      await expectLater(
        notifier.add(_request(formats: {'blitz'})),
        throwsStateError,
      );
      await expectLater(notifier.remove('2500-3200:rapid'), throwsStateError);
      expect(
        container
            .read(smartEventSpacePinsProvider)
            .requireValue
            .single
            .targetId,
        '2500-3200:rapid',
      );
    });

    test('an edit re-keys the pin and keeps what else its row holds', () async {
      final row = _phoneRow();
      (row['params'] as Map<String, dynamic>)['seed'] = 'my_space_v1';
      final store = _FakeStore()..rows.add(row);
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);

      final updated = _request(formats: {'rapid'}, min: 2700);
      await container
          .read(smartEventSpacePinsProvider.notifier)
          .rekey(previousKey: '2500-3200:rapid', updated: updated);

      final written = store.rows.single;
      expect(written['id'], 'phone-row');
      expect(written['target_id'], '2700-3200:rapid');
      expect(written['title'], 'Super GM Rapid Games');
      expect(written['sort_index'], 7);
      final params = written['params'] as Map<String, dynamic>;
      expect(params['seed'], 'my_space_v1');
      expect((params['request'] as Map)['minElo'], 2700);
    });

    test('an edit onto criteria already pinned collapses to one pin', () async {
      final store = _FakeStore()..rows.add(_phoneRow());
      final container = _container(store);
      await container.read(smartEventSpacePinsProvider.future);
      final notifier = container.read(smartEventSpacePinsProvider.notifier);
      await notifier.add(_request(formats: {'blitz'}));
      await notifier.rekey(
        previousKey: '2500-3200:rapid',
        updated: _request(formats: {'blitz'}),
      );
      expect(store.rows.map((row) => row['target_id']), ['0-3200:blitz']);
    });

    test('a change on another device is read again', () async {
      final store = _FakeStore();
      final container = _container(store);
      expect(await container.read(smartEventSpacePinsProvider.future), isEmpty);
      store.rows.add(_phoneRow());
      store.onChange!();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        container.read(smartEventSpacePinsProvider).requireValue.single.title,
        'GM Rapid Games',
      );
    });
  });

  group('kept smart events', () {
    FavoriteEvent star(SmartEventRequest request, {String? id}) {
      final at = DateTime.utc(2026, 12, 1);
      return FavoriteEvent(
        id: id ?? request.favoriteEventId,
        userId: 'user-1',
        eventId: id ?? request.favoriteEventId,
        eventName: request.displayName,
        metadata: request.toFavoriteMetadata(),
        createdAt: at,
        updatedAt: at,
      );
    }

    test('pins lead in My Space order, then stars with no pin', () {
      final rapid = SmartEventSpacePin.fromRow(_phoneRow())!;
      final classical = _request(formats: {'standard'});
      final blitz = _request(formats: {'blitz'});
      final kept = mergeKeptSmartEvents(
        pins: [rapid],
        favorites: [
          star(classical),
          star(rapid.request),
          star(blitz),
          FavoriteEvent(
            id: 'e',
            userId: 'user-1',
            eventId: 'broadcast-1',
            eventName: 'A tournament',
            metadata: const {},
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ],
      );
      expect(kept.map((entry) => entry.criteriaKey), [
        '2500-3200:rapid',
        '0-3200:standard',
        '0-3200:blitz',
      ]);
      expect(kept[0].pinned, isTrue);
      expect(kept[0].starred, isTrue);
      expect(kept[1].pinned, isFalse);
      expect(kept[1].starred, isTrue);
    });

    test('a pin with no star is kept, unstarred', () {
      final kept = mergeKeptSmartEvents(
        pins: [SmartEventSpacePin.fromRow(_phoneRow())!],
        favorites: const [],
      );
      expect(kept.single.pinned, isTrue);
      expect(kept.single.starred, isFalse);
    });

    test('legacy and current star rows of one criteria are one entry', () {
      final request = _request(formats: {'blitz'});
      final kept = mergeKeptSmartEvents(
        pins: const [],
        favorites: [
          star(request),
          star(request, id: 'smart_event:forYou:0-3200:blitz:tour-1,tour-2'),
        ],
      );
      expect(kept, hasLength(1));
    });
  });
}
