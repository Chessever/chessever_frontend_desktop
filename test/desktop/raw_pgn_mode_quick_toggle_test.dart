import 'dart:async';

import 'package:chessever/desktop/panes/board_pane.dart'
    show rawPgnModeMainlinePointer;
import 'package:chessever/desktop/state/account_bool_sync.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/desktop/widgets/board_context_menu.dart'
    show rawPgnModeMenuLabel;
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = '11111111-2222-4333-8444-555555555555';
const _other = '99999999-2222-4333-8444-555555555555';
const _signedIn = DesktopAccountIdentity(userId: _user, generation: 1);
const _guest = DesktopAccountIdentity(
  userId: _user,
  isAnonymous: true,
  generation: 1,
);

/// The account side, answering each read when the test says so.
class _Store implements RawPgnModeAccountStore {
  final reads = <Completer<bool?>>[];
  final writes = <(String, bool)>[];

  @override
  Future<bool?> read(String userId) {
    final read = Completer<bool?>();
    reads.add(read);
    return read.future;
  }

  @override
  Future<void> write(String userId, bool value) async {
    writes.add((userId, value));
  }
}

class _Identity extends DesktopAccountIdentityNotifier {
  _Identity(this.initial);

  final DesktopAccountIdentity initial;

  @override
  DesktopAccountIdentity build() => initial;

  void become(DesktopAccountIdentity next) => state = next;
}

/// The device's board settings, without the on-device cache.
class _Settings extends BoardSettingsNotifierNew {
  _Settings(this.initial);

  final BoardSettingsNew initial;
  final writes = <bool>[];

  @override
  Future<BoardSettingsNew> build() async => initial;

  @override
  Future<void> toggleRawPgnMode(bool value) async {
    final current = state.valueOrNull ?? initial;
    if (current.rawPgnMode == value) return;
    writes.add(value);
    state = AsyncData(current.copyWith(rawPgnMode: value));
  }
}

