import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/play_profile_pane.dart';
import 'package:chessever/desktop/services/auth/desktop_guest_upgrade.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/widgets/desktop_profile_sign_in.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/player_links_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_apple_button.dart';
import 'package:chessever/desktop/widgets/sign_in_with_google_button.dart';
import 'package:chessever/theme/app_theme.dart';

void main() {
  setUpAll(() async {
    final font = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
    for (final weight in ['Regular', 'SemiBold', 'Bold', 'Black']) {
      font.addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
      );
    }
    await font.load();
  });

  testWidgets('player links are loaded on sign-in and removed on sign-out', (
    tester,
  ) async {
    final identity = _Identity();
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopAccountIdentityProvider.overrideWith(() => identity),
          playerLinksProvider.overrideWith((ref, key) async {
            reads++;
            return [
              (
                provider: 'lichess',
                label: 'Member handle',
                url: Uri.https('lichess.org', '/@/example'),
              ),
            ];
          }),
        ],
        child: _app(
          const Center(child: PlayerLinksButton(name: 'Player', fideId: 123)),
        ),
      ),
    );
    await tester.tap(find.byType(PlayerLinksButton));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDialogButton), findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byType(DesktopDialogButton).at(i));
      await tester.pumpAndSettle();
      expect(find.byType(SignInWithGoogleButton), findsOneWidget);
      expect(find.byType(SignInWithAppleButton), findsOneWidget);
      if (i == 0) {
        Navigator.of(tester.element(find.byType(SignInWithGoogleButton))).pop();
        await tester.pumpAndSettle();
      }
    }
    expect(reads, 0);
    identity.setPermanent();
    await tester.pumpAndSettle();
    expect(find.text('Member handle'), findsOneWidget);
    identity.signOut();
    await tester.pumpAndSettle();
    expect(find.text('Member handle'), findsNothing);
    expect(find.byType(DesktopDialogButton), findsNWidgets(2));
    expect(reads, 1);
  });

  testWidgets('guest sign-in is immediate and survives a profile load error', (
    tester,
  ) async {
    final profile = Completer<PlayUserProfile>();
    await _pumpProfile(tester, profile: profile.future);

    expect(find.text('Sign in with Google').hitTestable(), findsOneWidget);
    expect(find.text('Sign in with Apple').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byType(DesktopProfileSignIn)).dy, 0);

    profile.completeError(StateError('Profile unavailable'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Sign in with Google').hitTestable(), findsOneWidget);
    expect(find.text('Sign in with Apple').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'permanent sign-in removes the prompt without reopening the tab',
    (tester) async {
      final identity = _Identity();
      await _pumpProfile(
        tester,
        profile: Completer<PlayUserProfile>().future,
        identity: identity,
      );
      expect(find.byType(DesktopProfileSignIn), findsOneWidget);

      identity.setPermanent();
      await tester.pump();

      expect(find.byType(DesktopProfileSignIn), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'both provider buttons respond to clicks and keyboard activation',
    (tester) async {
      final selected = <DesktopAccountProvider>[];
      await tester.pumpWidget(
        _app(DesktopProfileSignIn(onSignIn: selected.add)),
      );
      await tester.tap(find.text('Sign in with Google'));
      await tester.tap(find.text('Sign in with Apple'));
      await tester.pumpAndSettle();
      expect(selected, [
        DesktopAccountProvider.google,
        DesktopAccountProvider.apple,
      ]);

      // The provider surface activates on the app's own ActivateIntent; it
      // adds no shortcut map that could shadow the shell's Cmd/Ctrl+Shift+F
      // global search shortcut.
      Focus.of(tester.element(find.text('Sign in with Google'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selected.last, DesktopAccountProvider.google);
      expect(selected.length, 3);
    },
  );

  testWidgets(
    'in-flight sign-in disables both choices and announces progress',
    (tester) async {
      await tester.pumpWidget(
        _app(
          DesktopProfileSignIn(
            busyProvider: DesktopAccountProvider.google,
            onSignIn: (_) => fail('A second sign-in must not start'),
          ),
        ),
      );
      expect(find.text('Signing in…'), findsOneWidget);
      expect(
        find.textContaining('Finish signing in with Google'),
        findsOneWidget,
      );
      expect(_onPressedOfBoth(tester), [isNull, isNull]);
    },
  );

  testWidgets('failed sign-in shows retry feedback with both choices enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        DesktopProfileSignIn(error: 'Sign-in was cancelled.', onSignIn: (_) {}),
      ),
    );
    expect(find.text('Sign-in was cancelled.'), findsOneWidget);
    expect(_onPressedOfBoth(tester), [isNotNull, isNotNull]);
  });
}

Future<void> _pumpProfile(
  WidgetTester tester, {
  required Future<PlayUserProfile> profile,
  _Identity? identity,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        desktopAccountIdentityProvider.overrideWith(
          () => identity ?? _Identity(),
        ),
        playUserProfileProvider.overrideWith((ref) => profile),
        playRecentGamesProvider.overrideWith((ref) async => []),
        playAchievementsProvider.overrideWith((ref) => _Achievements()),
      ],
      child: _app(const PlayProfilePane(), textScale: textScale),
    ),
  );
  await tester.pump();
}

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
  theme: ThemeData(fontFamily: 'Geist'),
  builder:
      (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
  home: Scaffold(
    backgroundColor: kBackgroundColor,
    body: FTheme(data: FThemes.zinc.dark, child: child),
  ),
);

class _Identity extends DesktopAccountIdentityNotifier {
  @override
  DesktopAccountIdentity build() =>
      const DesktopAccountIdentity(userId: 'guest', isAnonymous: true);

  void signOut() => state = const DesktopAccountIdentity(generation: 2);

  void setPermanent() {
    state = const DesktopAccountIdentity(userId: 'signed-in');
  }
}

class _Achievements extends StateNotifier<PlayAchievementsState>
    implements PlayAchievementsNotifier {
  _Achievements()
    : super(
        const PlayAchievementsState(
          stats: PlayAchievementStats(),
          unlocked: {},
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The tap handlers of the Google and Apple buttons, in that order.
List<VoidCallback?> _onPressedOfBoth(WidgetTester tester) => [
  tester
      .widget<SignInWithGoogleButton>(find.byType(SignInWithGoogleButton))
      .onPressed,
  tester
      .widget<SignInWithAppleButton>(find.byType(SignInWithAppleButton))
      .onPressed,
];
