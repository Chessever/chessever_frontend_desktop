import 'dart:async';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_data.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Map<String, dynamic> _creator(
  String name,
  int id,
  String sex,
  List<String> languages,
) => {
  'name': name,
  'path': '/player/${name.toLowerCase().replaceAll(' ', '-')}/$id',
  'sex': sex,
  'activityStatus': 'active',
  'languages': languages,
  'audience': {'average': 1000 * id, 'platformCount': 1, 'knownCount': 1},
  'youtube': {'count': 1000 * id},
  'channels': [
    {
      'provider': 'youtube',
      'url': 'https://www.youtube.com/@creator$id',
      'count': 1000 * id,
    },
  ],
};

final _catalog = parseCreatorsJson({
  'schema': 1,
  'languages': [
    {'label': 'English', 'slug': 'english'},
    {'label': 'Spanish', 'slug': 'spanish'},
  ],
  'creators': [
    _creator('Anna Alpha', 3, 'F', ['English']),
    _creator('Boris Beta', 2, 'M', ['Spanish']),
    _creator('Carla Gamma', 1, 'F', ['Spanish']),
  ],
});

Future<List<Uri>> _show(
  WidgetTester tester,
  Future<CreatorDirectoryData> Function() catalog, {
  String location = '/watch/creators',
}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <Uri>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [siteCreatorsCatalog.overrideWith((ref) => catalog())],
      child: WidgetsApp(
        color: kBackgroundColor,
        debugShowCheckedModeBanner: false,
        textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: SitePageView(
          document: sitePageDocument(SitePage.creators),
          location: Uri.parse(location),
          onOpenLink: (_, url) async => opened.add(url),
        ),
      ),
    ),
  );
  addTearDown(() => tester.pump(const Duration(milliseconds: 300)));
  return opened;
}

void main() {
  testWidgets('while the list loads, the table shows placeholder rows', (
    tester,
  ) async {
    final never = Completer<CreatorDirectoryData>();
    await _show(tester, () => never.future);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Loading creator profiles…'), findsNothing);
    // The real header, so nothing moves when the rows land.
    expect(find.text('Avg. audience'), findsOneWidget);
    expect(find.text('Anna Alpha'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows land in order, and a row opens its creator profile', (
    tester,
  ) async {
    final opened = await _show(tester, () async => _catalog);
    await tester.pumpAndSettle();
    final names = ['Anna Alpha', 'Boris Beta', 'Carla Gamma'];
    final tops = [
      for (final name in names) tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // The whole row is the action, as a Rankings row is.
    expect(
      find.ancestor(
        of: find.text('Boris Beta'),
        matching: find.byType(DesktopRankingsButton),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Boris Beta'));
    await tester.pumpAndSettle();
    expect(opened.single.path, '/player/boris-beta/2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a language route filters the one list with no request', (
    tester,
  ) async {
    var reads = 0;
    await _show(tester, () async {
      reads++;
      return _catalog;
    }, location: '/watch/creators/language/spanish');
    await tester.pumpAndSettle();
    expect(find.text('Anna Alpha'), findsNothing);
    expect(find.text('Boris Beta'), findsOneWidget);
    expect(find.text('Carla Gamma'), findsOneWidget);
    expect(reads, 1);
  });

  testWidgets('a list that never arrived shows the error with Retry', (
    tester,
  ) async {
    await _show(tester, () async => throw StateError('down'));
    await tester.pumpAndSettle();
    // The page fallback is read too; it fails in tests (no network).
    expect(find.text('Retry'), findsOneWidget);
    expect(
      find.text('Creator profiles are temporarily unavailable.'),
      findsOneWidget,
    );
  });
}
