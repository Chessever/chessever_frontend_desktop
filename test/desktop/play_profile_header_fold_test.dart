import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/play_profile_pane.dart';
import 'package:chessever/desktop/panes/inbox_pane.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_unread_anchor.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/services/play/play_elo.dart';
import 'package:chessever/desktop/services/play/play_game_analysis.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/my_prep_profile.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/theme/app_theme.dart';

import '../inbox_fakes.dart';
import 'support/phone_screenshots.dart';

/// The profile's identity row, sections and the Games filters fold away
/// while the games list scrolls (the Home fold), leaving the one-line bar
/// with the name, the section links and a search button.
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

  Future<void> pumpProfile(
    WidgetTester tester, {
    Size size = const Size(1400, 900),
    FakeInboxSource? source,
    bool offline = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inboxProvider.overrideWith(
            (ref) => InboxController(
              ownerId: inboxOwnerA,
              source: source ?? FakeInboxSource(),
              cache: FakeInboxCache(),
            )..start(),
          ),
          desktopAccountIdentityProvider.overrideWith(() => _Identity()),
          playUserProfileProvider.overrideWith((ref) async {
            if (offline) throw StateError('Ratings unavailable');
            return _profile;
          }),
          playRecentGamesProvider.overrideWith(
            (ref) async => [for (var i = 0; i < 60; i++) _game(i)],
          ),
          playAchievementsProvider.overrideWith((ref) => _Achievements()),
          playRatingHistoryProvider.overrideWith(
            (ref, tc) async => <PlayRatingPoint>[],
          ),
          myPrepPlayerIdProvider.overrideWith((ref) => _MyPrep()),
          playerWorkspaceProvider.overrideWith((ref) => _Workspace()),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: kBackgroundColor,
            body: RepaintBoundary(
              key: phoneShotKey,
              child: ColoredBox(
                color: kBackgroundColor,
                child: FTheme(
                  data: FThemes.zinc.dark,
                  child: const PlayProfilePane(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  bool hittable(WidgetTester tester, Finder finder) =>
      finder.hitTestable().evaluate().isNotEmpty;

  testWidgets('Inbox stays available if ratings cannot load', (tester) async {
    await pumpProfile(tester, offline: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inbox'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-row-$inboxIdA')), findsOneWidget);
    expect(find.textContaining('Profile could not load'), findsNothing);
  });

  for (final width in [1280.0, 375.0, 320.0]) {
    testWidgets('Inbox opens inside My profile at $width', (tester) async {
      final source = FakeInboxSource();
      source.rows[inboxOwnerA] = [inboxFixture(inboxIdA)];
      await pumpProfile(tester, size: Size(width, 800), source: source);
      await tester.pumpAndSettle();
      expect(find.byType(InboxPane, skipOffstage: false), findsNothing);
      expect(find.byType(DesktopInboxDot), findsOneWidget);
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.text('Prep'), findsOneWidget);
      expect(source.marks, isEmpty);
      await tester.tap(find.byKey(const ValueKey('inbox-row-$inboxIdA')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inbox-full-text')), findsOneWidget);
      expect(source.marks, [(inboxOwnerA, inboxIdA)]);
      expect(find.byType(DesktopInboxDot), findsNothing);
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();
      expect(find.byType(InboxPane, skipOffstage: false), findsNothing);
      expect(find.text('Record'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('the Games header folds while the list scrolls', (tester) async {
    await pumpProfile(tester);
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(find.text('60 of 60 games'), findsOneWidget);
    final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
    expect(reveal, findsNothing);

    // Drag the list itself, well below the header.
    await tester.dragFrom(const Offset(700, 700), const Offset(0, -400));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(hittable(tester, reveal), isTrue);
    // The filters are folded away; the bar offers search instead.
    final search = find.byKey(const ValueKey('collapsed-header-search'));
    expect(hittable(tester, search), isTrue);
    expect(
      hittable(tester, find.text('Search by player, opening, ECO or source')),
      isFalse,
    );

    // Search brings the header back over the list with the field focused.
    await tester.tap(search);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    final field = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(field.focusNode.hasFocus, isTrue);

    // Typing filters the list held below the header.
    await tester.enterText(find.byType(EditableText).first, 'Bot 7');
    await tester.pump();
    expect(find.textContaining('of 60 games'), findsOneWidget);
    expect(find.text('60 of 60 games'), findsNothing);
    expect(tester.takeException(), isNull);
    // Game cards read engine settings from the app database (a 4 s guard).
    await tester.pump(const Duration(seconds: 5));
  });

  // ACCOUNT_SHOTS_DIR=<dir> writes the /account Games view at the top and
  // scrolled, at desktop and phone widths.
  for (final size in const [Size(1280, 800), Size(375, 760)]) {
    testWidgets('profile Games folds at ${size.width.toInt()}px', (
      tester,
    ) async {
      final shots = Platform.environment['ACCOUNT_SHOTS_DIR'];
      if (shots != null) await tester.runAsync(loadPhoneFonts);
      await pumpProfile(tester, size: size);
      await tester.tap(find.text('Games').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      final name = '${size.width.toInt()}';
      if (shots != null) await capturePhoneShot(tester, shots, '$name-top');
      await tester.dragFrom(
        Offset(size.width / 2, size.height - 80),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      if (shots != null) {
        await capturePhoneShot(tester, shots, '$name-scrolled');
      }
      expect(
        find.byKey(const ValueKey('collapsed-header-reveal')).hitTestable(),
        findsOneWidget,
      );
      // Let the game cards' engine-settings read time out.
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('switching views opens the header again', (tester) async {
    await pumpProfile(tester);
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.dragFrom(const Offset(700, 700), const Offset(0, -400));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    final reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
    expect(hittable(tester, reveal), isTrue);

    // The bar keeps the section links: Overview from there.
    await tester.tap(find.text('Overview').hitTestable());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(reveal, findsNothing);
    expect(find.text('Record'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Game cards read engine settings from the app database (a 4 s guard).
    await tester.pump(const Duration(seconds: 5));
  });
}

PlayGameRecord _game(int i) {
  const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
  return PlayGameRecord(
    localGameKey: 'g$i',
    source: PlayGameSource.singlePlay,
    playedAt: DateTime(2026, 11, 1).add(Duration(hours: i)),
    result: i.isEven ? '1-0' : '0-1',
    endReason: 'checkmate',
    startingFen: fen,
    finalFen: fen,
    movesUci: List.filled(40, 'e2e4'),
    pgn: '',
    pgnHeaders: const {},
    metadata: const {},
    analysis: const {},
    badgeContributions: const [],
    timeCategory: 'blitz',
    humanColor: 'white',
    whiteName: 'You',
    blackName: 'Bot $i',
  );
}

final _profile = PlayUserProfile(
  displayName: 'Berkay Can',
  avatarSeed: 'berkay',
  achievementPoints: 30,
  createdAt: DateTime(2026, 5, 13),
  lastGameAt: DateTime(2026, 11, 2),
  ratings: const {
    RatedTimeControl.classical: PlayRatingStats.initial,
    RatedTimeControl.rapid: PlayRatingStats.initial,
    RatedTimeControl.blitz: PlayRatingStats.initial,
    RatedTimeControl.bullet: PlayRatingStats.initial,
  },
);

class _Identity extends DesktopAccountIdentityNotifier {
  @override
  DesktopAccountIdentity build() =>
      const DesktopAccountIdentity(userId: 'signed-in');
}

class _MyPrep extends StateNotifier<AsyncValue<String?>>
    implements MyPrepPlayerIdNotifier {
  _MyPrep() : super(const AsyncValue.data(null));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Workspace extends StateNotifier<PlayerWorkspaceState>
    implements PlayerWorkspaceNotifier {
  _Workspace() : super(const PlayerWorkspaceState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
