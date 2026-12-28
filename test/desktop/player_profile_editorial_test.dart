import 'dart:convert';

import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/widgets/desktop_favorites_mosaic.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'reviewed profiles check the original after a missed portrait',
    () async {
      const bucket =
          'https://example.org/storage/v1/object/public/player-photos';
      const original = '$bucket/fide/123.jpg';
      Future<String?> lookup(int status, int? bytes) => http.runWithClient(
        () => FidePhotoService.reviewedOriginal(
          123,
          publicUrl: (path) => '$bucket/$path',
        ),
        () => MockClient((request) async {
          if (request.method != 'HEAD' || request.url.toString() != original) {
            return http.Response('', 404);
          }
          return http.Response(
            '',
            status,
            headers: {if (bytes != null) 'content-length': '$bytes'},
          );
        }),
      );
      expect(await lookup(200, 5000), original);
      expect(await lookup(200, 4999), isNull);
      expect(await lookup(200, null), isNull);
      expect(await lookup(404, 12000), isNull);
    },
  );

  test('only published profile destinations and readable news appear', () async {
    final client = MockClient((request) async {
      final private = request.url.path.endsWith('/links');
      expect(
        request.url.path,
        '/_rankings/api/chess-players/player/1503014/${private ? "links" : "editorial"}',
      );
      expect(
        request.headers['Authorization'],
        private ? 'Bearer member' : null,
      );
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'birthYear': 1990,
            if (private)
              'accounts': [
                for (final (provider, label, url) in [
                  (
                    'fide',
                    'FIDE · 1503014',
                    'https://ratings.fide.com/profile/1503014',
                  ),
                  (
                    'fide',
                    'Other profile',
                    'https://ratings.fide.com/profile/1',
                  ),
                  ('lichess', 'Lichess', 'https://lichess.org/@/Example'),
                  ('lichess', 'Duplicate', 'https://lichess.org/@/Example'),
                  (
                    'chesscom',
                    'Account one',
                    'https://www.chess.com/member/first',
                  ),
                  (
                    'chesscom',
                    'Account two',
                    'https://www.chess.com/member/second',
                  ),
                  ('youtube', 'YouTube', 'https://www.youtube.com/@example'),
                  (
                    'youtube',
                    'Wrong host',
                    'https://youtube.com.example.com/@example',
                  ),
                  ('x', 'Insecure', 'http://x.com/example'),
                  ('x', 'Credentials', 'https://other@x.com/example'),
                  ('other', 'Unsupported', 'https://example.com'),
                ])
                  {'provider': provider, 'label': label, 'url': url},
                null,
              ],
            'news': {
              'totalCount': 3,
              'items': [
                {
                  'path': '/news/42/first',
                  'title': 'First',
                  'articles': [
                    {
                      'path': '/news/partners/rookreview/12/second',
                      'title': 'Partner',
                    },
                    {'path': '/auxnews/1/old', 'title': 'Archived'},
                    {'path': '//example.com/news/2/third', 'title': 'External'},
                    {'path': '/news', 'title': 'Listing'},
                  ],
                },
                {'path': '/auxnews/1/old', 'title': 'Archived'},
                {'path': '/chess-players', 'title': 'Unrelated'},
              ],
            },
          }),
        ),
        200,
      );
    });
    addTearDown(client.close);
    final reader = RankingsReader(client, rankingsApiBase(inBrowser: true));
    final profile = await reader.playerEditorial(1503014);
    final accounts = await reader.playerLinks(1503014, 'member');
    expect(profile.birthYear, 1990);
    expect(accounts.map((a) => a.label), [
      'FIDE · 1503014',
      'Lichess',
      'Account one',
      'Account two',
      'YouTube',
    ]);
    expect(profile.newsCount, 1);
    expect(profile.news!.single.articles.single.title, 'Partner');
  });

  test('link denial and throttling have distinct outcomes', () async {
    for (final (status, error) in [
      (401, PlayerLinksError.unauthorized),
      (429, PlayerLinksError.limited),
      (503, PlayerLinksError.unavailable),
    ]) {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://chessever.com/api/chess-players/player/123/links',
        );
        return http.Response('', status);
      });
      addTearDown(client.close);
      final reader = RankingsReader(client, rankingsApiBase(inBrowser: false));
      await expectLater(reader.playerLinks(123, 'member'), throwsA(error));
    }
  });

  test('an empty publication has no guessed news or year', () async {
    final client = MockClient(
      (_) async => http.Response(
        '{"birthYear":9999,"news":{"items":[],"totalCount":0}}',
        200,
      ),
    );
    addTearDown(client.close);
    final profile = await RankingsReader(
      client,
      rankingsApiBase(inBrowser: false),
    ).playerEditorial(1);
    expect(profile.birthYear, isNull);
    expect(profile.news, isEmpty);
    expect(profile.about, isNull);
  });

  group("Home's favorite faces", () {
    const bucket = 'https://example.org/storage/v1/object/public/player-photos';
    final players = [for (var id = 1000; id < 1040; id++) '$id'];
    final monday = DateTime(2026, 12, 28, 9);

    test('lie where the photo service would say, without asking it', () {
      expect(
        FidePhotoService.storedPhotoUrl(
          '1503014',
          publicUrl: (path) => '$bucket/$path',
        ),
        'https://example.org/storage/v1/render/image/public/player-photos/'
        'fide/1503014.jpg?width=300&height=300&resize=cover&quality=80',
      );
    });

    test('stay the same all day, whatever order the favorites come in', () {
      final drawn = mosaicDraw(players, monday);
      expect(drawn, hasLength(28));
      expect(
        mosaicDraw(players.reversed, monday.add(const Duration(hours: 9))),
        drawn,
      );
      expect(
        mosaicDraw(players, monday.add(const Duration(days: 1))),
        isNot(drawn),
      );
      // One more favorite moves nobody out of their order.
      expect(
        mosaicDraw([
          ...players.take(9),
          '77',
        ], monday).where((id) => id != '77'),
        mosaicDraw(players.take(9), monday),
      );
    });

    test('a player without a photo is replaced in place', () {
      final drawn = mosaicDraw(players, monday);
      List<String?> shown(List<String> absent) => [
        for (final face in MosaicPhotos(
          absent: absent,
          addresses: {for (final id in drawn) id: 'photo of $id'},
        ).facesFor(drawn))
          face?.fideId,
      ];
      expect(shown(const []), drawn.take(14));
      final one = shown([drawn[3]]);
      expect(one[3], drawn[14]);
      expect([...one]..removeAt(3), [...drawn.take(14)]..removeAt(3));
      // The spare has none either, and later an earlier place loses its face:
      // the third place keeps the face it got.
      final more = shown([drawn[3], drawn[14], drawn[0]]);
      expect(more[3], drawn[15]);
      expect(more[0], drawn[16]);

      final few = MosaicPhotos(
        absent: const ['1'],
        addresses: const {'1': 'a', '2': 'b'},
      );
      expect(few.facesFor(['1', '2']).map((f) => f?.fideId), ['2', '2']);
      expect(MosaicPhotos(absent: const ['1']).facesFor(['1']), [
        null,
      ], reason: 'nobody left: the quiet disc stays');
    });

    test('a photo that was never stored is fetched once', () async {
      final asked = <String>[];
      final photos = MosaicPhotosNotifier(
        lookUp: (id) async {
          asked.add(id);
          return id == '1' ? 'https://example.org/new?width=300' : null;
        },
        start: MosaicPhotos(storedAt: (id) => 'https://example.org/$id'),
      );
      addTearDown(photos.dispose);
      await Future.wait([
        photos.failed('1', 'https://example.org/1'),
        photos.failed('1', 'https://example.org/1'),
        photos.failed('2', 'https://example.org/2'),
      ]);
      expect(asked, ['1', '2']);
      expect(photos.current.absent, ['2']);
      expect(
        photos.current.addresses['1'],
        'https://example.org/new?width=300',
      );
      await photos.failed('1', 'https://example.org/1');
      expect(photos.current.absent, [
        '2',
      ], reason: 'the old address is history');
      await photos.failed('1', 'https://example.org/new?width=300');
      expect(photos.current.absent, ['2', '1']);
      expect(asked, ['1', '2']);
    });

    test('the top players are read from the database once a day', () async {
      SharedPreferences.setMockInitialValues({});
      var reads = 0;
      var now = monday;
      Future<List<String>> visit() =>
          MosaicTopPlayers(
            fetch: () async => ['${++reads}'],
            now: () => now,
          ).read();
      expect(await visit(), ['1']);
      expect(await visit(), ['1']);
      now = now.add(const Duration(days: 2));
      expect(await visit(), ['1'], reason: 'shown at once, renewed behind it');
      await pumpEventQueue();
      expect(await visit(), ['2']);
      now = now.add(const Duration(days: 20));
      expect(await visit(), ['3'], reason: 'too old to show');
      expect(reads, 3);
    });
  });
}
