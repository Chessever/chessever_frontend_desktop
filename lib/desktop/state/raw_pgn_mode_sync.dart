/// Raw PGN mode is an ACCOUNT setting: one switch for the phone, this app
/// and chessever.com.
///
/// The phone stores it on `user_engine_settings.raw_pgn_mode` (one row per
/// user, owner-only RLS; `board_settings_provider_new.dart`, upsert on
/// `user_id`) and reads it back on every launch. This app keeps the value in
/// its board settings (`boardSettingsProviderNew.rawPgnMode`, cached on the
/// device) so a board paints from it before any network answers, and
/// [rawPgnModeSyncProvider] keeps the two in step with [AccountBoolSync]'s
/// rules, the ones chessever.com used for the same column:
///
/// - the account's value lands on this device when an account signs in, and
///   again when the app comes back to the foreground;
/// - every switch flipped here (Settings, the board menu, the notation move
///   menu, the ⌥⌘P / Ctrl+Alt+P shortcut) is written to the account;
/// - an account with no row takes a non-default device value;
/// - the first time this device hears from an account, that reader's own
///   device "on", chosen while the setting was still device-only, wins over
///   the account's "off" once, so nobody loses the choice they made here;
/// - a value another account chose here, or that was chosen signed out, is
///   never written to the account that signs in next.
///
/// Guests and signed-out readers keep the value on this device only. The
/// upsert names only its own column, so a row the phone wrote keeps every
/// other setting. Started from the shell (main window) and from each detached
/// board window, which writes its own flips and also tells the main window
/// (`raw_pgn_mode_window_link.dart`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/services/raw_pgn_mode_window_link.dart';
import 'package:chessever/desktop/state/account_bool_device_record.dart';
import 'package:chessever/desktop/state/account_bool_sync.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/toby_enabled.dart'
    show
        accountSettingGuestId,
        accountSettingReader,
        kUserEngineSettingsTable,
        tobySyncUserId;
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';

const String kRawPgnModeColumn = 'raw_pgn_mode';

/// What a missing row says: annotations shown, as on the phone.
const bool kRawPgnModeAccountDefault = false;

/// Accounts this device has heard from at least once, so the one-time
/// adoption of a device-only choice happens once per account.
const String kRawPgnModeAdoptedPrefKey = 'desktop.rawPgnMode.accountAdopted.v1';

/// The account the device value belongs to ([AccountBoolDeviceRecord]).
const String kRawPgnModeOwnerPrefKey = 'desktop.rawPgnMode.owner.v1';

/// The settings row's one line.
const String kRawPgnModeDescription =
    'Mainline moves only: variations, comments and annotations stay hidden '
    'on every device you use, until you turn this off.';

/// The Settings switch's tooltip, naming the board shortcut when one is
/// bound.
String rawPgnModeSettingsTooltip(String? shortcutLabel) =>
    shortcutLabel == null || shortcutLabel.isEmpty
        ? 'Raw PGN mode'
        : 'Raw PGN mode ($shortcutLabel on a board)';

/// The least time between two foreground re-reads of the account.
const Duration kRawPgnModeRepullInterval = Duration(minutes: 1);

/// The upsert body: ONLY these columns, so `merge-duplicates` leaves every
/// other setting of an existing row alone.
@visibleForTesting
Map<String, Object> rawPgnModeUpsertBody(
  String userId,
  bool value,
  DateTime at,
) => {
  'user_id': userId,
  kRawPgnModeColumn: value,
  'updated_at': at.toUtc().toIso8601String(),
};

/// Null when there is no row, or the row holds no value.
@visibleForTesting
bool? parseRawPgnModeRow(Object? row) {
  if (row is! Map) return null;
  final value = row[kRawPgnModeColumn];
  return value is bool ? value : null;
}

/// The account side of the switch.
abstract class RawPgnModeAccountStore {
  /// The account's stored value; null for no row. Throws when the account
  /// cannot be read.
  Future<bool?> read(String userId);

  Future<void> write(String userId, bool value);
}

class SupabaseRawPgnModeAccountStore implements RawPgnModeAccountStore {
  const SupabaseRawPgnModeAccountStore();

  SupabaseClient get _client {
    if (!DesktopSupabaseInit.isInitialized) {
      throw StateError('Supabase is not initialized.');
    }
    return Supabase.instance.client;
  }

  @override
  Future<bool?> read(String userId) async {
    final row =
        await _client
            .from(kUserEngineSettingsTable)
            .select(kRawPgnModeColumn)
            .eq('user_id', userId)
            .maybeSingle();
    return parseRawPgnModeRow(row);
  }

  @override
  Future<void> write(String userId, bool value) async {
    await _client
        .from(kUserEngineSettingsTable)
        .upsert(
          rawPgnModeUpsertBody(userId, value, DateTime.now()),
          onConflict: 'user_id',
        );
  }
}

