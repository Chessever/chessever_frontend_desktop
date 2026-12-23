import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_workspace_models.dart';

/// The pages of one player in Prepare.
enum PrepareTab {
  overview('overview'),
  accounts('accounts'),
  games('games'),
  buildTree('build-tree');

  const PrepareTab(this.slug);
  final String slug;

  static PrepareTab? ofSlug(String? slug) =>
      values.where((tab) => tab.slug == slug).firstOrNull;
}

/// A relative date window applied to the whole Overview, resolved against the
/// player's most recent game so it stays meaningful for historical players.
enum PlayerStatsWindow {
  all('all'),
  year('1y'),
  sixMonths('6m'),
  ninetyDays('90d'),
  thirtyDays('30d');

  const PlayerStatsWindow(this.slug);
  final String slug;

  static PlayerStatsWindow ofSlug(String? slug) =>
      values.where((window) => window.slug == slug).firstOrNull ?? all;
}

/// Time controls an address may name. Anything else a PGN carries stays out.
const _timeControls = {'classical', 'rapid', 'blitz', 'bullet', 'ultrabullet'};

/// What a Prepare tab shows of its player. [tab] is null until the reader
/// picks one: the page then opens on what their membership allows.
@immutable
class PrepareView {
  const PrepareView({
    required this.playerId,
    this.tab,
    this.source,
    this.window = PlayerStatsWindow.all,
    this.timeControl,
  });

  final String playerId;
  final PrepareTab? tab;

  /// A key from [prepareSourceKeys], or null for the page's own default.
  final String? source;
  final PlayerStatsWindow window;

  /// Null = all time controls.
  final String? timeControl;

  PrepareView withTab(PrepareTab? tab) => PrepareView(
    playerId: playerId,
    tab: tab,
    source: source,
    window: window,
    timeControl: timeControl,
  );

  /// Another source has its own time controls, so that filter starts over.
  PrepareView withSource(String? source) => PrepareView(
    playerId: playerId,
    tab: tab,
    source: source,
    window: window,
    timeControl: source == this.source ? timeControl : null,
  );

  PrepareView withFilters({
    required PlayerStatsWindow window,
    required String? timeControl,
  }) => PrepareView(
    playerId: playerId,
    tab: tab,
    source: source,
    window: window,
    timeControl: timeControl,
  );

  @override
  bool operator ==(Object other) =>
      other is PrepareView &&
      other.playerId == playerId &&
      other.tab == tab &&
      other.source == source &&
      other.window == window &&
      other.timeControl == timeControl;

  @override
  int get hashCode => Object.hash(playerId, tab, source, window, timeControl);
}

/// The view of each tab showing a Prepare player, keyed by desktop tab id.
final prepareViewByTabIdProvider = StateProvider<Map<String, PrepareView>>(
  (_) => const {},
);

/// Changes what tab [tabId] shows of [playerId]. A view left by another
/// player in the same tab is dropped, never carried over.
void updatePrepareView(
  StateController<Map<String, PrepareView>> views,
  String tabId,
  String playerId,
  PrepareView Function(PrepareView view) change,
) {
  final current = views.state[tabId];
  final next = change(
    current?.playerId == playerId ? current! : PrepareView(playerId: playerId),
  );
  if (next == current) return;
  views.state = {...views.state, tabId: next};
}

/// Address keys of a player's sources and the local database behind each.
///
/// A key names only the platform (`lichess`, `lichess-2`, `pgn`): the
/// username someone attached to a player and the name of a file they imported
/// are private, and so is the database path.
Map<String, String?> prepareSourceKeys(PlayerWorkspacePlayer player) {
  final keys = <String, String?>{'all': player.combinedPgnPath};
  final seen = <PlayerWorkspaceSource, int>{};
  for (final account in player.allAccounts) {
    final base = switch (account.source) {
      PlayerWorkspaceSource.chessever => 'chessever',
      PlayerWorkspaceSource.lichess => 'lichess',
      PlayerWorkspaceSource.chesscom => 'chesscom',
      PlayerWorkspaceSource.manual => 'pgn',
      PlayerWorkspaceSource.combined => null,
    };
    if (base == null) continue;
    final count = seen.update(account.source, (n) => n + 1, ifAbsent: () => 1);
    keys[count == 1 ? base : '$base-$count'] = account.pgnPath;
  }
  return keys;
}

