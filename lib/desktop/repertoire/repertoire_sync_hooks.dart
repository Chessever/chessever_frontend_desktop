import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync.dart'
    show GuestRepertoireScope, repertoireSyncControllerProvider;
import 'package:chessever/desktop/state/desktop_account_identity.dart';

/// What the Repertoire notifiers tell account sync after every local edit
/// they saved (contract §3.2 "Local change"). The notifiers keep writing the
/// device's own lists exactly as before; sync records the change in its
/// ledger and pushes it.
///
/// Edits a pull applies ([MyRepertoireNotifier.applySynced],
/// [RepertoirePositionsNotifier.applySynced]) never come back through here.
abstract interface class RepertoireLocalChanges {
  /// An opening saved. [replacedId] is the entry it took the place of, when
  /// it replaced one in place.
  void openingSaved(RepertoireOpening opening, {String? replacedId});

  /// An opening removed. [undoesAdd]: the reader took their add back, which
  /// never removes an entry another device had saved before it.
  void openingRemoved(RepertoireOpening opening, {bool undoesAdd = false});

  void positionSaved(RepertoirePosition position);

  void positionRemoved(RepertoirePosition position, {bool undoesAdd = false});

  void starChanged(RepertoireStarChoice star);

  void filtersChanged(RepertoireState state);

  /// Whether this account's alert subscription follows its synced rows
  /// (contract §5): then the app never writes `set_repertoire_alerts`.
  /// False for guests and while the server has no sync tables.
  bool get alertsFollowSync;
}

/// The guest, signed-out and pre-sync answer: nothing is recorded and the
/// subscription is written the way it always was.
class NoRepertoireSync implements RepertoireLocalChanges {
  const NoRepertoireSync();

  @override
  void openingSaved(RepertoireOpening opening, {String? replacedId}) {}

  @override
  void openingRemoved(RepertoireOpening opening, {bool undoesAdd = false}) {}

  @override
  void positionSaved(RepertoirePosition position) {}

  @override
  void positionRemoved(RepertoirePosition position, {bool undoesAdd = false}) {}

  @override
  void starChanged(RepertoireStarChoice star) {}

  @override
  void filtersChanged(RepertoireState state) {}

  @override
  bool get alertsFollowSync => false;
}

/// A full account in a window that does not run sync (a detached board
/// window, which offers no Repertoire edit): it never writes the
/// subscription itself, which follows the account's synced rows.
class _AccountOutsideSync extends NoRepertoireSync {
  const _AccountOutsideSync();

  @override
  bool get alertsFollowSync => true;
}

/// The sync sink for one Repertoire scope (an account id, or null signed
/// out): the running sync for the signed-in full account, a recorder for a
/// signed-out or guest scope (its entries are adopted at the next sign-in),
/// and nothing otherwise.
final repertoireLocalChangesProvider =
    Provider.family<RepertoireLocalChanges, String?>((ref, scope) {
      if (scope == null) return const GuestRepertoireScope(null);
      final controller = ref.watch(repertoireSyncControllerProvider(scope));
      if (controller != null) return controller;
      final identity = ref.watch(desktopAccountIdentityProvider);
      if (identity.userId == scope && !identity.isPermanent) {
        return GuestRepertoireScope(scope);
      }
      return const _AccountOutsideSync();
    });
