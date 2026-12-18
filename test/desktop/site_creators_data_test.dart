import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/site_pages/widgets/site_creators_data.dart';
import 'package:chessever/desktop/widgets/creator_channel_avatar.dart';

const _filter = (language: 'All languages', gender: 'all', all: false);

String _row(String name, int id) =>
    '<div class="sr-entry"><div class="sr-row">'
    '<a class="sr-player" title="$name" href="/player/x/$id">$name</a>'
    '<span data-metric="average" data-sort-value="${id * 10}">${id}0</span>'
    '</div></div>';

String _page(List<String> rows) =>
    '<section class="sr-directory">${rows.join()}</section>';

/// A schema-1 Creators JSON answer with one minimal row per name.
String _json(List<String> names) => jsonEncode({
  'schema': 1,
  'partial': false,
  'creators': [
    for (final (i, name) in names.indexed)
      {'name': name, 'path': '/player/x/${i + 1}', 'channels': []},
  ],
});

final _germanJson = jsonDecode(
  File('test/fixtures/creators_api_german.json').readAsStringSync(),
);
final _germanPage =
    html
        .parse(
          File('test/fixtures/creators_page_german.html').readAsStringSync(),
        )
        .querySelector('.sr-directory')!;

Map<String, dynamic> _creator(Map<String, dynamic> changes) => {
  ...(jsonDecode(jsonEncode(_germanJson)) as Map)['creators'][0]
      as Map<String, dynamic>,
  ...changes,
};

