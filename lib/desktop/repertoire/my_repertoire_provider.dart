// Ported from the phone app's `screens/my_space/providers/my_repertoire_provider.dart`
// (chessever-frontend stable), with desktop import paths. The saved-openings
// storage keys and JSON shape stay identical to the phone's; account sync
// (`repertoire_sync.dart`) carries them between the apps.
import 'dart:convert';

import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_hooks.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/repository/supabase/supabase.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// How many entries Repertoire saves without a paid subscription, openings
/// and positions together. A watched ad opens Games, never more room, and
/// nothing saved past the limit is removed.
const freeRepertoireEntries = 4;

/// Whether a free reader with [openings] and [positions] saved has no room
/// for another entry.
bool repertoireFull({required int openings, required int positions}) =>
    openings + positions >= freeRepertoireEntries;

/// The free plan's room for more entries: negative when a reader whose
/// Premium ended holds more than it keeps.
int repertoireRoom({required int openings, required int positions}) =>
    freeRepertoireEntries - openings - positions;

/// Whether one more entry fits beside [adding] others and [removing] removals
/// not saved yet. A null [room] is Premium.
bool repertoireFits(int? room, {required int adding, required int removing}) =>
    room == null || room + removing - adding > 0;

enum RepertoireSave { saved, duplicate, limit, unavailable }

/// What one [MyRepertoireNotifier.applyEdits] did. [limited] are adds left
/// out because a free reader's slots ran out, [unavailable] adds that name
/// no ECO code; neither was saved. [failed]: the write failed and nothing
/// changed.
class RepertoireOpeningsEdit {
  const RepertoireOpeningsEdit({
    this.added = const [],
    this.removed = const [],
    this.duplicates = 0,
    this.limited = const [],
    this.unavailable = const [],
    this.failed = false,
  });

  final List<RepertoireOpening> added;
  final List<RepertoireOpening> removed;
  final int duplicates;
  final List<OpeningSearchSelection> limited;
  final List<OpeningSearchSelection> unavailable;
  final bool failed;
}

class RepertoireOpening {
  RepertoireOpening(OpeningSearchSelection selection)
    : selection = OpeningSearchSelection(
        filter: selection.filter,
        hierarchyLabel: selection.hierarchyLabel,
        movePath: List.unmodifiable(selection.movePath),
        isAggregate: selection.isAggregate,
      );

  final OpeningSearchSelection selection;

  // Named lines sharing an ECO are distinct picks, even though their feeds
  // overlap. Aggregate choices are identified by the underlying filter.
  String get id => jsonEncode([
    selection.filter.code,
    if (!selection.isAggregate) ...[
      selection.hierarchyLabel,
      selection.movePath,
    ],
  ]);

  // A family is its codes even on a row saved without the aggregate flag.
  bool get _isCodes => selection.isAggregate || selection.filter.isFamily;

  /// What this one opening matches games by: a named line whose moves all
  /// replay is the position it ends on, a whole code or family (and a line
  /// that does not replay) is its ECO codes.
  late final RepertoireMatch match = repertoireOpeningMatch(
    ecoCodes: selection.filter.exactEcoCodes,
    moves: selection.movePath,
    aggregate: _isCodes,
  );

  /// The position a named line ends on, as a FEN: what its older games are
  /// asked by. Null for an opening matched by ECO code.
  late final String? positionFen =
      _isCodes ? null : repertoireLineEnd(selection.movePath)?.fen;

  Map<String, Object?> toJson() => {
    'eco': selection.filter.code,
    'label': selection.hierarchyLabel,
    'moves': selection.movePath,
    'aggregate': selection.isAggregate,
  };

  static RepertoireOpening? fromJson(Object? raw) {
    if (raw is! Map || raw['eco'] is! String || raw['label'] is! String) {
      return null;
    }
    final code = (raw['eco'] as String).trim();
    final label = (raw['label'] as String).trim();
    if (code.isEmpty || label.isEmpty) return null;
    return RepertoireOpening(
      OpeningSearchSelection(
        filter: GameEcoFilter.forCode(code),
        hierarchyLabel: label,
        movePath: switch (raw['moves']) {
          final List moves => moves.whereType<String>().toList(),
          _ => const [],
        },
        isAggregate: raw['aggregate'] == true,
      ),
    );
  }
}