ProviderContainer _container({
  required _Store store,
  required _Settings settings,
  DesktopAccountIdentity identity = _signedIn,
}) {
  final container = ProviderContainer(
    overrides: [
      rawPgnModeAccountStoreProvider.overrideWithValue(store),
      boardSettingsProviderNew.overrideWith(() => settings),
      desktopAccountIdentityProvider.overrideWith(() => _Identity(identity)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

bool? _raw(ProviderContainer container) =>
    container.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('raw PGN mode is one account setting', () {
    test('the account value lands on this device', () async {
      final store = _Store();
      final settings = _Settings(const BoardSettingsNew());
      final container = _container(store: store, settings: settings);
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      expect(store.reads, hasLength(1));

      store.reads.single.complete(true);
      await sync.idle();
      expect(_raw(container), isTrue);
      // Taking the account's value writes nothing back.
      expect(store.writes, isEmpty);
    });

    test('a switch flipped here is written to the account', () async {
      final store = _Store();
      final settings = _Settings(const BoardSettingsNew());
      final container = _container(store: store, settings: settings);
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      store.reads.single.complete(false);
      await sync.idle();

      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(true);
      await pumpEventQueue();
      await sync.idle();
      expect(store.writes, [(_user, true)]);

      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(false);
      await pumpEventQueue();
      await sync.idle();
      expect(store.writes, [(_user, true), (_user, false)]);
    });

    test('a pull that lands late loses to a flip made meanwhile', () async {
      final store = _Store();
      final settings = _Settings(const BoardSettingsNew());
      final container = _container(store: store, settings: settings);
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();

      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(true);
      await pumpEventQueue();
      store.reads.single.complete(false);
      await sync.idle();
      expect(_raw(container), isTrue);
      expect(store.writes, [(_user, true)]);
    });

    test('a device "on" from before the sync is adopted once', () async {
      final store = _Store();
      final settings = _Settings(const BoardSettingsNew(rawPgnMode: true));
      final container = _container(store: store, settings: settings);
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      // The phone wrote its default "off" long ago.
      store.reads.single.complete(false);
      await sync.idle();
      expect(_raw(container), isTrue);
      expect(store.writes, [(_user, true)]);

      // Later, the account decides.
      final again = _Store();
      final next = _container(
        store: again,
        settings: _Settings(const BoardSettingsNew(rawPgnMode: true)),
      );
      await next.read(boardSettingsProviderNew.future);
      final nextSync = next.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      again.reads.single.complete(false);
      await nextSync.idle();
      expect(_raw(next), isFalse);
      expect(again.writes, isEmpty);
    });

    test('a guest keeps the switch on this device', () async {
      final store = _Store();
      final settings = _Settings(const BoardSettingsNew());
      final container = _container(
        store: store,
        settings: settings,
        identity: _guest,
      );
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(true);
      await pumpEventQueue();
      await sync.idle();
      expect(_raw(container), isTrue);
      expect(store.reads, isEmpty);
      expect(store.writes, isEmpty);
    });

    test('the upsert names only its own columns', () {
      final body = rawPgnModeUpsertBody(_user, true, DateTime.utc(2026));
      expect(
        body.keys,
        unorderedEquals(['user_id', 'raw_pgn_mode', 'updated_at']),
      );
      expect(parseRawPgnModeRow(null), isNull);
      expect(parseRawPgnModeRow({'raw_pgn_mode': null}), isNull);
      expect(parseRawPgnModeRow({'raw_pgn_mode': true}), isTrue);
    });

    test('a later pull reads after this device\'s own write', () async {
      var local = false;
      var remote = false;
      final writeGate = Completer<void>();
      final sync = AccountBoolSync(
        readRemote: (_) async => remote,
        writeRemote: (_, value) async {
          await writeGate.future;
          remote = value;
        },
        readLocal: () => local,
        writeLocal: (value) => local = value,
        defaultValue: false,
      );
      sync.setUser(_user);
      await sync.idle();
      local = true;
      sync.localChanged();
      sync.pullAgain();
      writeGate.complete();
      await sync.idle();
      expect(remote, isTrue);
      expect(local, isTrue);
    });
  });

  group('a value is only written for the account that chose it', () {
    const signedOut = DesktopAccountIdentity(generation: 2);
    const signedInOther = DesktopAccountIdentity(userId: _other, generation: 3);

    void become(ProviderContainer container, DesktopAccountIdentity next) =>
        (container.read(desktopAccountIdentityProvider.notifier) as _Identity)
            .become(next);

    /// The first account turns raw PGN on, then signs out.
    Future<(ProviderContainer, _Store, AccountBoolSync)> firstReader() async {
      final store = _Store();
      final container = _container(
        store: store,
        settings: _Settings(const BoardSettingsNew()),
      );
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      store.reads.last.complete(false);
      await sync.idle();
      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(true);
      await pumpEventQueue();
      await sync.idle();
      expect(store.writes, [(_user, true)]);
      store.writes.clear();
      become(container, signedOut);
      await pumpEventQueue();
      return (container, store, sync);
    }

    for (final stored in [false, null]) {
      test(
        'the next account to sign in keeps its own value ($stored)',
        () async {
          final (container, store, sync) = await firstReader();
          become(container, signedInOther);
          await pumpEventQueue();
          store.reads.last.complete(stored);
          await sync.idle();
          await pumpEventQueue();
          expect(store.writes, isEmpty);
          expect(_raw(container), isFalse);

          // Its own flip still reaches it.
          await container
              .read(boardSettingsProviderNew.notifier)
              .toggleRawPgnMode(true);
          await pumpEventQueue();
          await sync.idle();
          expect(store.writes, [(_other, true)]);
        },
      );
    }

    test('also when that account signs in after a restart', () async {
      await firstReader();
      final store = _Store();
      final container = _container(
        store: store,
        settings: _Settings(const BoardSettingsNew(rawPgnMode: true)),
        identity: signedInOther,
      );
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      store.reads.single.complete(false);
      await sync.idle();
      expect(store.writes, isEmpty);
      expect(_raw(container), isFalse);
    });

    test('a value from before the sync is not the next sign-in\'s', () async {
      final store = _Store();
      final container = _container(
        store: store,
        settings: _Settings(const BoardSettingsNew(rawPgnMode: true)),
        identity: signedOut,
      );
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      become(container, signedInOther);
      await pumpEventQueue();
      store.reads.single.complete(null);
      await sync.idle();
      expect(store.writes, isEmpty);
      expect(_raw(container), isFalse);
    });

    test('the same account signing back in keeps its choice', () async {
      final (container, store, sync) = await firstReader();
      become(container, _signedIn);
      await pumpEventQueue();
      store.reads.last.complete(true);
      await sync.idle();
      expect(_raw(container), isTrue);
      expect(store.writes, isEmpty);
    });
  });

  group('a newer choice on the phone is not reverted', () {
    /// No row yet; on here (written), then off on the phone.
    Future<void> phoneTurnsItOff({required bool flipDuringPull}) async {
      final store = _Store();
      final container = _container(
        store: store,
        settings: _Settings(const BoardSettingsNew()),
      );
      await container.read(boardSettingsProviderNew.future);
      final sync = container.read(rawPgnModeSyncProvider);
      await pumpEventQueue();
      if (!flipDuringPull) {
        store.reads.last.complete(null);
        await sync.idle();
      }
      await container
          .read(boardSettingsProviderNew.notifier)
          .toggleRawPgnMode(true);
      await pumpEventQueue();
      if (flipDuringPull) store.reads.last.complete(null);
      await sync.idle();
      expect(store.writes, [(_user, true)]);

      sync.pullAgain();
      await pumpEventQueue();
      store.reads.last.complete(false);
      await sync.idle();
      expect(_raw(container), isFalse);
      expect(store.writes, [(_user, true)]);
    }

    test(
      'after an account with no row',
      () => phoneTurnsItOff(flipDuringPull: false),
    );
    test(
      'after a flip made during the first pull',
      () => phoneTurnsItOff(flipDuringPull: true),
    );
  });

  group('the in-game switch', () {
    test('the menu row says what choosing it does', () {
      expect(rawPgnModeMenuLabel(false), 'Raw PGN: mainline only');
      expect(rawPgnModeMenuLabel(true), contains('Raw PGN off'));
    });

    test('the default is ⌥⌘P / Ctrl+Alt+P, never a bare key', () {
      final chords = defaultBoardShortcuts()[BoardActionKey.toggleRawPgn]!;
      expect(chords, hasLength(1));
      final chord = chords.single;
      expect(chord.matches(kToggleRawPgnDefaultChord), isTrue);
      expect(chord.keyId, LogicalKeyboardKey.keyP.keyId);
      expect(chord.meta && chord.crossPlatform, isTrue);
      expect(chord.alt, isTrue);
      expect(chord.shift || chord.ctrl, isFalse);
      expect(chord.labelFor(isMacOS: true), '⌥⌘P');
      expect(chord.labelFor(isMacOS: false), 'Ctrl + Alt + P');
      expect(BoardActionKey.toggleRawPgn.label, 'Toggle raw PGN mode');
      final ids = BoardActionKey.values.map((a) => a.storageId).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('the default clashes with no board, shell, browser or OS key', () {
      String describe(SingleActivator a) =>
          '${a.control ? 'ctrl+' : ''}${a.alt ? 'alt+' : ''}'
          '${a.shift ? 'shift+' : ''}${a.meta ? 'meta+' : ''}'
          '${a.trigger.keyId}';
      Set<String> resolved(KeyChord chord) => {
        for (final isMac in [true, false])
          describe(chord.toActivator(isMacOS: isMac) as SingleActivator),
      };
      final rawPgn = resolved(kToggleRawPgnDefaultChord);

      // Every other board default, on both platforms.
      for (final entry in defaultBoardShortcuts().entries) {
        if (entry.key == BoardActionKey.toggleRawPgn) continue;
        for (final chord in entry.value) {
          expect(
            rawPgn.intersection(resolved(chord)),
            isEmpty,
            reason: '${entry.key} also uses ${chord.labelFor(isMacOS: true)}',
          );
        }
      }

      SingleActivator k(
        LogicalKeyboardKey key, {
        bool control = false,
        bool meta = false,
        bool alt = false,
        bool shift = false,
      }) => SingleActivator(
        key,
        control: control,
        meta: meta,
        alt: alt,
        shift: shift,
      );
      final r = LogicalKeyboardKey.keyR;
      final p = LogicalKeyboardKey.keyP;
      final reserved = <String, SingleActivator>{
        // Browsers: reload, hard reload, Safari's reload from origin,
        // print, Firefox's private window.
        'reload (Ctrl)': k(r, control: true),
        'reload (Cmd)': k(r, meta: true),
        'hard reload (Ctrl)': k(r, control: true, shift: true),
        'hard reload (Cmd)': k(r, meta: true, shift: true),
        'Safari reload from origin': k(r, meta: true, alt: true),
        'print (Ctrl)': k(p, control: true),
        'print (Cmd)': k(p, meta: true),
        'Firefox private window (Ctrl)': k(p, control: true, shift: true),
        'Firefox private window (Cmd)': k(p, meta: true, shift: true),
        // The shell: Ctrl+P opens Players; the F family is search.
        'shell search (Cmd)': k(LogicalKeyboardKey.keyF, meta: true),
        'shell search (Ctrl)': k(LogicalKeyboardKey.keyF, control: true),
        'global search (Cmd)': k(
          LogicalKeyboardKey.keyF,
          meta: true,
          shift: true,
        ),
        'global search (Ctrl)': k(
          LogicalKeyboardKey.keyF,
          control: true,
          shift: true,
        ),
        // macOS menu bar items with ⌥⌘.
        'Hide Others': k(LogicalKeyboardKey.keyH, meta: true, alt: true),
        'Find and Replace': k(LogicalKeyboardKey.keyF, meta: true, alt: true),
      };
      for (final entry in reserved.entries) {
        expect(
          rawPgn.contains(describe(entry.value)),
          isFalse,
          reason: 'takes ${entry.key}',
        );
      }
    });

    test('the Settings tooltip names the bound key', () {
      expect(
        rawPgnModeSettingsTooltip(
          kToggleRawPgnDefaultChord.labelFor(isMacOS: true),
        ),
        'Raw PGN mode (⌥⌘P on a board)',
      );
      expect(rawPgnModeSettingsTooltip(null), 'Raw PGN mode');
    });
  });

  group('navigation in raw PGN mode', () {
    test('ladder Up/Down walks the mainline rows only', () {
      final game = ChessGame.fromPgn(
        'raw-nav',
        '1. e4 (1. d4 d5) e5 2. Nf3 (2. Nc3) Nc6 *',
      );
      final full = notationLadderVerticalPointer(
        game: game,
        activePointer: const [0],
        direction: NotationVerticalDirection.down,
      );
      expect(full, isNotNull);
      expect(full!.length, greaterThan(1), reason: 'enters the side line');

      final raw = notationLadderVerticalPointer(
        game: game,
        activePointer: const [0],
        direction: NotationVerticalDirection.down,
        mainlineOnly: true,
      );
      expect(raw, [2]);
      expect(
        notationLadderVerticalPointer(
          game: game,
          activePointer: const [3],
          direction: NotationVerticalDirection.up,
          mainlineOnly: true,
        ),
        [1],
      );
    });

    test('turning it on leaves a hidden side line for its branch point', () {
      final game = ChessGame.fromPgn(
        'raw-branch',
        '1. e4 e5 (1... c5 2. Nf3) 2. Nf3 *',
      );
      expect(rawPgnModeMainlinePointer(game, const [1]), isNull);
      expect(rawPgnModeMainlinePointer(game, const []), isNull);
      // 1... c5 is stored on 1. e4 as the alternative to its reply: it
      // branches from the position after 1. e4.
      expect(game.mainline[0].variations, hasLength(1));
      expect(rawPgnModeMainlinePointer(game, const [0, 0, 1]), [0]);

      // 1. d4 replaces 1. e4: it branches from the start.
      final first = ChessGame.fromPgn('raw-first', '1. e4 (1. d4) e5 *');
      expect(rawPgnModeMainlinePointer(first, const [0, 0, 0]), isEmpty);
      // A pointer that does not resolve is left alone.
      expect(rawPgnModeMainlinePointer(first, const [5, 0, 0]), isNull);
    });
  });
}
