@TestOn('vm')
library;

import 'package:chessever/desktop/services/toby_window_link.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/desktop/state/toby_enabled.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Account implements TobyAccountStore {
  bool? value;

  final writes = <(String, bool)>[];
  bool offline = false;

  @override
  Future<bool?> read(String userId) async =>
      offline ? throw StateError('offline') : value;

  @override
  Future<void> write(String userId, bool next) async {
    if (offline) throw StateError('offline');
    writes.add((userId, next));
    value = next;
  }
}

class _Identity extends DesktopAccountIdentityNotifier {
  _Identity(this.user, this.stale);
  final String user;
  final bool stale;

  @override
  DesktopAccountIdentity build() =>
      DesktopAccountIdentity(userId: user, generation: 1, staleSession: stale);
}

void main() {
  testWidgets('Toby is the same in the main window and every board window', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(const {});
    final account = _Account();
    ProviderContainer window({
      String user = 'ann',
      bool stale = false,
      bool main = false,
    }) {
      final container = ProviderContainer(
        overrides: [
          tobyAccountStoreProvider.overrideWithValue(account),
          if (!main)
            desktopWindowRoleProvider.overrideWithValue(
              DesktopWindowRole.detached,
            ),
          desktopAccountIdentityProvider.overrideWith(
            () => _Identity(user, stale),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final messenger = tester.binding.defaultBinaryMessenger;
    const windows = MethodChannel('mixin.one/desktop_multi_window');
    const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
    Map<String, String> definition(String id) => {
      'windowId': id,
      'windowArgument': '',
    };
    var current = 'primary';
    final registered = <String>[];
    messenger.setMockMethodCallHandler(
      windows,
      (call) async => switch (call.method) {
        'getWindowDefinition' => definition(current),
        'getAllWindows' => [
          for (final id in ['primary', 'closed', 'one', 'two', 'old', 'bob'])
            definition(id),
        ],
        _ => throw MissingPluginException(),
      },
    );
    messenger.setMockMethodCallHandler(channels, (call) async {
      final args = call.arguments as Map;
      final channel = args['channel'] as String;
      if (call.method == 'registerMethodHandler') {
        registered.add(channel);
      } else if (call.method == 'invokeMethod') {
        if (!registered.contains(channel)) {
          throw PlatformException(code: 'CHANNEL_UNREGISTERED');
        }
        final result = await messenger.handlePlatformMessage(
          channels.name,
          channels.codec.encodeMethodCall(MethodCall('methodCall', args)),
          null,
        );
        return channels.codec.decodeEnvelope(result!);
      }
      return null;
    });
    addTearDown(() async {
      for (final name in registered.toList()) {
        await WindowMethodChannel(
          name,
          mode: ChannelMode.unidirectional,
        ).setMethodCallHandler(null);
      }
    });

    final main = window(main: true);
    await initializeWindowToby(main, primary: true);
    main.read(tobyEnabledProvider.notifier).set(false);
    await tester.pump();

    Future<ProviderContainer> open(
      String id, {
      String user = 'ann',
      bool stale = false,
    }) async {
      current = id;
      final container = window(user: user, stale: stale);
      await initializeWindowToby(container, primary: false);
      await tester.pump();
      await container.read(tobyEnabledProvider.notifier).idle();
      return container;
    }

    final one = await open('one');
    final two = await open('two');
    final old = await open('old', stale: true);
    // A new window opens with the switch as it is now.
    expect(one.read(tobyEnabledProvider), isFalse);

    main.read(tobyEnabledProvider.notifier).set(true);
    await tester.pump();
    expect(one.read(tobyEnabledProvider), isTrue);
    expect(two.read(tobyEnabledProvider), isTrue);

    one.read(tobyEnabledProvider.notifier).set(false);
    await tester.pump();
    expect(main.read(tobyEnabledProvider), isFalse);
    expect(two.read(tobyEnabledProvider), isFalse);
    expect(account.value, isFalse);

    // Offline in a board window that then closes: the main window sends it.
    account
      ..offline = true
      ..value = false;
    two.read(tobyEnabledProvider.notifier).set(true);
    await tester.pump();
    account.offline = false;
    main.read(tobyEnabledProvider.notifier).pullAgain();
    await tester.pump();
    await main.read(tobyEnabledProvider.notifier).idle();
    expect(account.value, isTrue);
    expect(main.read(tobyEnabledProvider), isTrue);
    main.read(tobyEnabledProvider.notifier).set(false);
    await tester.pump();

    // Nor does a window of another reader follow or change it.
    final bob = await open('bob', user: 'bob');
    expect(bob.read(tobyEnabledProvider), isFalse);
    account.writes.clear();
    bob.read(tobyEnabledProvider.notifier).set(true);
    await tester.pump();
    expect(main.read(tobyEnabledProvider), isFalse);
    expect(account.writes, [('bob', true)]);
    account.value = false;

    // A window left on a signed-out account changes nobody else's switch.
    old.read(tobyEnabledProvider.notifier).set(true);
    await tester.pump();
    expect(main.read(tobyEnabledProvider), isFalse);
    expect(account.value, isFalse);

    // The phone turned Toby on since the main window last looked. Opening a
    // board window takes that value and writes nothing.
    account
      ..value = true
      ..writes.clear();
    final late = await open('one');
    expect(late.read(tobyEnabledProvider), isTrue);
    expect(account.writes, isEmpty);
    expect(account.value, isTrue);
  });
}