enum RepertoireStarChoice { off, quiet, notify }

/// The push subscription receives the feed's exact union -- the saved
/// openings' ECO codes, the saved positions' keys, and the named lines'
/// codes for games the index cannot answer for -- never its sort or the
/// floating Live First preference. A null [match] is alerts off; a match
/// of nothing is too. [filter] carries only the pace and rating band.
/// Ported from the phone (`repertoireAlertParameters`), which sends the same
/// seven parameters to the same function.
Map<String, dynamic> repertoireAlertParameters(
  RepertoireMatch? match,
  GameFilter? filter,
) {
  final keys = match?.positionKeys ?? const <String>[];
  final codes = match?.ecoCodes ?? const <String>[];
  final unindexed = match?.unindexedEcoCodes ?? const <String>[];
  return {
    'p_on': keys.isNotEmpty || codes.isNotEmpty || unindexed.isNotEmpty,
    'p_eco_codes': codes,
    'p_pace': filter?.timeControl.name ?? GameTimeControlFilter.all.name,
    'p_min_rating': filter?.minRating ?? GameFilter.defaultMinRating,
    'p_max_rating': filter?.maxRating ?? GameFilter.absoluteMaxRating,
    'p_position_keys': keys,
    'p_unindexed_eco_codes': unindexed,
  };
}

/// Writes one repertoire subscription: the union [match] (null when the
/// star is off or just quiet) with the feed filters' pace and band. Used
/// only where the subscription does not follow synced rows
/// ([RepertoireLocalChanges.alertsFollowSync]).
typedef RepertoireAlertWriter =
    Future<void> Function(
      String account,
      RepertoireMatch? match,
      GameFilter? filter,
    );

final repertoireAlertWriterProvider = Provider<RepertoireAlertWriter>((ref) {
  return (account, match, filter) async {
    final supabase = ref.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    if (user == null || user.isAnonymous || user.id != account) {
      throw StateError('Repertoire account changed');
    }
    try {
      await supabase.rpc(
        'set_repertoire_alerts',
        params: repertoireAlertParameters(match, filter),
      );
    } on PostgrestException catch (error) {
      // Older servers have no subscription to clear. Never report a new
      // subscription as saved when the server cannot accept it.
      if (error.code != 'PGRST202' || match != null) rethrow;
    }
  };
});

/// Whether this server takes Repertoire alerts. Only a true answer is
/// cached for the session: a false from before the server gained the
/// function must not hide Notify me until the app restarts.
final repertoireAlertsAvailableProvider = StateProvider<bool?>((ref) => null);

/// Asks the server whether it takes `set_repertoire_alerts`. Null when the
/// answer is unknown (offline, an unexpected error).
typedef RepertoireAlertProbe = Future<bool?> Function(String account);

/// Read-only: asks `repertoire_alerts_supported` and writes nothing, as the
/// phone does. Sending alerts-off as a probe could cancel a subscription
/// another device had set up.
final repertoireAlertProbeProvider = Provider<RepertoireAlertProbe>((ref) {
  return (account) async {
    try {
      final supabase = ref.read(supabaseProvider);
      final user = supabase.auth.currentUser;
      if (user == null || user.isAnonymous || user.id != account) return null;
      await supabase.rpc('repertoire_alerts_supported');
      return true;
    } on PostgrestException catch (error) {
      return error.code == 'PGRST202' ? false : null;
    } catch (_) {
      return null;
    }
  };
});

class RepertoireState {
  RepertoireState({
    List<RepertoireOpening> openings = const [],
    GameFilter? filters,
    this.star = RepertoireStarChoice.off,
  }) : openings = List.unmodifiable(openings),
       filters = GameFilter().copyWith(
         eco: GameEcoFilter.all,
         timeControl: filters?.timeControl,
         minRating: filters?.minRating,
         maxRating: filters?.maxRating,
         sorts: filters?.sorts,
       );

  final List<RepertoireOpening> openings;
  final GameFilter filters;
  final RepertoireStarChoice star;

  // No combined games filter here: desktop GameEcoFilter holds one code.
  // The feed and the alerts read the RepertoireMatch union instead.

