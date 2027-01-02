import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/auth/desktop_guest_gate.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/providers/guest_session_provider.dart';
import 'package:chessever/repository/local_storage/guest_session/guest_session_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final start = DateTime(2026, 9, 1, 9);
  DateTime day(int n, {int hours = 0}) =>
      start.add(Duration(days: n, hours: hours));

  group('GuestSessionState.gateAt', () {
    final fresh = GuestSessionState(startedAt: start);

    test('soft prompt from day 7 through day 27', () {
      expect(fresh.gateAt(day(7)), GuestGate.softPrompt);
      expect(fresh.gateAt(day(8)), GuestGate.softPrompt);
      expect(fresh.gateAt(day(14)), GuestGate.softPrompt);
      expect(fresh.gateAt(day(27)), GuestGate.softPrompt);
    });

    test('forced sign-up from day 28', () {
      expect(fresh.gateAt(day(28)), GuestGate.forcedSignUp);
      expect(fresh.gateAt(day(29)), GuestGate.forcedSignUp);
    });

    test('re-prompts once a full week has passed since the last prompt', () {
      final state = GuestSessionState(startedAt: start, lastPromptAt: day(7));
      expect(state.gateAt(day(14)), GuestGate.softPrompt);
      expect(state.gateAt(day(21)), GuestGate.softPrompt);
    });

    test('clock moved backwards yields none, never a crash or forced', () {
      expect(
        GuestSessionState(startedAt: day(40)).gateAt(day(0)),
        GuestGate.none,
      );
      expect(
        GuestSessionState(startedAt: day(3)).gateAt(start),
        GuestGate.none,
      );
    });

  });

  group('GuestSessionRepository stamps', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('startIfMissing never moves an existing stamp', () async {
      final repository = GuestSessionRepository();
      await repository.clear();

      expect(await repository.startIfMissing(day(0)), day(0));
      expect(await repository.startIfMissing(day(20)), day(0));
      expect((await repository.read()).startedAt, day(0));
    });

    test(
      'account upgrade clears persisted stamps before the next guest',
      () async {
        final repository = GuestSessionRepository();
        await repository.clear();
        await repository.startIfMissing(day(0));
        await repository.markPromptShown(day(7));
        final signedInContainer = ProviderContainer();
        await signedInContainer.read(guestSessionProvider.future);
        await signedInContainer
            .read(guestSessionProvider.notifier)
            .clearGuestSession();
        signedInContainer.dispose();

        final nextLaunch = ProviderContainer();
        addTearDown(nextLaunch.dispose);
        expect(
          await nextLaunch.read(guestSessionProvider.future),
          const GuestSessionState.unknown(),
        );
        expect(await repository.startIfMissing(day(40)), day(40));
        expect((await repository.read()).lastPromptAt, isNull);
      },
    );

  });

  group('reminder interruption rules', () {

  });

  group('reminder decision', () {
    test('legacy guest with no stamp gets a clock, not a lockout', () {
      expect(
        resolveDesktopGuestGateAction(
          isGuest: true,
          session: const GuestSessionState.unknown(),
          now: day(90),
        ),
        DesktopGuestGateAction.startClock,
      );
    });

    test('the Mac App Store edition reminds weekly and never locks', () {
      debugIsMacAppStoreOverride = true;
      addTearDown(() => debugIsMacAppStoreOverride = null);
      DesktopGuestGateAction at(int now, {int? prompted}) =>
          resolveDesktopGuestGateAction(
            isGuest: true,
            session: GuestSessionState(
              startedAt: start,
              lastPromptAt: prompted == null ? null : day(prompted),
            ),
            now: day(now),
          );
      expect(at(28), DesktopGuestGateAction.softPrompt);
      expect(at(400, prompted: 395), DesktopGuestGateAction.none);
      expect(at(400, prompted: 393), DesktopGuestGateAction.softPrompt);
    });

  });

  group('account identity across windows', () {
    test('a new account bumps the generation, a token refresh does not', () {
      const guest = DesktopAccountIdentity(
        userId: 'guest',
        isAnonymous: true,
        generation: 3,
      );
      expect(
        advanceDesktopAccountIdentity(
          guest,
          userId: 'guest',
          isAnonymous: true,
        ),
        same(guest),
      );
      final upgraded = advanceDesktopAccountIdentity(
        guest,
        userId: 'member',
        isAnonymous: false,
      );
      expect(upgraded.generation, 4);
      expect(upgraded.isPermanent, isTrue);
    });

    test('results that land after the account changed are rejected', () {
      const before = DesktopAccountIdentity(userId: 'guest', isAnonymous: true);
      final after = advanceDesktopAccountIdentity(
        before,
        userId: 'member',
        isAnonymous: false,
      );
      expect(
        isDesktopAccountResultCurrent(capturedGeneration: 0, current: before),
        isTrue,
      );
      expect(
        isDesktopAccountResultCurrent(capturedGeneration: 0, current: after),
        isFalse,
      );
    });

    test('a detached window marks itself stale when the main window moved', () {
      const board = DesktopAccountIdentity(userId: 'guest', isAnonymous: true);
      final stale = reconcileDetachedAccountIdentity(
        board,
        publishedUserId: 'member',
        publishedIsAnonymous: false,
      );
      expect(stale.staleSession, isTrue);
      expect(stale.userId, 'guest');
      expect(stale.generation, 1);
      expect(
        isDesktopAccountResultCurrent(capturedGeneration: 1, current: stale),
        isFalse,
      );
      expect(
        reconcileDetachedAccountIdentity(
          stale,
          publishedUserId: 'member',
          publishedIsAnonymous: false,
        ),
        same(stale),
      );
    });

  });

}
