const _onlinePlatforms = <String>[
  'lichess',
  'chess.com',
  'chesscom',
  'chess24',
  'playchess',
  'fics',
  'internet chess club',
  'chessclub.com',
  'tornelo',
  'online',
  'titled tuesday',
  'freestyle friday',
];

/// Pages that cover an event. Both sites cover over-the-board events too, so
/// the address of one says nothing about where the game was played.
final _eventCoverageUrl = RegExp(
  r'https?://(?:www\.)?(?:lichess\.org/broadcast|chess\.com/events)/\S*',
);

/// Whether a game's PGN headers say it was played online.
///
/// ChessEver's own location of the event decides when there is one.
/// [context] is anything else that names a platform, such as the file.
bool pgnPlayedOnline(
  Map<String, dynamic> headers, {
  Iterable<String> context = const [],
}) {
  String header(String key) => headers[key]?.toString().toLowerCase() ?? '';
  bool named(String text) => _onlinePlatforms.any(text.contains);

  final location = header('ChessEverLocation').trim();
  if (location.isNotEmpty) return named(location);
  return named(
    [
      header('Site').replaceAll(_eventCoverageUrl, ''),
      header('Event'),
      header('BroadcastName'),
      header('Source'),
      header('SourceGameUrl').replaceAll(_eventCoverageUrl, ''),
      header('ChessEverSource'),
      header('WhiteTeam'),
      header('BlackTeam'),
      for (final text in context) text.toLowerCase(),
    ].join(' '),
  );
}