  String encode() => jsonEncode({
    'openings': openings.map((opening) => opening.toJson()).toList(),
    'star': star.name,
    'filters': {
      'timeControl': filters.timeControl.name,
      'minRating': filters.minRating,
      'maxRating': filters.maxRating,
      'sorts': [
        for (final sort in filters.sorts)
          {'field': sort.field.name, 'direction': sort.direction.name},
      ],
    },
  });

  factory RepertoireState.decode(String? raw) {
    if (raw == null) return RepertoireState();
    try {
      final doc = jsonDecode(raw);
      if (doc is! Map) return RepertoireState();
      final data = doc['filters'];
      final filter =
          data is Map
              ? GameFilter(
                timeControl: _enumValue(
                  GameTimeControlFilter.values,
                  data['timeControl'],
                ),
                sorts: _decodeSorts(data['sorts']),
                minRating:
                    (data['minRating'] as int?) ?? GameFilter.defaultMinRating,
                maxRating:
                    (data['maxRating'] as int?) ?? GameFilter.absoluteMaxRating,
              )
              : null;
      final seen = <String>{};
      final items = doc['openings'];
      return RepertoireState(
        openings:
            items is List
                ? [
                  for (final item in items)
                    if (RepertoireOpening.fromJson(item) case final opening?)
                      if (seen.add(opening.id)) opening,
                ]
                : const [],
        filters: filter,
        star: _enumValue(RepertoireStarChoice.values, doc['star']),
      );
    } on FormatException {
      return RepertoireState();
    } on TypeError {
      return RepertoireState();
    }
  }

  static List<GameSortCriterion> _decodeSorts(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final sort in raw.whereType<Map>())
        for (final field in GamebaseSortField.values)
          if (sort['field'] == field.name)
            GameSortCriterion(
              field: field,
              direction:
                  sort['direction'] == 'asc'
                      ? GamebaseSortDirection.asc
                      : GamebaseSortDirection.desc,
            ),
    ];
  }

  static T _enumValue<T extends Enum>(List<T> values, Object? name) =>
      values.where((value) => value.name == name).firstOrNull ?? values.first;
}

/// What a whole repertoire matches games by: every opening and every
/// position together, each as [RepertoireOpening.match] and
/// [RepertoirePosition.match] read it. Order does not matter, and entries
/// that reach one position share one key.
RepertoireMatch repertoireMatchOf({
  Iterable<RepertoireOpening> openings = const [],
  Iterable<RepertoirePosition> positions = const [],
}) => RepertoireMatch.union([
  for (final opening in openings) opening.match,
  for (final position in positions) position.match,
]);

/// The match of everything [account] saved, for the feed of the whole
/// repertoire. Empty when nothing is saved; a repertoire of positions alone
/// has one. One entry's feed takes that entry's own `match`.
final repertoireMatchProvider = Provider.family<RepertoireMatch, String?>(
  (ref, account) => repertoireMatchOf(
    openings: ref.watch(
      myRepertoireProvider(account).select((state) => state.openings),
    ),
    positions: ref.watch(repertoirePositionsProvider(account)),
  ),
);

/// The reader's saved openings, star and feed filters, per scope (an account
/// id; null is signed out). The device keeps them under the phone's own
/// keys and JSON; a full account also syncs them ([RepertoireLocalChanges]).
final myRepertoireProvider =
    NotifierProvider.family<MyRepertoireNotifier, RepertoireState, String?>(
      MyRepertoireNotifier.new,
    );

class MyRepertoireNotifier extends FamilyNotifier<RepertoireState, String?> {
  bool _writing = false;

  String get _storageKey => repertoireOpeningsStorageKey(arg);
  SharedPreferences? get _prefs =>
      SharedPreferencesService.instance.prefsOrNull;
  RepertoireLocalChanges get _sync =>
      ref.read(repertoireLocalChangesProvider(arg));

  @override
  RepertoireState build(String? arg) =>
      RepertoireState.decode(_prefs?.getString(_storageKey));