void main() {
  test('search matches the name anywhere, ignoring case, like the website', () {
    final directory = parseCreatorDirectory(
      html
          .parse(
            _page([
              _row('Hikaru Nakamura', 1),
              _row('Anna Cramling', 2),
              _row('Levy Rozman', 3),
            ]),
          )
          .querySelector('.sr-directory')!,
    );
    List<String> names(String query) => [
      for (final row in searchCreators(directory.rows, query)) row.name,
    ];
    expect(names(''), ['Hikaru Nakamura', 'Anna Cramling', 'Levy Rozman']);
    expect(names('  ').length, 3);
    expect(names('hIKA'), ['Hikaru Nakamura']);
    expect(names('an'), ['Anna Cramling', 'Levy Rozman']);
    expect(names('nobody'), isEmpty);
  });

  test('a page with neither rows nor an empty note is an error', () {
    expect(
      () => parseCreatorDirectory(
        html.parse('<section class="sr-directory"></section>').body!,
      ),
      throwsFormatException,
    );
    final empty = parseCreatorDirectory(
      html
          .parse(
            '<section class="sr-directory"><p class="wh-empty">x</p></section>',
          )
          .querySelector('.sr-directory')!,
    );
    expect(empty.rows, isEmpty);
    expect(empty.partial, isFalse);
  });

  test('a directory is read once, kept after its page closes, then let go', () {
    fakeAsync((async) {
      final start = DateTime(2026, 12, 16);
      creatorDirectoryClock = () => start.add(async.elapsed);
      addTearDown(() => creatorDirectoryClock = DateTime.now);
      var reads = 0;
      http.runWithClient(
        () {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          // A page open for a while, then closed.
          void open() {
            final sub = container.listen(siteCreatorsData(_filter), (_, _) {});
            expect(
              container.read(siteCreatorsData(_filter)).valueOrNull?.rows,
              anyOf(isNull, hasLength(1)),
            );
            async.elapse(const Duration(milliseconds: 10));
            expect(
              container.read(siteCreatorsData(_filter)).valueOrNull?.rows,
              hasLength(1),
            );
            sub.close();
            async.elapse(const Duration(milliseconds: 10));
          }

          open();
          expect(reads, 1);
          // Back within the refresh window: the same rows, no read.
          async.elapse(const Duration(seconds: 30));
          open();
          expect(reads, 1);
          // Back after it: the kept rows at once, and one read behind them.
          async.elapse(kCreatorDirectoryRefresh);
          open();
          expect(reads, 2);
          // Closed for longer than the memory: the next visit reads again.
          async.elapse(kCreatorDirectoryMemory + const Duration(seconds: 1));
          open();
          expect(reads, 3);
        },
        () => MockClient((request) async {
          reads++;
          expect(request.url.path, '/_rankings/api/watch/creators');
          return http.Response(_json(['A']), 200);
        }),
      );
    });
  });

  test('a failed read is not kept, so reopening retries it', () {
    fakeAsync((async) {
      var reads = 0;
      http.runWithClient(
        () {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final sub = container.listen(siteCreatorsData(_filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          expect(container.read(siteCreatorsData(_filter)).hasError, isTrue);
          sub.close();
          async.elapse(const Duration(milliseconds: 10));
          final again = container.listen(siteCreatorsData(_filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          expect(reads, 4);
          again.close();
        },
        // Each attempt asks the JSON, then the page it falls back to.
        () => MockClient((_) async {
          reads++;
          return http.Response('down', 502);
        }),
      );
    });
  });

  test('a failed re-read behind kept rows keeps the rows', () {
    fakeAsync((async) {
      final start = DateTime(2026, 12, 16);
      creatorDirectoryClock = () => start.add(async.elapsed);
      addTearDown(() => creatorDirectoryClock = DateTime.now);
      var reads = 0;
      http.runWithClient(
        () {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final first = container.listen(siteCreatorsData(_filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          first.close();
          async.elapse(kCreatorDirectoryRefresh + const Duration(seconds: 1));
          final again = container.listen(siteCreatorsData(_filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          final state = container.read(siteCreatorsData(_filter));
          // The JSON failed on the re-read; the kept rows need no page.
          expect(reads, 2);
          // The page shows its error only when this is null (no rows at all).
          expect(state.hasError, isTrue);
          expect(state.valueOrNull?.rows, hasLength(1));
          again.close();
        },
        () => MockClient((_) async {
          reads++;
          return reads == 1
              ? http.Response(_json(['A']), 200)
              : http.Response('down', 502);
        }),
      );
    });
  });

  test('the JSON reads exactly as the page it replaces (German, live)', () {
    final fromJson = parseCreatorsJson(_germanJson).rows;
    final fromPage = parseCreatorDirectory(_germanPage).rows;
    expect(fromJson, hasLength(6));
    expect(fromJson.length, fromPage.length);
    for (final (i, json) in fromJson.indexed) {
      final page = fromPage[i];
      expect(json.name, page.name);
      expect(json.path, page.path);
      expect(json.title, page.title);
      expect(json.country, page.country, reason: json.name);
      expect(json.countryRanking?.href, page.countryRanking?.href);
      expect(json.sharedNote, page.sharedNote);
      expect(
        [for (final link in json.live) (link.label, link.href)],
        [for (final link in page.live) (link.label, link.href)],
      );
      for (final metric in CreatorMetric.values) {
        expect(
          json.metrics[metric],
          page.metrics[metric],
          reason: '${json.name} ${metric.name}',
        );
      }
    }
    // The page lists accounts for its first row only; the JSON for all.
    expect(fromPage.skip(1).every((row) => row.accounts == null), isTrue);
    expect(fromJson.every((row) => row.accounts != null), isTrue);
    final json = fromJson.first.accounts!, page = fromPage.first.accounts!;
    expect(json.languages, page.languages);
    expect(json.watch?.href, page.watch?.href);
    expect(
      [
        for (final a in json.links)
          (a.link.label, a.link.href, a.observed, a.shared, a.audience),
      ],
      [
        for (final a in page.links)
          (a.link.label, a.link.href, a.observed, a.shared, a.audience),
      ],
    );
    // A display name or handle names the account.
    expect(
      fromJson.last.accounts!.links.single.link.label,
      "YouTube Lara's Chess College",
    );
  });

  test('live channels, shared accounts and Watch links read from the JSON', () {
    final row =
        parseCreatorsJson({
          'schema': 1,
          'creators': [
            _creator({
              'watchPath': '/watch/tour/some-tour/video',
              'channels': [
                {
                  'provider': 'youtube',
                  'url': 'https://www.youtube.com/@shared',
                  'count': 1500,
                  'rounded': true,
                  'observedOn': '2026-12-01',
                  'shared': true,
                  'sharedWith': ['Another Creator'],
                  'live': {
                    'url': 'https://www.youtube.com/watch?v=abcdefghijk',
                  },
                },
                {
                  'provider': 'twitch',
                  'url': 'https://www.twitch.tv/solo',
                  'count': null,
                  'live': {'url': 'https://evil.example/stream'},
                },
                {'provider': 'myspace', 'url': 'https://myspace.com/x'},
              ],
            }),
          ],
        }).rows.single;
    expect(
      row.sharedNote,
      'Shared YouTube channel · also linked to Another Creator',
    );
    // Only allowed hosts become actions.
    expect(
      [for (final l in row.live) (l.label, l.href)],
      [
        (
          'Watch Georgios Souleidis live on YouTube',
          'https://www.youtube.com/watch?v=abcdefghijk',
        ),
      ],
    );
    final accounts = row.accounts!;
    expect(accounts.watch?.label, 'Watch with boards');
    expect(accounts.watch?.href, '/watch/tour/some-tour/video');
    expect(
      [for (final a in accounts.links) a.link.label],
      ['YouTube @shared', 'Twitch solo'],
    );
    final youtube = accounts.links.first;
    expect(youtube.observed, 'Observed Dec 1, 2026');
    expect(youtube.shared, 'Shared channel · also linked to Another Creator');
    expect(
      youtube.audience,
      'YouTube · Approximate 1.5K subscribers · observed 2026-12-01 · Shared channel',
    );
    expect(
      accounts.links.last.audience,
      'Twitch · followers count unavailable',
    );
  });

  test('an unknown average explains which platform has no count', () {
    final row =
        parseCreatorsJson({
          'schema': 1,
          'creators': [
            _creator({
              'audience': {
                'average': null,
                'total': null,
                'rounded': false,
                'platformCount': 2,
                'knownCount': 1,
              },
            }),
          ],
        }).rows.single;
    final average = row.metrics[CreatorMetric.average]!;
    expect(average.label, '–');
    expect(average.value, isNull);
    expect(
      average.description,
      'Average recorded YouTube subscribers and Twitch followers unavailable: 1 of 2 recorded primary platforms have a count',
    );
  });

  test('rows the app cannot open are left out; other schemas are refused', () {
    expect(
      parseCreatorsJson({
        'schema': 1,
        'partial': true,
        'creators': [
          _creator({'path': 'https://evil.example/player/x/1'}),
          _creator({'name': ' '}),
          'not a row',
          _creator({
            'title': 'XYZ',
            'federation': {'code': 'FID'},
          }),
        ],
      }),
      isA<CreatorDirectoryData>()
          .having((data) => data.partial, 'partial', isTrue)
          .having((data) => data.rows.single.title, 'title', '')
          .having((data) => data.rows.single.country, 'country', isNull),
    );
    expect(() => parseCreatorsJson({'schema': 2}), throwsFormatException);
    expect(() => parseCreatorsJson([]), throwsFormatException);
  });

  test('counts read as the website writes them', () {
    expect(formatCreatorCount(null), '–');
    expect(formatCreatorCount(1298384), '1,298,384');
    expect(formatCreatorCount(999), '999');
    expect(formatCreatorCount(999, rounded: true), '999');
    expect(formatCreatorCount(1000, rounded: true), '1K');
    expect(formatCreatorCount(1500, rounded: true), '1.5K');
    expect(formatCreatorCount(70750, rounded: true), '70.75K');
    expect(formatCreatorCount(122706, rounded: true), '122.71K');
    expect(formatCreatorCount(999999, rounded: true), '1M');
    expect(formatCreatorCount(5370000, rounded: true), '5.37M');
    expect(formatCreatorCount(2.5e9, rounded: true), '2.5B');
  });

  test('a failed JSON read falls back to the page, by the same filter', () {
    fakeAsync((async) {
      final asked = <Uri>[];
      http.runWithClient(
        () {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          const filter = (
            language: 'Language unknown',
            gender: 'women',
            all: true,
          );
          final sub = container.listen(siteCreatorsData(filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          expect(
            container
                .read(siteCreatorsData(filter))
                .valueOrNull
                ?.rows
                .single
                .name,
            'From page',
          );
          expect(asked, [
            Uri.https('app.chessever.com', '/_rankings/api/watch/creators', {
              'activity': 'all',
            }),
            Uri.https(
              'app.chessever.com',
              '/_rankings/watch/creators/language/language-unknown',
              {'gender': 'women', 'activity': 'all'},
            ),
          ]);
          sub.close();
        },
        () => MockClient((request) async {
          asked.add(request.url);
          return request.url.path.contains('/api/')
              ? http.Response('{"schema":2}', 200)
              : http.Response(_page([_row('From page', 1)]), 200);
        }),
      );
    });
  });

  test('filters run on the one list exactly as the website runs them', () {
    Map<String, dynamic> person(
      String name,
      String sex,
      String activity,
      List<String> languages,
    ) => {
      'name': name,
      'path': '/player/x/${name.length}',
      'sex': sex,
      'activityStatus': activity,
      'languages': languages,
      'channels': [],
    };
    final data = parseCreatorsJson({
      'schema': 1,
      'languages': [
        {'label': 'English', 'slug': 'english'},
        {'label': 'Language unknown', 'slug': 'language-unknown'},
        {'label': ' ', 'slug': 'blank'},
        'not a language',
      ],
      'creators': [
        person('Anna', 'F', 'active', ['English']),
        person('Boris', 'M', 'inactive', ['English']),
        person('Carla', 'F', 'unknown', ['Language unknown']),
        person('Dmitri', 'M', 'unknown', ['English', 'Russian']),
      ],
    });
    expect(data.languages, ['English', 'Language unknown']);
    List<String> names(String language, String gender, bool all) => [
      for (final row in filterCreators(data.rows, (
        language: language,
        gender: gender,
        all: all,
      )))
        row.name,
    ];
    // Active hides only confirmed inactive creators; order is kept.
    expect(names('All languages', 'all', false), ['Anna', 'Carla', 'Dmitri']);
    expect(names('All languages', 'all', true), [
      'Anna',
      'Boris',
      'Carla',
      'Dmitri',
    ]);
    expect(names('All languages', 'women', true), ['Anna', 'Carla']);
    expect(names('All languages', 'men', false), ['Dmitri']);
    expect(names('English', 'all', true), ['Anna', 'Boris', 'Dmitri']);
    expect(names('Language unknown', 'all', false), ['Carla']);
    expect(names('Tagalog', 'all', true), isEmpty);
  });

  test('every filter is answered from one read, with no loading frame', () {
    fakeAsync((async) {
      final asked = <Uri>[];
      http.runWithClient(
        () {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final first = container.listen(siteCreatorsData(_filter), (_, _) {});
          async.elapse(const Duration(milliseconds: 10));
          expect(
            container.read(siteCreatorsData(_filter)).valueOrNull?.rows,
            hasLength(2),
          );
          const women = (language: 'All languages', gender: 'all', all: true);
          final second = container.listen(siteCreatorsData(women), (_, _) {});
          // At once, before any timer or request.
          expect(
            container.read(siteCreatorsData(women)).valueOrNull?.rows,
            hasLength(3),
          );
          async.elapse(const Duration(milliseconds: 10));
          expect(asked, [
            Uri.https('app.chessever.com', '/_rankings/api/watch/creators', {
              'activity': 'all',
            }),
          ]);
          first.close();
          second.close();
        },
        () => MockClient((request) async {
          asked.add(request.url);
          return http.Response(
            jsonEncode({
              'schema': 1,
              'creators': [
                for (final (i, status)
                    in ['active', 'unknown', 'inactive'].indexed)
                  {
                    'name': 'C$i',
                    'path': '/player/x/${i + 1}',
                    'activityStatus': status,
                    'channels': [],
                  },
              ],
            }),
            200,
          );
        }),
      );
    });
  });

  test('YouTube photos are asked for at twice their drawn size', () {
    expect(
      sizedChannelPortrait(
        'https://yt3.ggpht.com/abc=s800-c-k-c0x00ffffff-no-rj',
        44,
      ),
      'https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj',
    );
    expect(
      sizedChannelPortrait('https://yt3.ggpht.com/abc=s800', 10),
      'https://yt3.ggpht.com/abc=s48',
    );
    expect(
      sizedChannelPortrait('https://yt3.ggpht.com/abc=s800', 1000),
      'https://yt3.ggpht.com/abc=s800',
    );
    expect(
      sizedChannelPortrait('https://yt3.ggpht.com/plain', 44),
      'https://yt3.ggpht.com/plain',
    );
  });
}
