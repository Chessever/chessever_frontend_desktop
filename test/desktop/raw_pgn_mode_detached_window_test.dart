@TestOn('vm')
library;

import 'dart:async';

import 'package:chessever/desktop/desktop_board_window_app.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/raw_pgn_mode_window_link.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/state/raw_pgn_mode_sync.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = '11111111-2222-4333-8444-555555555555';

/// One account behind both windows.
class _Account implements RawPgnModeAccountStore {
  bool? value = false;
  final writes = <bool>[];
  bool offline = false;

  @override
  Future<bool?> read(String userId) async =>
      offline ? throw StateError('offline') : value;

  @override
  Future<void> write(String userId, bool next) async {
    if (offline) throw StateError('offline');
    writes.add(next);
    value = next;
  }
}

class _Identity extends DesktopAccountIdentityNotifier {
  _Identity(this.stale);

  final bool stale;

  @override
  DesktopAccountIdentity build() =>
      DesktopAccountIdentity(userId: _user, generation: 1, staleSession: stale);
}

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();

  @override
  Future<void> toggleRawPgnMode(bool value) async {
    state = AsyncData(state.requireValue.copyWith(rawPgnMode: value));
  }
}

ProviderContainer _window(
  _Account account,
  DesktopWindowRole role, {
  bool stale = false,
}) {
  final container = ProviderContainer(
    overrides: [
      desktopWindowRoleProvider.overrideWithValue(role),
      rawPgnModeAccountStoreProvider.overrideWithValue(account),
      boardSettingsProviderNew.overrideWith(_Settings.new),
      desktopAccountIdentityProvider.overrideWith(() => _Identity(stale)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

bool? _raw(ProviderContainer container) =>
    container.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Future<void> _open(WidgetTester tester, ProviderContainer container) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1500, 1100);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DesktopBoardWindowApp(
        payload: DesktopBoardWindowPayload(
          title: 'Board',
          kind: TabKind.smartGames,
        ),
        tabId: 'board-window',
        browserWindow: true,
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  /// Carries window channel messages to the handlers registered here.
  void connectWindows(WidgetTester tester) {
    const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channels, (call) async {
      if (call.method != 'invokeMethod') return null;
      final result = await messenger.handlePlatformMessage(
        channels.name,
        channels.codec.encodeMethodCall(
          MethodCall('methodCall', call.arguments),
        ),
        null,
      );
      return channels.codec.decodeEnvelope(result!);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channels, null));
  }

  testWidgets('a flip in a detached board window reaches the account and the '
      'main window', (tester) async {
    connectWindows(tester);
    final account = _Account();
    final main = _window(account, DesktopWindowRole.main);
    await main.read(boardSettingsProviderNew.future);
    main.read(rawPgnModeSyncProvider);
    await listenForRawPgnModeFlips(
      (reader, value) => takeRawPgnModeFlip(main, reader, value),
      onSettle: () => settleRawPgnMode(main),
    );
    final board = _window(account, DesktopWindowRole.detached);
    await _open(tester, board);

    await board.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(true);
    await _settle(tester);
    expect(account.writes, isNotEmpty);
    expect(account.writes, everyElement(isTrue));
    expect(_raw(main), isTrue);

    // Offline, and the board window closes: the main window still sends it.
    account.offline = true;
    await board.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(false);
    await _settle(tester);
    expect(account.value, isTrue);
    account.offline = false;
    // The app comes back: the main window sends it before the board window
    // reads, so neither shows the value from before.
    unawaited(
      repullRawPgnMode(board.read(rawPgnModeSyncProvider), detached: true),
    );
    await _settle(tester);
    expect(account.value, isFalse);
    expect(_raw(board), isFalse);
    expect(_raw(main), isFalse);
    // It was the main window's to send. The board window does not send it
    // again over a newer choice.
    account.value = true;
    unawaited(
      repullRawPgnMode(board.read(rawPgnModeSyncProvider), detached: true),
    );
    await _settle(tester);
    expect(account.value, isTrue);
    expect(_raw(board), isTrue);
    expect(_raw(main), isTrue);

    // Offline again, and this time the board window closes.
    account.offline = true;
    await board.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(false);
    await _settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    account.offline = false;
    main.read(rawPgnModeSyncProvider).pullAgain();
    await _settle(tester);
    expect(_raw(main), isFalse);
    expect(account.value, isFalse);

    // Another reader's window is not followed.
    takeRawPgnModeFlip(main, 'someone-else', true);
    await _settle(tester);
    expect(_raw(main), isFalse);
  });

  testWidgets('a superseded board window writes to no account', (tester) async {
    connectWindows(tester);
    final account = _Account();
    final board = _window(account, DesktopWindowRole.detached, stale: true);
    await _open(tester, board);
    await board.read(boardSettingsProviderNew.notifier).toggleRawPgnMode(true);
    await _settle(tester);
    expect(_raw(board), isTrue);
    expect(account.writes, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
