/// Toby on or off: one switch for every Toby surface (Toby Predicts, the
/// Toby bar, Toby's arrows, the Toby rating and Play's Toby help), kept on
/// the reader's ACCOUNT so the phone, this app and chessever.com agree.
///
/// The account value is `user_engine_settings.toby_enabled` (one row per
/// user, owner-only RLS): null means never chosen, which is on. This app
/// keeps the value on the device too (`desktop.analysis.toby.v1`, the key
/// the old device-only "Toby analysis" switch used), so a board paints from
/// it before any network answers. [TobyAccountSync] keeps the two in step
/// with the rules chessever.com uses for its raw PGN setting
/// (chessever_web_frontend `src/broadcast/lib/raw-pgn-mode.ts`):
///
/// - a pull that lands after the reader flipped the switch loses to it;
/// - an account with no choice yet takes a non-default device value (so a
///   reader who had turned the old switch off keeps it off everywhere);
/// - a push only goes out for a value the account does not already hold, and
///   only for the account that chose it.
///
/// Guests and signed-out readers keep the value on this device only.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/state/account_bool_device_record.dart';
import 'package:chessever/desktop/state/account_bool_sync.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';

/// The device copy. Shared with builds before the account switch, whose
/// "Toby analysis" switch wrote it.
const String kTobyEnabledPrefKey = 'desktop.analysis.toby.v1';

/// The account the device copy belongs to ([AccountBoolDeviceRecord]).
const String kTobyEnabledOwnerPrefKey = 'desktop.analysis.toby.owner.v1';

const String kUserEngineSettingsTable = 'user_engine_settings';
const String kTobyEnabledColumn = 'toby_enabled';

/// The switch's line in Settings.
const String kTobySwitchDescription =
    'Toby Predicts, the Toby bar and the Toby rating.';

/// What a row with no choice says.
const bool kTobyEnabledDefault = true;

/// The account side of the switch.
abstract class TobyAccountStore {
  /// The account's stored value; null for no row or no choice. Throws when
  /// the account cannot be read.
  Future<bool?> read(String userId);

  Future<void> write(String userId, bool value);
}

/// The upsert body: ONLY these columns, so `merge-duplicates` leaves every
/// other setting of an existing row alone.
@visibleForTesting
Map<String, Object> tobyEnabledUpsertBody(
  String userId,
  bool value,
  DateTime at,
) => {
  'user_id': userId,
  kTobyEnabledColumn: value,
  'updated_at': at.toUtc().toIso8601String(),
};

/// Null when there is no row, or the row never chose.
@visibleForTesting
bool? parseTobyEnabledRow(Object? row) {
  if (row is! Map) return null;
  final value = row[kTobyEnabledColumn];
  return value is bool ? value : null;
}

class SupabaseTobyAccountStore implements TobyAccountStore {
  const SupabaseTobyAccountStore();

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
            .select(kTobyEnabledColumn)
            .eq('user_id', userId)
            .maybeSingle();
    return parseTobyEnabledRow(row);
  }

  @override
  Future<void> write(String userId, bool value) async {
    await _client
        .from(kUserEngineSettingsTable)
        .upsert(
          tobyEnabledUpsertBody(userId, value, DateTime.now()),
          onConflict: 'user_id',
        );
  }
}

final tobyAccountStoreProvider = Provider<TobyAccountStore>(
  (ref) => const SupabaseTobyAccountStore(),
);

/// The ordering rules between the device value and the account
/// ([AccountBoolSync]), with Toby's default.
class TobyAccountSync extends AccountBoolSync {
  TobyAccountSync({
    required super.readRemote,
    required super.writeRemote,
    required super.readLocal,
    required super.writeLocal,
    super.defaultValue = kTobyEnabledDefault,
    super.record,
  }) : super(label: 'Toby setting');
}

/// The account a value is synced for: a permanent, current account. Guests
/// and signed-out readers keep it on this device.
String? tobySyncUserId(DesktopAccountIdentity identity) =>
    identity.isPermanent && !identity.staleSession ? identity.userId : null;

/// A guest's own session: its choices stay on this device, but are still its
/// own should the same session become a permanent account. Null when signed
/// out, or in a window whose session was superseded.
String? accountSettingGuestId(DesktopAccountIdentity identity) =>
    identity.isGuest && !identity.staleSession ? identity.userId : null;

