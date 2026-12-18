import 'package:chessever/desktop/services/player_identity_name.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/utils/placeholder_player_name.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef ArchiveBoardPlayerKey = ({String name, String? playerId});

final archiveBoardPlayerProvider = FutureProvider.autoDispose
    .family<GamebasePlayer?, ArchiveBoardPlayerKey>((ref, key) {
      return resolveArchiveBoardPlayer(
        ref.read(gamebaseRepositoryProvider),
        key,
      );
    });

// Some imported broadcasts use a grave accent inside a given name.
// Keep word boundaries so different splits of a name never match.
String _nameKey(String name) {
  final cleaned = name.replaceAll(RegExp("[`'’]"), '').trim();
  final parts = cleaned.split(',');
  if (parts.length > 2) return '';
  final ordered = parts.reversed.join(' ').trim().split(RegExp(r'\s+'));
  if (ordered.length < 2 || ordered.any((part) => part.length < 2)) return '';
  return ordered.map(playerIdentityNameKey).join(' ');
}

/// Only called for archive sides without a positive FIDE ID. A failed
/// linked lookup must never switch to a different player by name.
Future<GamebasePlayer?> resolveArchiveBoardPlayer(
  GamebaseRepository repository,
  ArchiveBoardPlayerKey key,
) async {
  final id = key.playerId?.trim() ?? '';
  if (id.isNotEmpty) {
    final player = await repository.getPlayerById(id);
    return player?.id == id ? player : null;
  }
  final name = key.name.trim();
  if (isPlaceholderPlayerName(name)) return null;
  final target = _nameKey(name);
  if (target.isEmpty) return null;
  const limit = 20;
  final players = await repository.getPlayers(name: name, pageSize: limit);
  if (players.length >= limit) return null;
  final matches = players.where((p) => _nameKey(p.name) == target);
  if (matches.length != 1) return null;
  final player = matches.single;
  return (int.tryParse(player.fideId) ?? 0) > 0 ? player : null;
}