  Future<RepertoireSave> save(
    OpeningSearchSelection selection, {
    required bool premium,
    String? replaceId,
    GameFilter? firstFilters,
  }) async {
    if (selection.filter.code == null) return RepertoireSave.unavailable;
    final opening = RepertoireOpening(selection);
    final items = state.openings.toList();
    final replaceIndex = items.indexWhere((item) => item.id == replaceId);
    if (replaceId != null && replaceIndex < 0) {
      return RepertoireSave.unavailable;
    }
    if (items.asMap().entries.any(
      (entry) => entry.key != replaceIndex && entry.value.id == opening.id,
    )) {
      return RepertoireSave.duplicate;
    }
    if (replaceIndex >= 0) {
      items[replaceIndex] = opening;
    } else {
      if (!premium &&
          repertoireFull(
            openings: items.length,
            positions: ref.read(repertoirePositionsProvider(arg)).length,
          )) {
        return RepertoireSave.limit;
      }
      items.add(opening);
    }
    final firstSave = state.openings.isEmpty;
    final next = RepertoireState(
      openings: items,
      star: state.star,
      filters: firstSave ? firstFilters ?? state.filters : state.filters,
    );
    final starBefore = state.star;
    if (!await _write(next)) return RepertoireSave.unavailable;
    _sync.openingSaved(
      opening,
      replacedId: replaceIndex >= 0 ? replaceId : null,
    );
    if (firstSave && firstFilters != null) _sync.filtersChanged(state);
    if (state.star != starBefore) _sync.starChanged(state.star);
    return RepertoireSave.saved;
  }

  /// Removes [removeIds] and adds [add] in one write, in their order, so a
  /// picker session costs one device write and one sync push however many
  /// openings it touched. Removals land first and free their slots; a free
  /// reader's adds stop at the limit and the rest are returned in
  /// [RepertoireOpeningsEdit.limited]. With [whole] a batch that does not fit
  /// saves nothing at all, so a multi-add never stops half-way. When the
  /// write fails nothing changes ([RepertoireOpeningsEdit.failed]).
  /// [undoesAdds]: [removeIds] are adds the reader took back
  /// ([RepertoireLocalChanges.openingRemoved]).
  Future<RepertoireOpeningsEdit> applyEdits({
    List<OpeningSearchSelection> add = const [],
    Set<String> removeIds = const {},
    required bool premium,
    bool whole = false,
    bool undoesAdds = false,
  }) async {
    final removed = [
      for (final item in state.openings)
        if (removeIds.contains(item.id)) item,
    ];
    final items = [
      for (final item in state.openings)
        if (!removeIds.contains(item.id)) item,
    ];
    final ids = {for (final item in items) item.id};
    final positions = ref.read(repertoirePositionsProvider(arg)).length;
    final added = <RepertoireOpening>[];
    final limited = <OpeningSearchSelection>[];
    final unavailable = <OpeningSearchSelection>[];
    var duplicates = 0;
    for (final selection in add) {
      if (selection.filter.code == null) {
        unavailable.add(selection);
        continue;
      }
      final opening = RepertoireOpening(selection);
      if (ids.contains(opening.id)) {
        duplicates++;
        continue;
      }
      if (limited.isNotEmpty ||
          (!premium &&
              repertoireFull(openings: items.length, positions: positions))) {
        limited.add(selection);
        continue;
      }
      ids.add(opening.id);
      items.add(opening);
      added.add(opening);
    }
    if (added.isEmpty && removed.isEmpty || whole && limited.isNotEmpty) {
      return RepertoireOpeningsEdit(
        duplicates: duplicates,
        limited: limited,
        unavailable: unavailable,
      );
    }
    final starBefore = state.star;
    final saved = await _write(
      RepertoireState(
        openings: items,
        star: state.star,
        filters: state.filters,
      ),
    );
    if (!saved) {
      return RepertoireOpeningsEdit(
        duplicates: duplicates,
        limited: limited,
        unavailable: unavailable,
        failed: true,
      );
    }
    for (final opening in removed) {
      _sync.openingRemoved(opening, undoesAdd: undoesAdds);
    }
    for (final opening in added) {
      _sync.openingSaved(opening);
    }
    if (state.star != starBefore) _sync.starChanged(state.star);
    return RepertoireOpeningsEdit(
      added: added,
      removed: removed,
      duplicates: duplicates,
      limited: limited,
      unavailable: unavailable,
    );
  }

