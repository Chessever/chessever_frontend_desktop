import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/state/botvinnik_chat.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_floating_button.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';

class _NoopBackend implements BotvinnikChatBackend {
  @override
  bool hasPermanentSession = true;

  @override
  Future<List<ChatConversation>> conversations() async => const [];

  @override
  Future<List<ChatMessage>> messages(String conversationId) async => const [];

  @override
  Future<ChatConversation> createConversation({
    required String locale,
    String? title,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteConversation(String id) async {}

  @override
  Future<ChatMessage> setMessageFeedback({
    required String conversationId,
    required String messageId,
    required String? feedback,
  }) => throw UnimplementedError();

  @override
  Stream<ChatStreamEvent> send({
    required String conversationId,
    required String content,
    required String locale,
    required String timezone,
    required ChatClientContext clientContext,
    ChatScreenContext? screenContext,
  }) => const Stream.empty();

  @override
  void close() {}
}

class _FixedQuota extends BotvinnikQuotaNotifier {
  @override
  Future<ChatQuotaStatus?> build() async => null;
}

class _FixedEnabled extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => true;
}

class _NoopQuotaSink implements BotvinnikQuotaSink {
  @override
  ChatQuotaStatus? get current => null;

  @override
  void set(ChatQuotaStatus quota) {}

  @override
  Future<void> refresh() async {}
}

void main() {
  group('shouldShowBotvinnikFloatingButton', () {
    test('shows on scrollable pages when enabled and dock is closed', () {
      for (final kind in [
        null,
        TabKind.tournaments,
        TabKind.events,
        TabKind.library,
        TabKind.rankings,
        TabKind.news,
        TabKind.inbox,
        TabKind.sitePage,
        TabKind.settings,
        TabKind.playerProfile,
      ]) {
        expect(
          shouldShowBotvinnikFloatingButton(
            botvinnikEnabled: true,
            dockOpen: false,
            boardFocus: false,
            activeTabKind: kind,
            activeTabInPlayGame: false,
          ),
          isTrue,
          reason: 'Expected floating button on $kind',
        );
      }
    });

    test('hides on game board screens and active Play games', () {
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: true,
          dockOpen: false,
          boardFocus: false,
          activeTabKind: TabKind.board,
          activeTabInPlayGame: false,
        ),
        isFalse,
      );
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: true,
          dockOpen: false,
          boardFocus: false,
          activeTabKind: TabKind.play,
          activeTabInPlayGame: true,
        ),
        isFalse,
      );
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: true,
          dockOpen: false,
          boardFocus: false,
          activeTabKind: TabKind.play,
          activeTabInPlayGame: false,
        ),
        isTrue,
      );
    });

    test('hides when dock is open, board focus is active, or disabled', () {
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: true,
          dockOpen: true,
          boardFocus: false,
          activeTabKind: TabKind.tournaments,
          activeTabInPlayGame: false,
        ),
        isFalse,
      );
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: true,
          dockOpen: false,
          boardFocus: true,
          activeTabKind: TabKind.tournaments,
          activeTabInPlayGame: false,
        ),
        isFalse,
      );
      expect(
        shouldShowBotvinnikFloatingButton(
          botvinnikEnabled: false,
          dockOpen: false,
          boardFocus: false,
          activeTabKind: TabKind.tournaments,
          activeTabInPlayGame: false,
        ),
        isFalse,
      );
    });
  });

  testWidgets(
    'floating button opens right-side floating chat and clicking outside minimizes it back',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final backend = _NoopBackend();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            botvinnikEnabledProvider.overrideWith(_FixedEnabled.new),
            botvinnikChatBackendProvider.overrideWithValue(backend),
            currentUserProvider.overrideWithValue(
              AppUser(id: 'user-1', createdAt: DateTime.utc(2026)),
            ),
            botvinnikQuotaProvider.overrideWith(_FixedQuota.new),
            botvinnikChatControllerProvider.overrideWith(
              (ref) => BotvinnikChatController(
                backend: backend,
                quota: _NoopQuotaSink(),
                aiConsentGranted: () async => true,
                locale: () => 'en',
                clientContext:
                    () => const ChatClientContext(
                      platform: 'macos',
                      surface: 'desktop',
                      formFactor: 'desktop',
                    ),
              ),
            ),
          ],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: const Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    SizedBox.expand(),
                    Positioned(
                      right: 24,
                      bottom: 24,
                      child: BotvinnikFloatingLauncherHost(
                        activeTabKind: TabKind.tournaments,
                        activeTabInPlayGame: false,
                        boardFocus: false,
                      ),
                    ),
                    BotvinnikDockHost(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially: floating button is visible, chat drawer is closed.
      expect(find.byKey(BotvinnikFloatingButton.buttonKey), findsOneWidget);
      expect(find.byKey(BotvinnikDockHost.drawerKey), findsNothing);

      // Tap floating button -> drawer opens on the right, floating button hides.
      await tester.tap(find.byKey(BotvinnikFloatingButton.buttonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(BotvinnikDockHost.drawerKey), findsOneWidget);
      expect(find.byKey(BotvinnikFloatingButton.buttonKey), findsNothing);
      final drawerRect = tester.getRect(
        find.byKey(BotvinnikDockHost.drawerKey),
      );
      expect(drawerRect.right, closeTo(1280, 0.5));

      // Tap outside scrim -> drawer dismisses back to the floating button.
      await tester.tapAt(const Offset(100, 400));
      await tester.pumpAndSettle();
      expect(find.byKey(BotvinnikDockHost.drawerKey), findsNothing);
      expect(find.byKey(BotvinnikFloatingButton.buttonKey), findsOneWidget);

      // Tap floating button again -> reopens cleanly.
      await tester.tap(find.byKey(BotvinnikFloatingButton.buttonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(BotvinnikDockHost.drawerKey), findsOneWidget);
    },
  );
}
