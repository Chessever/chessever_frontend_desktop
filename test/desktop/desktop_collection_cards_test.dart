import 'package:chessever/desktop/widgets/desktop_collection_cards.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Home v3's Discovery entries, in grid order.
const _titles = [
  'Favorites',
  'Countrymen',
  'Collections',
  'Likes',
  'News',
  'Reports',
  'Miniatures',
];

const _art = {
  'Collections': 'assets/pngs/hub_collections_simple.webp',
  'Likes': 'assets/pngs/hub_most_liked_icon.webp',
  'News': 'assets/pngs/hub_news_simple.webp',
  'Reports': 'assets/pngs/hub_reports_simple.webp',
  'Miniatures': 'assets/pngs/hub_miniatures_icon.webp',
};

class _Taps {
  final counts = <String, int>{};
  PremiumGamesType? smart;

  void hit(String key) => counts[key] = (counts[key] ?? 0) + 1;

  DesktopDiscoveryActions get actions => DesktopDiscoveryActions(
    onFavoritesTap: () => hit('Favorites'),
    onCountrymenTap: () => hit('Countrymen'),
    onCollectionsTap: () => hit('Collections'),
    onLikesTap: () => hit('Likes'),
    onNewsTap: () => hit('News'),
    onReportsTap: () => hit('Reports'),
    onSmartCollectionTap: (type) {
      smart = type;
      hit('Miniatures');
    },
  );
}

Widget _harness(Widget child, {double width = 1200}) {
  return ProviderScope(
    overrides: [
      favoritePlayersProviderNew.overrideWith(_TestFavoritePlayersNotifier.new),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          );
        },
      ),
    ),
  );
}

Finder _tile(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(DesktopTappable));

void main() {
  testWidgets('Discovery is a four-by-two grid with Favorites two rows tall', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final taps = _Taps();
    await tester.pumpWidget(
      _harness(DesktopCollectionCards(actions: taps.actions)),
    );
    await tester.pump(const Duration(milliseconds: 300));

    for (final title in _titles) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Events'), findsNothing);
    final size = tester.getSize(_tile('Countrymen'));
    expect(size.height, kDiscoveryTileHeight);
    for (final title in _titles.skip(1)) {
      expect(tester.getSize(_tile(title)), size, reason: title);
    }
    // Favorites: one column wide, two rows tall.
    expect(
      tester.getSize(_tile('Favorites')),
      Size(size.width, kDiscoveryTileHeight * 2 + kDiscoveryTileGap),
    );
    final top = tester.getTopLeft(_tile('Favorites')).dy;
    final left = tester.getTopLeft(_tile('Favorites')).dx;
    final step = size.width + kDiscoveryTileGap;
    // Countrymen..Likes on row one, News..Miniatures on row two, beside it
    // on the same column lines.
    const rowOne = ['Countrymen', 'Collections', 'Likes'];
    const rowTwo = ['News', 'Reports', 'Miniatures'];
    for (var i = 0; i < 3; i++) {
      final a = tester.getTopLeft(_tile(rowOne[i]));
      final b = tester.getTopLeft(_tile(rowTwo[i]));
      expect(a.dx, closeTo(left + step * (i + 1), 0.01), reason: rowOne[i]);
      expect(b.dx, closeTo(a.dx, 0.01), reason: rowTwo[i]);
      expect(a.dy, top, reason: rowOne[i]);
      expect(
        b.dy,
        top + kDiscoveryTileHeight + kDiscoveryTileGap,
        reason: rowTwo[i],
      );
    }
    expect(
      desktopDiscoveryGridHeight(1200),
      kDiscoveryTileHeight * 2 + kDiscoveryTileGap + kDiscoveryGridBottomGap,
    );

    // Each illustrated tile carries the phone tile's art.
    for (final entry in _art.entries) {
      expect(
        find.descendant(
          of: _tile(entry.key),
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Image) return false;
            var image = widget.image;
            if (image is ResizeImage) image = image.imageProvider;
            return image is AssetImage && image.assetName == entry.value;
          }),
        ),
        findsOneWidget,
        reason: entry.key,
      );
    }

    for (final title in _titles) {
      await tester.tap(find.text(title));
      await tester.pump(const Duration(milliseconds: 200));
    }
    for (final title in _titles) {
      expect(taps.counts[title], 1, reason: title);
    }
    expect(taps.smart, PremiumGamesType.miniatures);
  });

  testWidgets('tiles open from the keyboard', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final taps = _Taps();
    await tester.pumpWidget(
      _harness(DesktopCollectionCards(actions: taps.actions)),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps.counts.values.fold<int>(0, (a, b) => a + b), 1);
  });

  testWidgets('narrow panes wrap the grid to two columns', (tester) async {
    await tester.binding.setSurfaceSize(const Size(700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _harness(DesktopCollectionCards(actions: _Taps().actions), width: 600),
    );
    await tester.pump();
    // Favorites and Countrymen/Collections beside it, then whole rows.
    expect(
      tester.getTopLeft(_tile('Likes')).dx,
      tester.getTopLeft(_tile('Favorites')).dx,
    );
    expect(
      tester.getTopLeft(_tile('Collections')).dx,
      tester.getTopLeft(_tile('Countrymen')).dx,
    );
    expect(
      tester.getSize(find.byType(DesktopCollectionCards)).height,
      desktopDiscoveryGridHeight(600),
    );
    expect(
      desktopDiscoveryGridHeight(600),
      greaterThan(desktopDiscoveryGridHeight(1200)),
    );
  });

  testWidgets('the dock is inert while hidden and opens tiles when shown', (
    tester,
  ) async {
    final taps = _Taps();
    Future<void> pumpDock(bool visible) async {
      await tester.pumpWidget(
        _harness(
          Center(
            child: DesktopDiscoveryDock(
              visible: visible,
              actions: taps.actions,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    await pumpDock(false);
    // Hidden: nothing reachable by pointer, keyboard or screen reader.
    await tester.tap(find.byType(DesktopDiscoveryDock), warnIfMissed: false);
    await tester.pump();
    expect(taps.counts, isEmpty);
    expect(find.bySemanticsLabel('News'), findsNothing);

    await pumpDock(true);
    final chips = find.descendant(
      of: find.byType(DesktopDiscoveryDock),
      matching: find.byType(DesktopTappable),
    );
    expect(chips, findsNWidgets(_titles.length));
    expect(
      tester.getSize(chips.first),
      const Size.square(DesktopDiscoveryDock.chipSize),
    );
    await tester.tap(chips.at(4));
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps.counts['News'], 1);
  });
}

class _TestFavoritePlayersNotifier extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}
