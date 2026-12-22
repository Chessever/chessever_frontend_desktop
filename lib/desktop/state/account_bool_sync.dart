/// One boolean setting kept on the reader's ACCOUNT and on this device, in
/// step. A Dart port of chessever.com's `createRawPgnSync`
/// (chessever_web_frontend `src/broadcast/lib/raw-pgn-mode.ts`), free of
/// Flutter so the ordering rules can be tested alone:
///
/// - a pull that lands after the reader flipped the switch loses to it;
/// - an account with no choice yet takes a non-default device value;
/// - a push only goes out for a value the account does not already hold;
/// - a push only goes out for the account that chose the value
///   ([AccountBoolDeviceRecord]). Another reader's value, or one chosen
///   signed out, gives way to the account's own or to the default;
/// - a choice the account could not be told (offline) is remembered on the
///   device and sent by the next pull, instead of being undone by it.
///
/// Used by the Toby switch (`user_engine_settings.toby_enabled`) and raw
/// PGN mode (`user_engine_settings.raw_pgn_mode`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/state/account_bool_device_record.dart';

class AccountBoolSync {
  AccountBoolSync({
    required this.readRemote,
    required this.writeRemote,
    required this.readLocal,
    required this.writeLocal,
    required this.defaultValue,
    this.label = 'Setting',
    this.keepOwnLocalOnce = false,
    this.onPushed,
    AccountBoolDeviceRecord? record,
  }) : _record = record ?? AccountBoolDeviceRecord();

  final Future<bool?> Function(String userId) readRemote;
  final Future<void> Function(String userId, bool value) writeRemote;
  final bool Function() readLocal;
  final void Function(bool value) writeLocal;

  /// The value a row does not need to exist to say.
  final bool defaultValue;

  /// Names the setting in log lines.
  final String label;

  /// The first time this device hears from an account, that account's own
  /// non-default device choice, made before the setting was synced, wins
  /// over the stored value once. Off: the account always wins a pull.
  final bool keepOwnLocalOnce;

  /// A value reached the account.
  final void Function()? onPushed;

  final AccountBoolDeviceRecord _record;

  String? _userId;

  /// Who is using the device: [_userId], or a guest that is not synced.
  String? _reader;

  /// What we believe the account holds; null when unknown or absent.
  bool? _remote;

  /// Bumped on every account change so a stale pull cannot apply.
  int _generation = 0;

  /// Bumped to drop the answer of the pull in flight.
  int _pullAt = 0;

  /// The reader flipped the switch while a pull was in flight: it loses.
  bool _editedDuringPull = false;
  bool _pulling = false;

  /// Another window changed the account while a pull was in flight.
  bool _pullStale = false;
  int _pushes = 0;
  Future<void> _writes = Future<void>.value();
  final Set<Future<void>> _inflight = <Future<void>>{};

  void _track(Future<void> request) {
    _inflight.add(request);
    unawaited(request.whenComplete(() => _inflight.remove(request)));
  }

  void _push(String id, bool value) {
    final at = _generation;
    final push = ++_pushes;
    _remote = value;
    _writes = _writes
        .then((_) => writeRemote(id, value))
        .then((_) {
          _record.markAnswered(id);
          // Only the reader's latest word settles it.
          if (push == _pushes && !_editedDuringPull) _record.markSent(id);
          onPushed?.call();
        })
        .catchError((Object error) {
          debugPrint('$label could not be saved to the account: $error');
          // Forgetting the belief makes the next local change try again.
          if (_generation == at && _remote == value) _remote = null;
        });
    _track(_writes);
  }

