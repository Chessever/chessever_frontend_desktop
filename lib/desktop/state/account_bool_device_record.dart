import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whose value the device holds. The device keeps one copy of each account
/// setting, whoever is signed in, so the copy alone cannot say who chose it:
/// without this record one reader's choice would be written to the next
/// account that signs in here.
///
/// The owner is the account that chose the value or that it was read from. A
/// value chosen with nobody signed in belongs to no account. Accounts that
/// have already answered once are remembered too, for settings whose device
/// choice wins over the account a single time. So is a choice its account has
/// not been told yet, because the device was offline.
class AccountBoolDeviceRecord {
  AccountBoolDeviceRecord({
    this.ownerKey,
    this.answeredKey,
    this.primary = true,
  });

  /// Whether this is the app's main window, the only one that sends a choice
  /// another window or an earlier run left unsent. Each window has its own
  /// copy of the preferences, so two of them could not agree who did.
  final bool primary;

  /// Preference keys; null keeps that part in memory only.
  final String? ownerKey;
  final String? answeredKey;

  static const String _nobody = '';

  /// Null until loaded, or when the record cannot be read: nobody's.
  String? _owner;

  /// The account whose latest choice here never reached it; [_nobody] when
  /// every choice did, null until loaded.
  String? _unsent;
  String? _unsentElsewhere;
  String? get _unsentKey => ownerKey == null ? null : '$ownerKey.unsent';
  final Set<String> _answered = <String>{};
  SharedPreferences? _preferences;
  Future<void>? _loading;

  /// Reads the record once. A device value older than the record itself
  /// belongs to [current], the account this window STARTED with, because
  /// that reader has been using it. It never belongs to an account that
  /// signs in later, nor to one the device had not heard from while it had
  /// already heard from others.
  Future<void> load(String? current) => _loading ??= _load(current);

  Future<void> _load(String? current) async {
    try {
      if (ownerKey != null || answeredKey != null) {
        final preferences = await SharedPreferences.getInstance();
        _preferences = preferences;
        if (answeredKey case final key?) {
          _answered.addAll(preferences.getStringList(key) ?? const <String>[]);
        }
        if (ownerKey case final key?) _owner ??= preferences.getString(key);
        if (_unsentKey case final key?) {
          final left = preferences.getString(key);
          if (primary) {
            _unsent ??= left;
          } else {
            _unsentElsewhere = left;
          }
        }
      }
    } catch (error) {
      // Unknown owner: the value is kept off every account.
      debugPrint('Setting owner could not be read: $error');
      _loading = null;
      return;
    }
    if (_owner != null) return;
    final known =
        current != null && (_answered.isEmpty || _answered.contains(current));
    setOwner(known ? current : null);
  }

  bool isOwnedBy(String account) => _owner == account;

  /// Whether [account] still has to be told its latest choice on this device.
  bool isUnsent(String account) => _unsent == account && _owner == account;

  /// Whether the main window still has to send [account]'s choice, as this
  /// window found it when it opened. It leaves the value alone.
  /// Asked once: by the next answer the main window has sent it.
  bool takeUnsentElsewhere(String account) {
    final left = _unsentElsewhere == account;
    _unsentElsewhere = null;
    return left;
  }

  void markUnsent(String account) {
    // Written each time: another window may have cleared it since.
    _unsent = null;
    _setUnsent(account);
  }

  void markSent(String account) {
    if (_unsent == null || _unsent == account) _setUnsent(_nobody);
  }

  void _setUnsent(String value) {
    if (_unsent == value) return;
    // A marker this window never saw is another window's to clear.
    final ours = _unsent != null && _unsent != _nobody;
    _unsent = value;
    final key = _unsentKey;
    // A board window's choice is kept by the main window, which it tells.
    if (key == null || !primary || value == _nobody && !ours) return;
    _save(
      (preferences) =>
          value == _nobody
              ? preferences.remove(key)
              : preferences.setString(key, value),
    );
  }

  /// The reader just chose the value here. Written each time: another window
  /// may have named someone else on disk since this one looked.
  void claim(String? account) {
    _owner = null;
    setOwner(account);
  }

  /// The device value now belongs to [account]; null for nobody.
  void setOwner(String? account) {
    final next = account ?? _nobody;
    if (_owner == next) return;
    _owner = next;
    final key = ownerKey;
    if (key != null) _save((preferences) => preferences.setString(key, next));
  }

  /// Marks that [account] and this device have exchanged a value. True the
  /// first time.
  bool markAnswered(String account) {
    if (!_answered.add(account)) return false;
    final key = answeredKey;
    if (key != null) {
      _save(
        (preferences) => preferences.setStringList(key, _answered.toList()),
      );
    }
    return true;
  }

  Future<void> _save(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(_preferences ??= await SharedPreferences.getInstance());
    } catch (error) {
      debugPrint('Setting owner could not be saved: $error');
    }
  }
}
