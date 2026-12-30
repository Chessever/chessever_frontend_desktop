import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, SupabaseClient;

import 'package:chessever/desktop/data/known_online_accounts_bundled.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/player_workspace.dart';

/// One published online handle of a FIDE player.
typedef KnownOnlineAccount = ({PlayerWorkspaceSource source, String username});

List<KnownOnlineAccount> _bundled(String fideId) {
  // Do not include the offline handle map in public browser downloads.
  if (kIsWeb) return const [];
  final entry = kBundledKnownAccounts[fideId];
  if (entry == null) return const [];
  return [
    if (entry.chesscom case final handle?)
      (source: PlayerWorkspaceSource.chesscom, username: handle),
    if (entry.lichess case final handle?)
      (source: PlayerWorkspaceSource.lichess, username: handle),
  ];
}

/// The client that carries the reader's session. The database shows the list to
/// signed-in accounts only, so the shared public client gets no rows.
final knownOnlineAccountsClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

/// The Lichess and Chess.com handles ChessEver has published for a FIDE
/// player: main Supabase `player_online_accounts`, the same list the phone
/// reads (`prep_known_accounts_provider.dart`), with the handles shipped in
/// native desktop as the fallback when it cannot be reached (hub import-progress
/// contract 13). Only this player's rows are read.
final knownOnlineAccountsProvider =
    FutureProvider.family<List<KnownOnlineAccount>, String>((
      ref,
      fideId,
    ) async {
      final account = ref.watch(desktopAccountIdentityProvider);
      if (!account.isPermanent || account.staleSession) return const [];
      final id = int.tryParse(fideId.trim()) ?? 0;
      if (id <= 0) return const [];
      try {
        final rows = await ref
            .read(knownOnlineAccountsClientProvider)
            .from('player_online_accounts')
            .select('fide_id, platform, username')
            .eq('fide_id', id)
            .order('platform')
            .order('username')
            .timeout(const Duration(seconds: 6));
        final accounts = <KnownOnlineAccount>[
          for (final row in rows)
            if (switch (row['platform']) {
                  'lichess' => PlayerWorkspaceSource.lichess,
                  'chesscom' => PlayerWorkspaceSource.chesscom,
                  _ => null,
                }
                case final source?)
              if ((row['username']?.toString().trim() ?? '').isNotEmpty)
                (source: source, username: row['username'].toString().trim()),
        ];
        return accounts.isEmpty ? _bundled(fideId.trim()) : accounts;
      } catch (_) {
        return _bundled(fideId.trim());
      }
    });

/// What a known, not yet connected account holds: its public profile,
/// fetched once per handle while the app runs. Null when the profile
/// cannot be read.
final knownAccountProfileProvider = FutureProvider.family<
  PlayerWorkspaceAccount?,
  ({PlayerWorkspaceSource source, String username})
>((ref, key) async {
  ref.keepAlive();
  final repository = ref.read(playerWorkspaceRepositoryProvider);
  try {
    return switch (key.source) {
      PlayerWorkspaceSource.lichess => await repository.fetchLichessAccount(
        key.username,
      ),
      PlayerWorkspaceSource.chesscom => await repository.fetchChessComAccount(
        key.username,
      ),
      _ => null,
    };
  } catch (_) {
    return null;
  }
});
