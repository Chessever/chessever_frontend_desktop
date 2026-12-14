import 'package:chessever/desktop/services/import_jobs/import_progress_copy.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';

/// What a source holds before anything is downloaded: real numbers from the
/// source's own profile, never a guess.
///
/// * Lichess, `GET lichess.org/api/user/{name}` (fetched when the account is
///   connected or its stats are refreshed): `count.all` is every game on the
///   account, `perfs.{classical,rapid,blitz,bullet,correspondence}.games` the
///   rated games per time control, `createdAt` the account's start. Lichess
///   reports no peak rating there.
/// * Chess.com, `GET api.chess.com/pub/player/{name}/stats` and
///   `/pub/player/{name}`: `chess_{daily,rapid,blitz,bullet}.record` win,
///   draw and loss per time class (their sum is the total; variants are not
///   included), `.best.rating` the peak per class, `joined` the start.
/// * ChessEver, `GET /api/player/{id}/stats` on Gamebase (through the proxy,
///   cached 5 min there): `totals.games` and W/D/L of every game in the
///   database for this player, and the most played openings.
///
/// Totals from Lichess and Chess.com are "about": the download can differ
/// (variants, filters, games the server cannot read). ChessEver's total is
/// the database's own count for the whole range.
class PlayerSourcePreview {
  const PlayerSourcePreview({
    this.games,
    this.estimate = true,
    this.sinceYear,
    this.byTimeControl = const [],
    this.peak,
    this.topOpenings = const [],
    this.wins,
    this.draws,
    this.losses,
  });

  final int? games;
  final bool estimate;
  final int? sinceYear;

  /// (label, games), most games first, only time controls with games.
  final List<(String, int)> byTimeControl;

  /// The best rating and its time control.
  final (int, String)? peak;

  /// (opening name, games), most played first.
  final List<(String, int)> topOpenings;
  final int? wins;
  final int? draws;
  final int? losses;

  bool get isEmpty => (games ?? 0) <= 0;
}

int? _int(Object? value) => value is num ? value.toInt() : null;

Map<String, Object?> _map(Object? raw) =>
    raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const {};

int? _yearFromMs(int? ms) =>
    ms == null || ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms).year;

/// The preview an account already carries from its profile fetch. Null when
/// it says nothing (a PGN, Combined, or a profile fetched by an older build).
PlayerSourcePreview? playerSourcePreviewFor(PlayerWorkspaceAccount account) {
  switch (account.source) {
    case PlayerWorkspaceSource.lichess:
      final raw = account.rawStats;
      final perfs = _map(raw['perfs']);
      final byTc = <(String, int)>[];
      for (final (key, label) in const [
        ('classical', 'Classical'),
        ('rapid', 'Rapid'),
        ('blitz', 'Blitz'),
        ('bullet', 'Bullet'),
        ('correspondence', 'Correspondence'),
      ]) {
        final games = _int(_map(perfs[key])['games']) ?? 0;
        if (games > 0) byTc.add((label, games));
      }
      byTc.sort((a, b) => b.$2.compareTo(a.$2));
      final total =
          _int(_map(raw['count'])['all']) ??
          (account.availableGameCount > 0 ? account.availableGameCount : null);
      if ((total ?? 0) <= 0 && byTc.isEmpty) return null;
      return PlayerSourcePreview(
        games: total,
        sinceYear: _yearFromMs(_int(raw['createdAt'])),
        byTimeControl: byTc,
      );
    case PlayerWorkspaceSource.chesscom:
      final raw = account.rawStats;
      final byTc = <(String, int)>[];
      (int, String)? peak;
      var wins = 0, draws = 0, losses = 0;
      for (final (key, label) in const [
        ('chess_daily', 'Daily'),
        ('chess_rapid', 'Rapid'),
        ('chess_blitz', 'Blitz'),
        ('chess_bullet', 'Bullet'),
      ]) {
        final bucket = _map(raw[key]);
        final record = _map(bucket['record']);
        final w = _int(record['win']) ?? 0;
        final d = _int(record['draw']) ?? 0;
        final l = _int(record['loss']) ?? 0;
        wins += w;
        draws += d;
        losses += l;
        if (w + d + l > 0) byTc.add((label, w + d + l));
        final best = _int(_map(bucket['best'])['rating']);
        if (best != null && (peak == null || best > peak.$1)) {
          peak = (best, label);
        }
      }
      byTc.sort((a, b) => b.$2.compareTo(a.$2));
      final total = wins + draws + losses;
      if (total <= 0) return null;
      final joined = _int(raw['joined']);
      return PlayerSourcePreview(
        games: total,
        sinceYear: joined == null ? null : _yearFromMs(joined * 1000),
        byTimeControl: byTc,
        peak: peak,
        wins: wins,
        draws: draws,
        losses: losses,
      );
    case PlayerWorkspaceSource.chessever:
    case PlayerWorkspaceSource.manual:
    case PlayerWorkspaceSource.combined:
      return null;
  }
}

/// A Gamebase `/api/player/{id}/stats` body as a preview.
PlayerSourcePreview? playerSourcePreviewFromGamebaseStats(Object? body) {
  final data = _map(_map(body)['data']);
  final totals = _map(data['totals']);
  final games = _int(totals['games']);
  if (games == null || games <= 0) return null;
  final openings = <(String, int)>[];
  final rawOpenings = _map(data['openings'])['all'];
  if (rawOpenings is List) {
    for (final entry in rawOpenings) {
      final opening = _map(entry);
      final name = (opening['openingName'] as String?)?.trim();
      final eco = (opening['eco'] as String?)?.trim();
      final count = _int(opening['games']) ?? 0;
      final label =
          name != null && name.isNotEmpty ? name : (eco ?? '').trim();
      if (label.isEmpty || count <= 0) continue;
      openings.add((label, count));
    }
  }
  openings.sort((a, b) => b.$2.compareTo(a.$2));
  return PlayerSourcePreview(
    games: games,
    estimate: false,
    topOpenings: openings.take(3).toList(),
    wins: _int(totals['wins']),
    draws: _int(totals['draws']),
    losses: _int(totals['losses']),
  );
}

/// "About 1,842 games available · since 2009", "912 games available".
String? playerSourcePreviewHeadline(PlayerSourcePreview preview) {
  final games = preview.games;
  if (games == null || games <= 0) return null;
  final noun = games == 1 ? 'game' : 'games';
  final count = importCount(games);
  final head =
      preview.estimate
          ? 'About $count $noun available'
          : '$count $noun available';
  final since = preview.sinceYear;
  return since == null ? head : '$head · since $since';
}

/// "Blitz 1,041 · Rapid 389 · Classical 412", the three largest.
String? playerSourcePreviewBreakdown(PlayerSourcePreview preview) {
  if (preview.byTimeControl.length < 2) return null;
  return preview.byTimeControl
      .take(3)
      .map((entry) => '${entry.$1} ${importCount(entry.$2)}')
      .join(' · ');
}

/// "Peak 2851 in blitz".
String? playerSourcePreviewPeak(PlayerSourcePreview preview) {
  final peak = preview.peak;
  if (peak == null) return null;
  return 'Peak ${peak.$1} in ${peak.$2.toLowerCase()}';
}

/// "Most played: Sicilian Defense 212 · Ruy Lopez 180".
String? playerSourcePreviewOpenings(PlayerSourcePreview preview) {
  if (preview.topOpenings.isEmpty) return null;
  return 'Most played: ${preview.topOpenings.take(2).map((o) => '${o.$1} ${importCount(o.$2)}').join(' · ')}';
}
