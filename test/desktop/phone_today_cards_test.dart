import 'package:chessever/desktop/widgets/phone_today_cards.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Players extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [
    FavoritePlayer(
      id: 'a',
      userId: 'test',
      playerName: 'Smith, Alex',
      metadata: const {},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];
}

Widget _pair(List<String> taps, {bool readOnly = false}) => ProviderScope(
  overrides: [
    desktopMosaicFacesProvider.overrideWith((ref, useFavorites) async {
      if (readOnly && useFavorites) throw StateError('Read private players');
      return const <MosaicFace>[];
    }),
    favoritePlayersProviderNew.overrideWith(
      () => readOnly ? throw StateError('Read private players') : _Players(),
    ),
    effectiveCountryProvider.overrideWith(
      (_) =>
          readOnly
              ? throw StateError('Read private country')
              : AsyncValue.data(CountryService().findByCode('US')!),
    ),
  ],
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(
        size: const Size(320, 568),
        disableAnimations: !readOnly,
        textScaler: TextScaler.linear(readOnly ? 2 : 1),
      ),
      child: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return Center(
            child: SizedBox(
              width: 288,
              child: PhoneTodayCards(
                readOnly: readOnly,
                onFavorites: () => taps.add('Favorites'),
                onCountrymen: () => taps.add('Countrymen'),
              ),
            ),
          );
        },
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'Today shows two equal cards with personal artwork and web actions',
    (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(_pair(taps));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(PhoneTodayCards)),
        const Size(288, 108),
      );
      final left = tester.getRect(find.byType(DesktopFavoritesMosaic));
      final right = tester.getRect(find.byType(TodayCountryFlag));
      expect(right.size, left.size);
      // A 12-point gutter plus a one-point edge around each picture.
      expect(right.left - left.right, 14);
      expect(find.text('Tap to view'), findsNWidgets(2));
      expect(find.byType(RasterCountryFlag), findsOneWidget);
      await tester.tap(find.text('Favorites'));
      await tester.tap(find.text('Countrymen'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(taps, ['Favorites', 'Countrymen']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the signed-out pair stays inert without private data or motion',
    (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(_pair(taps, readOnly: true));
      await tester.pumpAndSettle();
      expect(find.text('Tap to view'), findsNWidgets(2));
      expect(find.byType(RasterCountryFlag), findsNothing);
      await tester.tap(find.text('Favorites'));
      await tester.tap(find.text('Countrymen'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(taps, isEmpty);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