final rawPgnModeAccountStoreProvider = Provider<RawPgnModeAccountStore>(
  (ref) => const SupabaseRawPgnModeAccountStore(),
);

/// Flips raw PGN mode: the one call behind the board menu row, the notation
/// move menu and the ⌥⌘P / Ctrl+Alt+P shortcut. Writes the device value at once;
/// [rawPgnModeSyncProvider] carries it to the account.
void toggleRawPgnMode(WidgetRef ref) {
  final current =
      ref.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode ??
      // Before settings load the board shows raw PGN (as on the phone), so
      // a flip then turns it off.
      true;
  unawaited(
    ref.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(!current),
  );
}

/// The main window's side of a flip made in a detached board window: the same
/// reader's flip counts as one made here. False when it is not taken.
bool takeRawPgnModeFlip(
  ProviderContainer container,
  String? reader,
  bool value,
) {
  final identity = container.read(desktopAccountIdentityProvider);
  if (identity.staleSession || accountSettingReader(identity) != reader) {
    return false;
  }
  final sync = container.read(rawPgnModeSyncProvider);
  final current =
      container.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode;
  if (current == value) {
    sync.taken();
  } else {
    unawaited(
      container.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(value),
    );
  }
  return true;
}

/// Reads the account again. A board window first lets the main window send the
/// flips it took from it.
Future<void> repullRawPgnMode(
  AccountBoolSync sync, {
  required bool detached,
  bool Function()? stillOpen,
}) async {
  if (detached) await settleRawPgnModeInMainWindow();
  if (stillOpen?.call() ?? true) sync.pullAgain();
}

/// The main window's answer to a board window about to read the account.
Future<void> settleRawPgnMode(ProviderContainer container) async {
  final sync = container.read(rawPgnModeSyncProvider)..pullAgain();
  await sync.idle();
}

/// Keeps raw PGN mode in step with the signed-in account. Watched once per
/// window: by the shell, and by a detached board window.
final rawPgnModeSyncProvider = Provider<AccountBoolSync>((ref) {
  final store = ref.read(rawPgnModeAccountStoreProvider);
  var disposed = false;
  // A value the account just wrote here: its own change event is not the
  // reader's and goes nowhere.
  bool? fromAccount;
  bool? deviceValue() =>
      ref.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode;

  final sync = AccountBoolSync(
    // The account is asked once the device value is known, so the
    // comparison is made against the reader's own choice.
    readRemote: (id) async {
      try {
        await ref.read(boardSettingsProviderNew.future);
      } catch (_) {
        // Unreadable device settings: the defaults stand in.
      }
      return store.read(id);
    },
    writeRemote: store.write,
    readLocal: () => deviceValue() ?? kRawPgnModeAccountDefault,
    writeLocal: (value) {
      if (disposed) return;
      fromAccount = value;
      unawaited(
        ref.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(value),
      );
    },
    defaultValue: kRawPgnModeAccountDefault,
    label: 'Raw PGN mode',
    keepOwnLocalOnce: true,
    record: AccountBoolDeviceRecord(
      ownerKey: kRawPgnModeOwnerPrefKey,
      primary: ref.read(desktopWindowRoleProvider) == DesktopWindowRole.main,
      answeredKey: kRawPgnModeAdoptedPrefKey,
    ),
  );

  ref.listen<bool?>(
    boardSettingsProviderNew.select((s) => s.valueOrNull?.rawPgnMode),
    (previous, next) {
      // Loading, or the first value read from the device: not a flip.
      if (previous == null || next == null || previous == next) return;
      if (fromAccount == next) {
        fromAccount = null;
        return;
      }
      fromAccount = null;
      sync.localChanged();
      final identity = ref.read(desktopAccountIdentityProvider);
      if (ref.read(desktopWindowRoleProvider) == DesktopWindowRole.detached &&
          !identity.staleSession) {
        final flip = sync.lastFlip;
        unawaited(
          announceRawPgnModeFlip(accountSettingReader(identity), next).then((
            taken,
          ) {
            if (taken) sync.handedOver(flip);
          }),
        );
      }
    },
  );
  ref.listen<DesktopAccountIdentity>(
    desktopAccountIdentityProvider,
    (_, identity) => sync.setUser(
      tobySyncUserId(identity),
      guest: accountSettingGuestId(identity),
    ),
    fireImmediately: true,
  );

  // A switch flipped on the phone reaches this app when it comes back to
  // the foreground.
  DateTime? lastPull = DateTime.now();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      final now = DateTime.now();
      final last = lastPull;
      if (last != null && now.difference(last) < kRawPgnModeRepullInterval) {
        return;
      }
      lastPull = now;
      unawaited(
        repullRawPgnMode(
          sync,
          detached:
              ref.read(desktopWindowRoleProvider) == DesktopWindowRole.detached,
          stillOpen: () => !disposed,
        ),
      );
    },
  );
  ref.onDispose(() {
    disposed = true;
    lifecycle.dispose();
    sync.setUser(null);
  });
  return sync;
});
