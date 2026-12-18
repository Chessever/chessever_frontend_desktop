import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/my_likes_provider.dart';
import 'package:chessever/desktop/widgets/desktop_date_gate_prompt.dart';
import 'package:chessever/desktop/widgets/library/my_likes/like_tags_dialog.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/liked_games/liked_analyses_query.dart';
import 'package:chessever/repository/liked_games/liked_games_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

typedef _Player = (String, String, int);
const _carlsen = ('Magnus Carlsen', 'NOR', 2831);
const _caruana = ('Fabiano Caruana', 'USA', 2792);
const _gukesh = ('Gukesh D', 'IND', 2783);
const _nakamura = ('Hikaru Nakamura', 'USA', 2802);

SavedAnalysis _game(
  String id,
  DateTime liked,
  _Player white,
  _Player black,
  String result,
  String event,
  String eco,
  List<String> tags,
) {
  final pgn =
      '[White "${white.$1}"]\n[Black "${black.$1}"]\n'
      '[WhiteFed "${white.$2}"]\n[BlackFed "${black.$2}"]\n'
      '[WhiteElo "${white.$3}"]\n[BlackElo "${black.$3}"]\n'
      '[WhiteTitle "GM"]\n[BlackTitle "GM"]\n[Date "2026.06.03"]\n'
      '[Event "$event"]\n[ECO "$eco"]\n[Result "$result"]\n\n1. e4 e5 $result';
  return SavedAnalysis(
    id: id,
    userId: 'player',
    folderId: 'likes',
    title: '${white.$1} vs ${black.$1}',
    sourceGameId: 'game-$id',
    chessGame: ChessGame.fromPgn(id, pgn),
    analysisState: const {},
    variationComments: const {},
    lastViewedPosition: -1,
    tags: tags,
    isFavorite: false,
    createdAt: liked,
    updatedAt: liked,
  );
}

List<SavedAnalysis> _samples() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  final yesterday = today.subtract(const Duration(days: 1));
  return [
    _game('a', today, _carlsen, _caruana, '1-0', 'Norway Chess', 'C67', [
      'Endgame',
      'Trap',
    ]),
    _game('b', today, _gukesh, _nakamura, '1/2-1/2', 'Norway Chess', 'D37', [
      'Opening',
    ]),
    _game(
      'c',
      yesterday,
      _caruana,
      _nakamura,
      '0-1',
      'Grand Chess Tour',
      'C44',
      ['Sacrifice'],
    ),
    _game(
      'd',
      yesterday,
      _carlsen,
      _gukesh,
      '1-0',
      'World Blitz Championship',
      'B90',
      ['Endgame'],
    ),
  ];
}

class _Likes extends LikedGamesNotifier {
  _Likes(this.initial);
  final List<SavedAnalysis> initial;

  @override
  Future<List<SavedAnalysis>> build() async => initial;

  @override
  Future<bool> setTagsForLikeId(String likeId, List<String> tags) async {
    state = AsyncData([
      for (final game in state.requireValue)
        if (game.sourceGameId == likeId) game.copyWith(tags: tags) else game,
    ]);
    return true;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 760),
  List<SavedAnalysis>? samples,
  VoidCallback? onBack,
  MyLikesOpenCallback? onOpen,
  bool premium = true,
  bool responsiveWeb = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final likes = _Likes(samples ?? _samples());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        likedGamesProvider.overrideWith(() => likes),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(SubscriptionState(isSubscribed: premium)),
        ),
        desktopEntitlementProvider.overrideWithValue(
          const DesktopEntitlementSnapshot(accountId: 'player'),
        ),
        myLikesRowsProvider.overrideWith((ref) async {
          final query = ref.watch(myLikesQueryProvider);
          final games = await ref.watch(likedGamesProvider.future);
          return [
            for (final game in games)
              if (game.title.toLowerCase().contains(
                    query.search.toLowerCase(),
                  ) &&
                  (query.tags.isEmpty || game.tags.any(query.tags.contains)) &&
                  (query.result != LikedGamesResultFilter.draw ||
                      game.chessGame.metadata['Result'] == '1/2-1/2'))
                game,
          ];
        }),
      ],
      child: MaterialApp(
        builder:
            (_, child) => RepaintBoundary(
              key: phoneShotKey,
              child: FTheme(
                data: FThemes.zinc.dark,
                child: FToaster(child: child!),
              ),
            ),
        theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: Colors.black),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return CompactWebLayout(
              enabled: responsiveWeb,
              child: Scaffold(
                body: MyLikesView(
                  onPhoneBack: onBack,
                  onOpen: onOpen ?? (_, __, {newWindow = false}) {},
                  databaseTargets: [
                    LibraryFolder(
                      id: 'one',
                      userId: 'player',
                      name: 'Study',
                      color: '',
                      icon: '',
                      orderIndex: 0,
                      createdAt: DateTime(2026),
                      updatedAt: DateTime(2026),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(MyLikesView)));
}

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is PhoneEventButton && widget.label == label,
);
Finder _tag(String label) => find.byWidgetPredicate(
  (widget) => widget is PhoneLibraryTagFilter && widget.label == label,
);
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  // Let the forui tap feedback timer complete even for a no-op callback.
  await tester.pump(const Duration(milliseconds: 220));
  await tester.pumpAndSettle();
}