/// Who is using the device: the synced account, a guest, or nobody. Windows
/// name it in their messages, so a flip never crosses accounts.
String? accountSettingReader(DesktopAccountIdentity identity) =>
    tobySyncUserId(identity) ?? accountSettingGuestId(identity);

/// Whether Toby is on. True until the reader turns it off.
final tobyEnabledProvider = NotifierProvider<TobyEnabledNotifier, bool>(
  TobyEnabledNotifier.new,
);

class TobyEnabledNotifier extends Notifier<bool> {
  late TobyAccountSync _sync;
  bool _edited = false;
  bool _disposed = false;
  Future<void> _ready = Future<void>.value();
  Future<void> _writes = Future<void>.value();

  /// For tests: settles the device read and every account request.
  @visibleForTesting
  Future<void> idle() async {
    await _ready;
    await _sync.idle();
    await _writes;
  }

  @override
  bool build() {
    ref.onDispose(() => _disposed = true);
    final store = ref.read(tobyAccountStoreProvider);
    // The app's preferences are usually loaded before the first board, so
    // the board paints the device value in its first frame.
    final cached = SharedPreferencesService.instance.prefsOrNull?.getBool(
      kTobyEnabledPrefKey,
    );
    if (SharedPreferencesService.instance.prefsOrNull == null) {
      _ready = _restore();
    }
    _sync = TobyAccountSync(
      // The account is asked once the device value is known, so the
      // comparison is made against the reader's own choice.
      readRemote: (id) async {
        await _ready;
        return store.read(id);
      },
      writeRemote: store.write,
      readLocal: () => state,
      writeLocal: _applyFromAccount,
      record: AccountBoolDeviceRecord(
        ownerKey: kTobyEnabledOwnerPrefKey,
        primary: ref.read(desktopWindowRoleProvider) == DesktopWindowRole.main,
      ),
    );
    ref.listen<DesktopAccountIdentity>(
      desktopAccountIdentityProvider,
      (_, identity) => _sync.setUser(
        tobySyncUserId(identity),
        guest: accountSettingGuestId(identity),
      ),
      fireImmediately: true,
    );
    return cached ?? kTobyEnabledDefault;
  }

  Future<void> _restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (_disposed || _edited) return;
      final stored = preferences.getBool(kTobyEnabledPrefKey);
      if (stored != null && stored != state) state = stored;
    } catch (error) {
      debugPrint('Toby setting could not be restored: $error');
    }
  }

  /// The reader's switch.
  void set(bool value) {
    _edited = true;
    if (value == state) return;
    state = value;
    _save(value);
    _sync.localChanged();
    final flip = _sync.lastFlip;
    unawaited(
      onFlip?.call(value).then((taken) {
        if (taken) _sync.handedOver(flip);
      }),
    );
  }

  /// The same reader's flip in a board window, which counts as one made here
  /// even when this window already shows that value.
  void take(bool value) => value == state ? _sync.taken() : set(value);

  /// Told each time the reader flips the switch in this window. Answers
  /// whether the main window took the flip as its own.
  Future<bool> Function(bool value)? onFlip;

  /// Reads the account again: a choice made on another device, or one made
  /// here offline that still has to be sent.
  void pullAgain() => _sync.pullAgain();

  /// The switch as the same reader has it in another window of this app.
  /// Whoever flipped it there tells the account; nothing is written here.
  void mirror(bool value) {
    _edited = true;
    if (_disposed) return;
    _sync.mirrored();
    if (value != state) state = value;
  }

  void _applyFromAccount(bool value) {
    if (_disposed || value == state) return;
    state = value;
    _save(value);
  }

  void _save(bool value) {
    _writes = _writes
        .then((_) async {
          final preferences = await SharedPreferences.getInstance();
          await preferences.setBool(kTobyEnabledPrefKey, value);
        })
        .catchError((Object error) {
          debugPrint('Toby setting could not be saved: $error');
        });
  }
}

/// The least time between two foreground re-reads of the account.
const Duration kTobyRepullInterval = Duration(minutes: 1);

/// Re-reads the switch when the app comes back to the foreground. Watched by
/// the main window's shell, which tells the board windows.
final tobyForegroundSyncProvider = Provider<void>((ref) {
  final toby = ref.read(tobyEnabledProvider.notifier);
  var last = DateTime.now();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      final now = DateTime.now();
      if (now.difference(last) < kTobyRepullInterval) return;
      last = now;
      toby.pullAgain();
    },
  );
  ref.onDispose(lifecycle.dispose);
});
