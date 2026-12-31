import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/state/known_online_accounts.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/repository/supabase/supabase.dart';

class _Member extends DesktopAccountIdentityNotifier {
  @override
  DesktopAccountIdentity build() =>
      const DesktopAccountIdentity(userId: 'member');
}

void main() {
  test('guests get no Prepare suggestions or offline handles', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      await container.read(knownOnlineAccountsProvider('1503014').future),
      isEmpty,
    );
    expect(container.exists(knownOnlineAccountsClientProvider), isFalse);
  });

  test('without the server, the handles shipped with the app answer', () async {
    final container = ProviderContainer(
      overrides: [
        desktopAccountIdentityProvider.overrideWith(_Member.new),
        knownOnlineAccountsClientProvider.overrideWith(
          (ref) => throw StateError('offline'),
        ),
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
    // The public client carries no session, and the list is for accounts only.
    expect(container.exists(supabaseProvider), isFalse);
    expect(
      await container.read(knownOnlineAccountsProvider('0').future),
      isEmpty,
    );
  });
}
