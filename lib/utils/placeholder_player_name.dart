/// Whether [name] stands for a player not known yet ("TBD", "BYE", "?",
/// "Winner of QF1", an empty name) rather than a person. Such a name is
/// never looked up in `chess_players`: it matches nobody, and a query for
/// it only costs a request (a bracket's pending slots asked for "%TBD%").
bool isPlaceholderPlayerName(String? name) {
  final normalized =
      (name ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9?]+'), ' ').trim();
  return normalized.isEmpty ||
      RegExp(r'^\?+$').hasMatch(normalized) ||
      normalized == 'tbd' ||
      normalized == 'tba' ||
      normalized == 'bye' ||
      normalized == 'n n' ||
      normalized == 'unknown' ||
      normalized == 'unknown player' ||
      normalized == 'to be determined' ||
      normalized.startsWith('winner of ') ||
      normalized.startsWith('loser of ');
}