void main() {
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  setUpAll(loadPhoneFonts);
  Future<void> shot(WidgetTester tester, String name) async {
    if (shots != null) await capturePhoneShot(tester, shots, name);
  }

  testWidgets(
    'phone archive keeps folds when searching, and Back closes search before leaving',
    (tester) async {
      int backs = 0;
      final c = await _pump(tester, onBack: () => backs++);
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(4));
      expect(find.text('Today • 2 games'), findsOneWidget);
      expect(find.text('Yesterday • 2 games'), findsOneWidget);
      await shot(tester, 'mylikes');
      await _tap(tester, find.text('Today • 2 games'));
      expect(find.byKey(const ValueKey('mylikes_a')), findsNothing);
      await shot(tester, 'mylikes-folded');
      await _tap(tester, find.byKey(const ValueKey('event-search')));
      await tester.enterText(find.byType(TextField), 'Carlsen');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
      expect(c.read(myLikesQueryProvider).search, 'Carlsen');
      expect(find.byKey(const ValueKey('mylikes_a')), findsOneWidget);
      expect(find.byKey(const ValueKey('mylikes_b')), findsNothing);
      await shot(tester, 'mylikes-search');
      await _tap(tester, _button('Close search'));
      expect(c.read(myLikesQueryProvider).search, isEmpty);
      expect(find.byKey(const ValueKey('mylikes_a')), findsNothing);
      expect(backs, 0);
      await _tap(tester, _button('Back'));
      expect(backs, 1);
    },
  );

  testWidgets(
    'single taps open only likes matching the tag, filters operate on the same result',
    (tester) async {
      List<String> opened = [];
      final c = await _pump(
        tester,
        onOpen: (game, order, {newWindow = false}) {
          opened = [game.id, ...order.map((item) => item.id)];
        },
      );
      await _tap(tester, _tag('Endgame'));
      expect(c.read(myLikesQueryProvider).tags, {'Endgame'});
      await shot(tester, 'mylikes-tag');
      await _tap(tester, find.byKey(const ValueKey('mylikes_a')));
      expect(opened, ['a', 'a', 'd']);
      await _tap(tester, _button('Filter games'));
      await _tap(tester, find.text('Draw'));
      await _tap(tester, find.text('Apply'));
      expect(c.read(myLikesQueryProvider).result, LikedGamesResultFilter.draw);
      expect(find.text('No likes match'), findsOneWidget);
      await _tap(tester, find.text('Clear all'));
      expect(c.read(myLikesQueryProvider).isNarrowed, isFalse);
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(4));
    },
  );

  testWidgets(
    'filtering while searching and clearing preserves the other choice',
    (tester) async {
      final c = await _pump(tester);
      await _tap(tester, _button('Filter games'));
      await _tap(tester, find.text('Draw'));
      await shot(tester, 'mylikes-filter');
      await _tap(tester, find.text('Apply'));
      expect(find.byType(PhoneLibraryGameCard), findsOneWidget);
      await shot(tester, 'mylikes-draw');
      await _tap(tester, find.byKey(const ValueKey('event-search')));
      await tester.enterText(find.byType(TextField), 'Gukesh');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await _tap(tester, _button('Filter games (1)'));
      await _tap(tester, find.text('Reset'));
      await _tap(tester, find.text('Apply'));
      expect(c.read(myLikesQueryProvider).result, LikedGamesResultFilter.any);
      expect(c.read(myLikesQueryProvider).search, 'Gukesh');
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(2));
    },
  );

  testWidgets(
    'long press offers actions, tag edits propagate, and archive options include Most liked',
    (tester) async {
      final c = await _pump(tester);
      await tester.longPress(find.byKey(const ValueKey('mylikes_a')));
      await tester.pumpAndSettle();
      expect(find.text('Save a copy to database'), findsOneWidget);
      expect(find.text('Move to database'), findsOneWidget);
      expect(find.text('Remove like'), findsOneWidget);
      await shot(tester, 'mylikes-more');
      await _tap(tester, find.text('Edit tags'));
      await shot(tester, 'mylikes-tags');
      await _tap(
        tester,
        find.byWidgetPredicate(
          (widget) => widget is LikeTagToggle && widget.tag.label == 'Opening',
        ),
      );
      expect(c.read(likedGameTagsProvider('game-a')), contains('Opening'));
      await _tap(tester, find.text('Done'));
      await _tap(tester, _button('My Likes options'));
      expect(find.text('Most liked'), findsOneWidget);
      expect(find.text('Export PGN'), findsOneWidget);
      await shot(tester, 'mylikes-options');
    },
  );

  testWidgets('empty likes on a phone show touch help and no search', (
    tester,
  ) async {
    await _pump(tester, samples: []);
    expect(find.text('No likes yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('event-search')), findsNothing);
    expect(find.textContaining('Right-click'), findsNothing);
    await shot(tester, 'mylikes-empty');
  });

  testWidgets(
    'locked entries remain listed but cannot enter board navigation',
    (tester) async {
      final games = _samples();
      final old = games.last.copyWith(createdAt: DateTime(2021));
      final opened = <String>[];
      await _pump(
        tester,
        samples: [games.first, old],
        premium: false,
        onOpen: (game, order, {newWindow = false}) {
          opened.addAll(order.map((item) => item.id));
        },
      );
      await _tap(tester, find.byKey(const ValueKey('mylikes_a')));
      expect(opened, ['a']);
      await _tap(tester, find.byKey(const ValueKey('mylikes_d')));
      expect(find.byType(DesktopDateGateDialog), findsOneWidget);
      expect(opened, ['a']);
    },
  );

  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets(
      'sort and filter sheet fits $size and explicit sorting hides days',
      (tester) async {
        final c = await _pump(tester, size: size);
        await _tap(tester, _button('Filter games'));
        await tester.ensureVisible(find.text('Average rating'));
        await _tap(tester, find.text('Average rating'));
        await tester.ensureVisible(find.text('Apply'));
        await _tap(tester, find.text('Apply'));
        expect(c.read(myLikesQueryProvider).sort, LikedGamesSort.ratingHighest);
        expect(find.textContaining('Today •'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'desktop shows dates inline and can fold days without hiding flat rows',
    (tester) async {
      await _pump(tester, size: const Size(1200, 800));
      expect(find.text('Today'), findsNWidgets(2));
      await _tap(tester, find.text('Group by day'));
      expect(find.text('Today'), findsOneWidget);
      await _tap(tester, find.text('Today'));
      expect(find.text('D37'), findsNothing);
      await _tap(tester, find.text('Group by day'));
      expect(find.text('D37'), findsOneWidget);
      expect(find.text('Today'), findsNWidgets(2));
    },
  );

  testWidgets('a narrow library keeps selected tags visible when folded', (
    tester,
  ) async {
    final c = await _pump(tester, size: const Size(760, 760));
    expect(find.text('White / Black'), findsOneWidget);
    await _tap(tester, find.text('More tags'));
    await _tap(tester, find.text('Sacrifice').first);
    expect(c.read(myLikesQueryProvider).tags, {'Sacrifice'});
    await _tap(tester, find.text('Fewer tags'));
    expect(find.text('Sacrifice'), findsNWidgets(2));
    expect(find.text('1 of 4'), findsOneWidget);
    await _tap(tester, find.text('Clear all'));
    expect(c.read(myLikesQueryProvider).isNarrowed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop table adapts when the library sidebars leave 480 pixels',
    (tester) async {
      await _pump(tester, size: const Size(480, 720), responsiveWeb: false);
      expect(find.text('White / Black'), findsOneWidget);
      expect(find.text('C67'), findsOneWidget);
      await _tap(tester, find.text('More tags'));
      expect(find.text('Norway Chess'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wide view keeps its table and toolbar', (tester) async {
    await _pump(tester, size: const Size(1440, 900));
    expect(find.byType(PhoneLibraryGameCard), findsNothing);
    expect(find.byType(PhoneEventButton), findsNothing);
    expect(find.text('My Likes'), findsOneWidget);
    expect(find.text('Most liked'), findsOneWidget);
  });

  // Trello #1540: production like NzSP6jOR, whose PGN Event is the Lichess
  // pairing label and whose tournament is only in BroadcastName.
  testWidgets('a liked game names its tournament, not the pairing label', (
    tester,
  ) async {
    final liked = DateTime.now();
    const pgn =
        '[Event "Round 4: Flores, Diego - Oro, Faustino"]\n'
        '[Site "https://lichess.org/broadcast/magistral-szmetan-giardelli-2026/round-4/tk75dUxA/NzSP6jOR"]\n'
        '[Date "2026.12.13"]\n[Round "4.5"]\n'
        '[White "Flores, Diego"]\n[Black "Oro, Faustino"]\n'
        '[Result "1/2-1/2"]\n'
        '[BroadcastName "Magistral Szmetan-Giardelli 2026"]\n\n'
        '1. e4 e5 1/2-1/2';
    final like = SavedAnalysis(
      id: 'flores-oro',
      userId: 'player',
      folderId: 'likes',
      title: 'Flores, Diego vs Oro, Faustino',
      sourceGameId: 'NzSP6jOR',
      chessGame: ChessGame.fromPgn('flores-oro', pgn),
      analysisState: const {},
      variationComments: const {},
      lastViewedPosition: -1,
      tags: const [],
      isFavorite: false,
      createdAt: liked,
      updatedAt: liked,
    );
    await _pump(tester, size: const Size(1440, 900), samples: [like]);
    expect(find.text('Magistral Szmetan-Giardelli 2026'), findsOneWidget);
    expect(find.text('Round 4: Flores, Diego - Oro, Faustino'), findsNothing);
  });
}