String? prepareSourceKeyForPath(PlayerWorkspacePlayer player, String path) =>
    prepareSourceKeys(
      player,
    ).entries.where((entry) => entry.value == path).firstOrNull?.key;

final _fideId = RegExp(r'^[1-9]\d{0,11}$');

/// The public identity of a saved player, or null for a private workspace.
///
/// The name is ChessEver's own. The profile's display name is the owner's to
/// change ("Round 5, plays the French"), so it is never used here.
({String fideId, String? name})? preparePublicPlayer(
  PlayerWorkspacePlayer player,
) {
  final fideId = player.fideId?.trim() ?? '';
  if (!_fideId.hasMatch(fideId)) return null;
  final account = player.account(PlayerWorkspaceSource.chessever);
  final name = [
    account?.username,
    account?.displayName,
  ].map((value) => value?.trim() ?? '').where((value) => value.isNotEmpty);
  return (fideId: fideId, name: name.firstOrNull);
}

/// The name part of a player address: `Carlsen, Magnus` -> `magnus-carlsen`.
String playerAddressSlug(String name) {
  var display = name.trim();
  if (display.contains(',')) {
    final parts = display.split(',');
    display =
        '${parts.sublist(1).join(',').trim()} ${parts.first.trim()}'.trim();
  }
  var slug = display.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  slug = slug.replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.length > 120) slug = slug.substring(0, 120);
  return slug.isEmpty ? 'player' : slug;
}

/// A private workspace's address. It says nothing about the player: it
/// reopens the one last open in this browser, and the list for anyone else.
const _savedPath = 'saved';

/// `/players/<fideId>-<name>`, with `tab`, `source`, `range` and `tc` when
/// they differ from the defaults. `/players/<fideId>` without a name is the
/// phone's link to the public profile, so the name is never left out.
Uri prepareUri(PlayerWorkspacePlayer player, PrepareView? view) {
  final public = preparePublicPlayer(player);
  final shown = view?.playerId == player.id ? view : null;
  final tab = shown?.tab;
  final overview = tab == null || tab == PrepareTab.overview;
  final source = shown?.source;
  final query = <String, String>{
    if (!overview) 'tab': tab.slug,
    if (source != null && (overview || tab == PrepareTab.games))
      'source': source,
    if (overview && shown != null && shown.window != PlayerStatsWindow.all)
      'range': shown.window.slug,
    if (overview && _timeControls.contains(shown?.timeControl))
      'tc': shown!.timeControl!,
  };
  return Uri(
    path:
        public == null
            ? '/players/$_savedPath'
            : '/players/${public.fideId}-${playerAddressSlug(public.name ?? '')}',
    queryParameters: query.isEmpty ? null : query,
  );
}

/// Whether [uri] is the player list or one of its players. These addresses
/// always state what is shown, so an arrival never pins a stale one.
bool isPreparePath(Uri uri) => uri.pathSegments.firstOrNull == 'players';

typedef PrepareLocation =
    ({
      /// Null for [_savedPath].
      String? fideId,
      String slug,
      PrepareTab? tab,
      String? source,
      PlayerStatsWindow window,
      String? timeControl,
    });

final _playerSegment = RegExp(r'^([1-9]\d{0,11})-([a-z0-9-]{1,120})$');
final _sourceKey = RegExp(
  r'^(?:all|(?:chessever|lichess|chesscom|pgn)(?:-\d{1,2})?)$',
);

/// Reads what [prepareUri] writes. Each key is validated on its own; a bad
/// value is dropped without voiding the rest.
PrepareLocation? parsePrepareLocation(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length != 2 || segments.first != 'players') return null;
  final match = _playerSegment.firstMatch(segments[1]);
  if (match == null && segments[1] != _savedPath) return null;
  final query = uri.queryParameters;
  final source = query['source'];
  final timeControl = query['tc'];
  return (
    fideId: match?.group(1),
    slug: match?.group(2) ?? '',
    tab: PrepareTab.ofSlug(query['tab']),
    source: source != null && _sourceKey.hasMatch(source) ? source : null,
    window: PlayerStatsWindow.ofSlug(query['range']),
    timeControl: _timeControls.contains(timeControl) ? timeControl : null,
  );
}
