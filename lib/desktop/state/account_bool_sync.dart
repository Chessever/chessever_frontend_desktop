/// One boolean setting kept on the reader's ACCOUNT and on this device, in
/// step. A Dart port of chessever.com's `createRawPgnSync`
/// (chessever_web_frontend `src/broadcast/lib/raw-pgn-mode.ts`), free of
/// Flutter so the ordering rules can be tested alone:
///
/// - a pull that lands after the reader flipped the switch loses to it;
/// - an account with no choice yet takes a non-default device value;
/// - a push only goes out for a value the account does not already hold.
///
/// Used by the Toby switch (`user_engine_settings.toby_enabled`) and raw
/// PGN mode (`user_engine_settings.raw_pgn_mode`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

class AccountBoolSync {
  AccountBoolSync({
    required this.readRemote,
    required this.writeRemote,
    required this.readLocal,
    required this.writeLocal,
    required this.defaultValue,
    this.label = 'Setting',
    this.keepNonDefaultLocalOnce,
  });

  final Future<bool?> Function(String userId) readRemote;
  final Future<void> Function(String userId, bool value) writeRemote;
  final bool Function() readLocal;
  final void Function(bool value) writeLocal;

  /// The value a row does not need to exist to say.
  final bool defaultValue;

  /// Names the setting in log lines.
  final String label;

  /// Asked once per answered pull that holds a value. True when this is the
  /// first time this device hears from [userId], so a non-default device
  /// choice made before the setting was synced wins over the account's
  /// value once (the account then takes it). The callback records the
  /// answer itself. Null: the account always wins a pull.
  final bool Function(String userId)? keepNonDefaultLocalOnce;

  String? _userId;

  /// What we believe the account holds; null when unknown or absent.
  bool? _remote;

  /// Bumped on every account change so a stale pull cannot apply.
  int _generation = 0;

  /// The reader flipped the switch while a pull was in flight: it loses.
  bool _editedDuringPull = false;
  bool _pulling = false;
  Future<void> _writes = Future<void>.value();
  final Set<Future<void>> _inflight = <Future<void>>{};

  void _track(Future<void> request) {
    _inflight.add(request);
    unawaited(request.whenComplete(() => _inflight.remove(request)));
  }

  void _push(String id, bool value) {
    final at = _generation;
    _remote = value;
    _writes = _writes.then((_) => writeRemote(id, value)).catchError((
      Object error,
    ) {
      debugPrint('$label could not be saved to the account: $error');
      // Forgetting the belief makes the next local change try again.
      if (_generation == at && _remote == value) _remote = null;
    });
    _track(_writes);
  }

  void _pull(String id, {bool afterWrites = false}) {
    final at = _generation;
    _pulling = true;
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
      (stored) {
        if (_generation != at) return;
        _pulling = false;
        final local = readLocal();
        if (_editedDuringPull) {
          // The reader's latest word is the value, on both sides.
          if (stored != local) {
            _push(id, local);
          } else {
            _remote = stored;
          }
          return;
        }
        if (stored == null) {
          // No choice on the account yet. A non-default device choice is
          // worth keeping; the default needs no row to say it.
          if (local != defaultValue) _push(id, local);
          return;
        }
        final firstPull = keepNonDefaultLocalOnce?.call(id) ?? false;
        if (firstPull && local != defaultValue && stored != local) {
          _push(id, local);
          return;
        }
        _remote = stored;
        if (stored != local) writeLocal(stored);
      },
      onError: (Object error) {
        if (_generation == at) _pulling = false;
        // Unreachable account: the device value stands, and a later local
        // change still pushes because the account value is still unknown.
        debugPrint('$label could not be read from the account: $error');
      },
    );
    _track(request);
  }

  /// The signed-in (non-guest) account changed; null when there is none.
  void setUser(String? next) {
    final id = next?.trim();
    final normalized = id == null || id.isEmpty ? null : id;
    if (normalized == _userId) return;
    _generation += 1;
    _userId = normalized;
    _remote = null;
    _pulling = false;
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

  /// The device value was written by the reader.
  void localChanged() {
    if (_pulling) _editedDuringPull = true;
    final id = _userId;
    if (id == null || _pulling) return;
    final local = readLocal();
    if (_remote == local) return;
    _push(id, local);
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
