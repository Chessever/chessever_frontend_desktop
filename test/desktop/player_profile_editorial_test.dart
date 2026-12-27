import 'dart:convert';

import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
}