  void _pull(String id, {bool afterWrites = false}) {
    final at = _generation;
    final pull = ++_pullAt;
    bool current() => _generation == at && _pullAt == pull;
    _pulling = true;
    _pullStale = false;
    _editedDuringPull = false;
    Future<bool?> read;
    try {
      // A later pull reads after this device's own writes have landed, so
      // it never reads back a value older than the one just pushed.
      read = afterWrites ? _writes.then((_) => readRemote(id)) : readRemote(id);
    } catch (error) {
      read = Future<bool?>.error(error);
    }
    final request = read.then<void>(
      (stored) async {
        await _record.load(_reader);
        if (!current()) return;
        _pulling = false;
        _apply(id, stored);
        if (_pullStale) _pull(id, afterWrites: true);
      },
      onError: (Object error) {
        if (current()) {
          _pulling = false;
          // Remembered as unsent; the next flip is judged by itself.
          _editedDuringPull = false;
        }
        // Unreachable account: the device value stands, and a later local
        // change still pushes because the account value is still unknown.
        debugPrint('$label could not be read from the account: $error');
      },
    );
    _track(request);
  }

  /// The account answered [stored] and no newer account took over.
  void _apply(String id, bool? stored) {
    final local = readLocal();
    // Every answer counts, whatever it held: the device choice is older than
    // the sync only until the first one.
    final first = _record.markAnswered(id);
    if (_editedDuringPull || _record.isUnsent(id)) {
      _editedDuringPull = false;
      // The reader's latest word is the value, on both sides.
      if (stored != local) {
        _push(id, local);
      } else {
        _remote = stored;
        _record.markSent(id);
      }
      return;
    }
    if (_record.takeUnsentElsewhere(id)) return;
    final own = _record.isOwnedBy(id);
    if (own && local != defaultValue && stored != local) {
      // No choice on the account yet: this one is worth keeping (the default
      // needs no row to say it). Or a choice from before the sync.
      if (stored == null || (first && keepOwnLocalOnce)) {
        _push(id, local);
        return;
      }
    }
    _remote = stored;
    final value = stored ?? defaultValue;
    if (value != local) writeLocal(value);
    _record.setOwner(id);
    _record.markSent(id);
  }

  /// The signed-in (non-guest) account changed; null when there is none.
  /// [guest] is the unsynced session using the device meanwhile, if any.
  void setUser(String? next, {String? guest}) {
    final id = next?.trim();
    final normalized = id == null || id.isEmpty ? null : id;
    _reader = normalized ?? guest;
    // Asked at once, so a value from before the record goes to whoever this
    // window started with and never to a later sign-in.
    unawaited(_record.load(_reader));
    if (normalized == _userId) return;
    _generation += 1;
    _userId = normalized;
    _remote = null;
    _pulling = false;
    _pullStale = false;
    _editedDuringPull = false;
    if (normalized != null) _pull(normalized);
  }

  /// Reads the account again, for a choice made on another device since
  /// the last pull (the app came back to the foreground). Does nothing
  /// signed out or while a pull is already in flight.
  void pullAgain() {
    final id = _userId;
    if (id == null || _pulling) return;
    _pull(id, afterWrites: true);
  }

  /// Another window of this app wrote the account's value: the account wins,
  /// and a pull already in flight may have read the older one.
  void accountChangedElsewhere() {
    final id = _userId;
    if (id == null) return;
    _record.markAnswered(id);
    _record.markSent(id);
    if (_pulling) {
      _pullStale = true;
    } else {
      pullAgain();
    }
  }

  /// The device value was written by the reader.
  void localChanged() {
    _record.setOwner(_reader);
    if (_pulling) _editedDuringPull = true;
    final id = _userId;
    if (id == null) return;
    final local = readLocal();
    if (!_pulling && _remote == local) {
      _record.markSent(id);
      return;
    }
    _record.markUnsent(id);
    if (!_pulling) _push(id, local);
  }

  /// The device value is about to follow another window of the same reader,
  /// which tells the account itself. Nothing is written from here: a pull in
  /// flight may have read the older value, so its answer is dropped, and the
  /// next flip here is always sent. A flip made here that still waits for
  /// that pull keeps waiting, or it would never be sent.
  void mirrored() {
    if (_pulling && _editedDuringPull) return;
    _pullAt += 1;
    _pulling = false;
    _pullStale = false;
    _editedDuringPull = false;
    _remote = null;
  }

  /// Settles every request in flight. Tests await it.
  Future<void> idle() async {
    while (_inflight.isNotEmpty) {
      await Future.wait(
        _inflight.toList().map((f) => f.catchError((Object _) {})),
      );
    }
  }
}
