import 'package:chessever/desktop/models/player_workspace_models.dart';

/// What a player's source is called on screen. One rule for every surface
/// that names a source (the Overview and Games source selector, the source
/// rail, the Accounts tab, Build Tree), so no surface prints a stored value
/// as it is.
///
/// The stored values stay untouched: a manual PGN's `username` is still the
/// key its local file was written under, and older profiles keep their raw
/// labels. Only what is displayed is derived here, so profiles saved by
/// older builds read cleanly too.
///
/// - Lichess and Chess.com: the account's `@handle`. Never Chess.com's
///   profile name, which is a person's real name and not the account.
/// - ChessEver: "ChessEver". A profile holds one ChessEver database.
/// - Manual PGN: the file or collection name with no folder, extension,
///   copy id or underscores. A name that is only an id reads as a generic
///   label instead.
/// - Combined: "All".

/// The label of the Combined source in the selector.
const String kPlayerSourceAllLabel = 'All';

/// Shown for a PGN whose name holds nothing a reader would recognise.
const String kPlayerSourceUnnamedPgnLabel = 'Imported PGN';

/// `@handle` for an online username. Leading `@` and spaces are dropped
/// first so a handle typed as `@name` does not read `@@name`.
String playerSourceHandle(String username) {
  final clean = username.trim().replaceFirst(RegExp(r'^@+'), '').trim();
  return clean.isEmpty ? '' : '@$clean';
}

// Longest first, so `.pgn.zst` goes before `.zst`.
const List<String> _kPgnExtensions = <String>[
  '.pgn.bz2',
  '.pgn.zst',
  '.pgn.gz',
  '.pgn.zip',
  '.pgn',
  '.bz2',
  '.zst',
  '.gz',
  '.zip',
  '.cbv',
  '.cbh',
  '.si4',
  '.txt',
];

final RegExp _kUuid = RegExp(
  r'^[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}$',
  caseSensitive: false,
);
final RegExp _kHexId = RegExp(r'^[0-9a-f]{12,}$', caseSensitive: false);
final RegExp _kDigitsOnly = RegExp(r'^\d{6,}$');
final RegExp _kCopySuffix = RegExp(r'[-_]\d{13,16}$');

/// A manual PGN's display name, from whatever was stored as its label: a
/// pasted title, a file name, a full path, or a converted copy's name.
///
/// `/Users/me/Downloads/sadler_games.pgn` -> `sadler games`;
/// `Carlsen-1712345678901234.pgn` -> `Carlsen`; `3 PGN files` stays;
/// `9f86d081884c7d65` -> [kPlayerSourceUnnamedPgnLabel].
String playerSourcePgnName(String raw) {
  var name = raw.trim();
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  if (slash >= 0) name = name.substring(slash + 1);
  var stripped = true;
  while (stripped) {
    stripped = false;
    final lower = name.toLowerCase();
    for (final extension in _kPgnExtensions) {
      if (lower.endsWith(extension)) {
        name = name.substring(0, name.length - extension.length);
        stripped = true;
        break;
      }
    }
  }
  name = name.replaceFirst(_kCopySuffix, '');
  name =
      name
          .replaceAll('_', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll(RegExp(r'^[\s.\-]+|[\s.\-]+$'), '')
          .trim();
  if (name.isEmpty ||
      name.toLowerCase() == 'manual pgn' ||
      _kUuid.hasMatch(name) ||
      (_kHexId.hasMatch(name) && RegExp(r'\d').hasMatch(name)) ||
      _kDigitsOnly.hasMatch(name)) {
    return kPlayerSourceUnnamedPgnLabel;
  }
  return name;
}

extension PlayerWorkspaceAccountSourceLabel on PlayerWorkspaceAccount {
  /// The short name in the source selector, beside the platform mark.
  String get sourceName {
    switch (source) {
      case PlayerWorkspaceSource.lichess:
      case PlayerWorkspaceSource.chesscom:
        final handle = playerSourceHandle(username);
        return handle.isEmpty ? source.label : handle;
      case PlayerWorkspaceSource.chessever:
        return PlayerWorkspaceSource.chessever.label;
      case PlayerWorkspaceSource.manual:
        return playerSourcePgnName(
          displayName?.trim().isNotEmpty == true ? displayName! : username,
        );
      case PlayerWorkspaceSource.combined:
        return kPlayerSourceAllLabel;
    }
  }

  /// The source with its platform, for tooltips, screen readers and the
  /// caption under the selector: `@hikaru on Chess.com`, `ChessEver
  /// database`, `sadler games, PGN file`.
  String get sourceDescription {
    switch (source) {
      case PlayerWorkspaceSource.lichess:
      case PlayerWorkspaceSource.chesscom:
        final handle = playerSourceHandle(username);
        return handle.isEmpty
            ? '${source.label} account'
            : '$handle on ${source.label}';
      case PlayerWorkspaceSource.chessever:
        return 'ChessEver database';
      case PlayerWorkspaceSource.manual:
        return '$sourceName, PGN file';
      case PlayerWorkspaceSource.combined:
        return playerSourceAllDescription;
    }
  }

  /// The second line of a source card in the rail and the Accounts tab:
  /// the handle, the PGN's name, or the ChessEver player it is linked to.
  String get sourceIdentityLine {
    if (source == PlayerWorkspaceSource.chessever) {
      final name = displayName?.trim();
      if (name != null && name.isNotEmpty) return name;
      final user = username.trim();
      return user.isEmpty ? sourceName : user;
    }
    return sourceName;
  }
}

/// [PlayerWorkspaceAccountSourceLabel.sourceDescription] for Combined.
const String playerSourceAllDescription = 'All sources combined';

/// `1 game`, `1,204 games`.
String playerSourceGameCountLabel(int count) {
  final digits = count.abs().toString();
  final buffer = StringBuffer(count < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    buffer.write(digits[i]);
    if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
  }
  return '$buffer ${count == 1 ? 'game' : 'games'}';
}
