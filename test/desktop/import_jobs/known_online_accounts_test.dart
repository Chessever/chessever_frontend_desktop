import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/state/known_online_accounts.dart';
import 'package:chessever/repository/supabase/supabase.dart';

void main() {
  test('without the server, the handles shipped with the app answer', () async {
    final container = ProviderContainer(
      overrides: [
        supabaseProvider.overrideWith((ref) => throw StateError('offline')),
      ],
    );
    addTearDown(container.dispose);
    final accounts = await container.read(
      knownOnlineAccountsProvider('1503014').future,
    );
    expect(
      accounts,
      containsAll(<KnownOnlineAccount>[
        (source: PlayerWorkspaceSource.chesscom, username: 'MagnusCarlsen'),
        (source: PlayerWorkspaceSource.lichess, username: 'DrNykterstein'),
      ]),
    );
    expect(
      await container.read(knownOnlineAccountsProvider('0').future),
      isEmpty,
    );
  });
}
