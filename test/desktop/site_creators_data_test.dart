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
        () => MockClient((_) async {
          reads++;
          return http.Response(_page([_row('A', 1)]), 200);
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
          expect(reads, 2);
          again.close();
        },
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
          expect(reads, 2);
          // The page shows its error only when this is null (no rows at all).
          expect(state.hasError, isTrue);
          expect(state.valueOrNull?.rows, hasLength(1));
          again.close();
        },
        () => MockClient((_) async {
          reads++;
          return reads == 1
              ? http.Response(_page([_row('A', 1)]), 200)
              : http.Response('down', 502);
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