  Future<bool> remove(String id) async {
    final removed = state.openings.where((item) => item.id == id).firstOrNull;
    final starBefore = state.star;
    final saved = await _write(
      RepertoireState(
        openings: state.openings.where((item) => item.id != id).toList(),
        filters: state.filters,
        star: state.star,
      ),
    );
    if (saved && removed != null) {
      _sync.openingRemoved(removed);
      // The last entry took the star with it ([_write]).
      if (state.star != starBefore) _sync.starChanged(state.star);
    }
    return saved;
  }

  Future<bool> setFilters(GameFilter filter) async {
    final saved = await _write(
      RepertoireState(
        openings: state.openings,
        filters: filter,
        star: state.star,
      ),
    );
    if (saved) _sync.filtersChanged(state);
    return saved;
  }

  /// A repertoire with something in it can be starred: openings, positions,
  /// or both, as on the phone. Only an account can star (the subscription is
  /// the account's).
  Future<bool> setStar(RepertoireStarChoice choice) async {
    if (arg == null ||
        (choice != RepertoireStarChoice.off &&
            state.openings.isEmpty &&
            ref.read(repertoirePositionsProvider(arg)).isEmpty)) {
      return false;
    }
    final saved = await _write(
      RepertoireState(
        openings: state.openings,
        filters: state.filters,
        star: choice,
      ),
    );
    if (saved) _sync.starChanged(state.star);
    return saved;
  }

  /// Lands what account sync pulled: the device's lists and the screen
  /// change, nothing is recorded as a local edit and no subscription is
  /// written (the server derives it from the synced rows).
  Future<void> applySynced(RepertoireState next) async {
    final prefs = _prefs;
    if (prefs != null) {
      try {
        await prefs.setString(_storageKey, next.encode());
      } catch (_) {
        // The screen still shows the synced lists; the next pull rewrites
        // the device's copy.
      }
    }
    state = next;
  }

  Future<bool> _write(RepertoireState next) async {
    final prefs = _prefs;
    if (prefs == null || _writing) return false;
    _writing = true;
    final previous = state;
    final positions = ref.read(repertoirePositionsProvider(arg));
    // A repertoire with nothing saved in it cannot stay starred: the star
    // comes off with the last entry, as it did when openings were all
    // there was.
    final effective =
        next.openings.isEmpty &&
                positions.isEmpty &&
                next.star != RepertoireStarChoice.off
            ? RepertoireState(
              openings: next.openings,
              filters: next.filters,
              star: RepertoireStarChoice.off,
            )
            : next;
    RepertoireMatch? unionOf(RepertoireState value) =>
        value.star == RepertoireStarChoice.notify
            ? repertoireMatchOf(openings: value.openings, positions: positions)
            : null;
    final beforeMatch = unionOf(previous);
    final afterMatch = unionOf(effective);
    final beforeFilter =
        previous.star == RepertoireStarChoice.notify ? previous.filters : null;
    final afterFilter =
        effective.star == RepertoireStarChoice.notify
            ? effective.filters
            : null;
    // A synced account's subscription is derived by the server from its
    // rows (contract §5); only an account without sync writes it here.
    final updateAlerts =
        !_sync.alertsFollowSync &&
        (beforeMatch != afterMatch ||
            beforeFilter?.timeControl != afterFilter?.timeControl ||
            beforeFilter?.minRating != afterFilter?.minRating ||
            beforeFilter?.maxRating != afterFilter?.maxRating);
    var savedLocally = false;
    try {
      savedLocally = await prefs.setString(_storageKey, effective.encode());
      if (!savedLocally) return false;
      if (updateAlerts) {
        final account = arg;
        if (account == null) throw StateError('No repertoire account');
        await ref.read(repertoireAlertWriterProvider)(
          account,
          afterMatch,
          afterFilter,
        );
      }
      state = effective;
      return true;
    } catch (_) {
      if (savedLocally) {
        try {
          await prefs.setString(_storageKey, previous.encode());
        } catch (_) {
          // Keep the previous visible state rather than claiming the alert
          // change succeeded.
        }
      }
      return false;
    } finally {
      _writing = false;
    }
  }
}

/// The device key of a scope's openings, star and filters (the phone's).
String repertoireOpeningsStorageKey(String? scope) =>
    'my_repertoire_v1:${scope ?? ''}';
