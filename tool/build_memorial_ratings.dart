// Builds assets/data/memorial-player-ratings.json, the rating graphs of the
// Memorial players, from the phone repo's reviewed Memorial history:
//
//   dart run tool/build_memorial_ratings.dart [../chessever-frontend]
//
// The phone's file keeps one row a list (4.7 MB). This one keeps only the
// lists where a rating changed, which a browser downloads in about 150 KB:
//
//   {"<routeId>": {"end": 202010, "classical": [[198701, 2405], ...]}}
//
// A run lasts until the next one, the last until "end"; null is a gap.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

void main(List<String> arguments) {
  final phone = arguments.isEmpty ? '../chessever-frontend' : arguments.first;
  Map<String, dynamic> read(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final peaks = {
    for (final player
        in read('assets/data/memorial-player-catalog.json')['players'] as List)
      player['routeId']: player['ratingClassical'],
  };
  final lines = <String>[];
  for (final profile
      in (read('$phone/assets/data/memorial-player-history.json')['profiles']
              as List)
          .cast<Map<String, dynamic>>()) {
    final rows =
        (profile['history'] as List).cast<List<dynamic>>()
          ..sort((a, b) => (a[0] as int).compareTo(b[0] as int));
    if (rows.isEmpty) continue;
    final player = <String, Object>{'end': rows.last[0] as int};
    for (final (index, type) in const ['classical', 'rapid', 'blitz'].indexed) {
      final runs = <List<int?>>[];
      for (final row in rows) {
        final value = index + 1 < row.length ? row[index + 1] as int? : null;
        final rating = (value ?? 0) > 0 ? value : null;
        if (runs.isEmpty ? rating == null : runs.last[1] == rating) continue;
        runs.add([row[0] as int, rating]);
      }
      if (runs.isNotEmpty) player[type] = runs;
    }
    // The catalog has corrected this peak since, so the old graph is wrong.
    final peak = ((player['classical'] as List<List<int?>>?) ?? const [])
        .map((run) => run[1] ?? 0)
        .fold(0, math.max);
    if (peak != (peaks[profile['routeId']] ?? 0)) {
      stdout.writeln('Left out ${profile['routeId']}');
      continue;
    }
    lines.add('${jsonEncode(profile['routeId'])}:${jsonEncode(player)}');
  }
  // One player a line, so a change to one shows as one line.
  File(
    'assets/data/memorial-player-ratings.json',
  ).writeAsStringSync('{\n${lines.join(',\n')}\n}\n');
  stdout.writeln('${lines.length} players');
}
