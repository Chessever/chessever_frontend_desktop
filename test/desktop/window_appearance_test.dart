@TestOn('vm')
library;

import 'package:chessever/desktop/services/window_appearance.dart';
import 'package:chessever/desktop/state/appearance.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'board windows adopt the current theme and follow later changes',
    (tester) async {
      SharedPreferences.setMockInitialValues({themeModeKey: 'dark'});
      final main = ProviderContainer();
      final board = ProviderContainer();
      addTearDown(main.dispose);
      addTearDown(board.dispose);
      final messenger = tester.binding.defaultBinaryMessenger;
      const windows = MethodChannel('mixin.one/desktop_multi_window');
      const channels = MethodChannel('mixin.one/desktop_multi_window/channels');
      const current = {'windowId': 'primary', 'windowArgument': ''};
      const child = {'windowId': 'board', 'windowArgument': ''};
      var window = current;
      final registered = <String>[];
      messenger.setMockMethodCallHandler(
        windows,
        (call) async => switch (call.method) {
          'getWindowDefinition' => window,
          'getAllWindows' => [
            current,
            {'windowId': 'closed', 'windowArgument': ''},
            child,
          ],
          _ => throw MissingPluginException(),
        },
      );

      // Route real plugin channel messages between the two provider containers.
      // One stale window in the list must not stop delivery to another.
      messenger.setMockMethodCallHandler(channels, (call) async {
        final args = call.arguments as Map;
        final channel = args['channel'] as String;
        if (call.method == 'registerMethodHandler') {
          registered.add(channel);
        } else if (call.method == 'invokeMethod') {
          if (channel.endsWith('/closed')) {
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
        for (final name in registered) {
          await WindowMethodChannel(
            name,
            mode: ChannelMode.unidirectional,
          ).setMethodCallHandler(null);
        }
      });

      await initializeWindowAppearance(main, primary: true);
      // Simulate an in-memory choice newer than the secondary engine's storage.
      main.read(themeModeProvider.notifier).mirror(ThemeMode.light);
      await tester.pump(Duration.zero);
      window = child;
      await initializeWindowAppearance(board, primary: false);
      expect(board.read(themeModeProvider), ThemeMode.light);
      expect(
        (await SharedPreferences.getInstance()).getString(themeModeKey),
        'dark',
      );
      for (final choice in [
        ThemeMode.system,
        ThemeMode.dark,
        ThemeMode.light,
      ]) {
        await main.read(themeModeProvider.notifier).select(choice);
        await tester.pump(Duration.zero);
        expect(board.read(themeModeProvider), choice);
      }
    },
  );
}
