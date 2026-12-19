import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/desktop/widgets/phone_today_cards.dart';
import 'package:chessever/desktop/widgets/desktop_collection_cards.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Home's Discovery tiles, in reading order.
const _titles = [
  'Favorites',
  'Countrymen',
  'Likes',
  'Reports',
  'My Games',
  'Repertoire',
  'Collections',
  'News',
];

const _art = {
  'Likes': 'assets/pngs/hub_most_liked_icon.webp',
  'Collections': 'assets/pngs/hub_collections_simple.webp',
  'My Games': 'assets/pngs/hub_my_games_simple.webp',
  'Repertoire': 'assets/pngs/hub_repertoire_simple.webp',
  'Reports': 'assets/pngs/hub_reports_simple.webp',
  'News': 'assets/pngs/hub_news_simple.webp',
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
    onRepertoireTap: () => hit('Repertoire'),
    onMyGamesTap: () => hit('My Games'),
    onSmartCollectionTap: (type) {
      smart = type;
      hit('Miniatures');
    },
  );
}

Widget _harness(Widget child, {double width = 1200, ThemeData? theme}) {
  return ProviderScope(
    overrides: [
      desktopMosaicFacesProvider(
        false,
      ).overrideWith((_) async => <MosaicFace>[]),
      favoritePlayersProviderNew.overrideWith(_TestFavoritePlayersNotifier.new),
    ],
    child: MaterialApp(
      theme: theme,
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
  testWidgets('Today changes both card fades and labels with the theme', (
    tester,
  ) async {
    for (final light in [true, false]) {
      await tester.pumpWidget(
        _harness(
          PhoneTodayCards(
            readOnly: true,
            onFavorites: () {},
            onCountrymen: () {},
          ),
          width: 288,
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        ),
      );
      await tester.pumpAndSettle();
      for (final title in ['Favorites', 'Countrymen']) {
        final style = tester.widget<Text>(find.text(title)).style!;
        expect(
          style.color,
          light ? ChessColors.light.navigationTitle : kWhiteColor,
        );
        expect(style.shadows, light ? isNull : isNotEmpty);
      }
      final fades =
          tester
              .widgetList<DecoratedBox>(
                find.descendant(
                  of: find.byType(PhoneTodayCards),
                  matching: find.byType(DecoratedBox),
                ),
              )
              .map((box) => box.decoration)
              .whereType<BoxDecoration>()
              .map((box) => box.gradient)
              .whereType<LinearGradient>();
      expect(
        fades.where((fade) => fade.colors.contains(const Color(0xE6000000))),
        hasLength(light ? 0 : 2),
      );
      expect(
        fades.where(
          (fade) =>
              fade.begin == Alignment.bottomLeft &&
              fade.colors.contains(ChessColors.light.navigationSurface),
        ),
        hasLength(light ? 2 : 0),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('light Home keeps the hover zoom inside the artwork fade', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1500, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _harness(
        DesktopCollectionCards(actions: _Taps().actions),
        theme: AppTheme.lightTheme,
        width: 1440,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1490, 400));
    addTearDown(mouse.removePointer);
    for (final title in _art.keys) {
      final tile = _tile(title);
      final zoom = find.descendant(
        of: tile,
        matching: find.byType(AnimatedScale),
      );
      final clip = find.descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (w) => w is ClipRect && w.child is AnimatedScale,
        ),
      );
      final bounds = tester.getRect(clip);
      expect(bounds.left, greaterThan(tester.getRect(tile).left));
      await mouse.moveTo(tester.getCenter(tile));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<AnimatedScale>(zoom).scale, greaterThan(1));
      expect(tester.getRect(clip), bounds);
      final image = tester.widget<Image>(
        find.descendant(of: zoom, matching: find.byType(Image)),
      );
      expect(
        image.colorBlendMode,
        ['My Games', 'Repertoire'].contains(title)
            ? BlendMode.difference
            : BlendMode.modulate,
      );
    }
  });

  testWidgets('Discovery is four by two, every tile the same size', (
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
    // Miniatures keeps its door in the dock, not in the grid.
    expect(find.text('Miniatures'), findsNothing);
    final size = tester.getSize(_tile('Favorites'));
    expect(size.height, kDiscoveryTileHeight);
    for (final title in _titles) {
      expect(tester.getSize(_tile(title)), size, reason: title);
    }
    final origin = tester.getTopLeft(_tile('Favorites'));
    final step = size.width + kDiscoveryTileGap;
    for (var i = 0; i < _titles.length; i++) {
      final at = tester.getTopLeft(_tile(_titles[i]));
      expect(
        at.dx,
        closeTo(origin.dx + step * (i % 4), 0.01),
        reason: _titles[i],
      );
      expect(
        at.dy,
        origin.dy + (i ~/ 4) * (kDiscoveryTileHeight + kDiscoveryTileGap),
        reason: _titles[i],
      );
    }
    // My Games directly under Favorites; News in the bottom-right corner.
    expect(
      tester.getTopLeft(_tile('My Games')).dx,
      tester.getTopLeft(_tile('Favorites')).dx,
    );
    expect(
      tester.getBottomRight(_tile('News')),
      tester.getBottomRight(find.byType(DesktopCollectionCards)) -
          const Offset(0, kDiscoveryGridBottomGap),
    );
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

  testWidgets('narrow panes wrap to two columns in the same order', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _harness(DesktopCollectionCards(actions: _Taps().actions), width: 600),
    );
    await tester.pump();
    final size = tester.getSize(_tile('Favorites'));
    final origin = tester.getTopLeft(_tile('Favorites'));
    for (var i = 0; i < _titles.length; i++) {
      expect(tester.getSize(_tile(_titles[i])), size, reason: _titles[i]);
      final at = tester.getTopLeft(_tile(_titles[i]));
      expect(
        at.dx,
        closeTo(origin.dx + (i % 2) * (size.width + kDiscoveryTileGap), 0.01),
        reason: _titles[i],
      );
      expect(
        at.dy,
        origin.dy + (i ~/ 2) * (kDiscoveryTileHeight + kDiscoveryTileGap),
        reason: _titles[i],
      );
    }
    // News stays last.
    expect(
      tester.getBottomRight(_tile('News')).dy,
      greaterThan(tester.getBottomRight(_tile('Reports')).dy - 1),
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
    // The grid's eight, then Miniatures on a native build.
    expect(chips, findsNWidgets(_titles.length + 1));
    expect(
      tester.getSize(chips.first),
      const Size.square(DesktopDiscoveryDock.chipSize),
    );
    await tester.tap(chips.at(7));
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps.counts['News'], 1);
    await tester.tap(chips.at(8));
    await tester.pump(const Duration(milliseconds: 200));
    expect(taps.smart, PremiumGamesType.miniatures);
  });
}

class _TestFavoritePlayersNotifier extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}
