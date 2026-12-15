import 'dart:async';
import 'dart:typed_data';

import 'package:chessever/web/web_image_cache_manager.dart';
import 'package:chessever/web/web_image_fetcher.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

WebImageFetchResult _ok(List<int> bytes) => WebImageFetchResult(
  bytes: Uint8List.fromList(bytes),
  validTill: DateTime.now().add(const Duration(hours: 1)),
);

void main() {
  test('deduplicates concurrent fetches and hits bounded memory LRU', () async {
    var calls = 0;
    final gate = Completer<WebImageFetchResult>();
    final manager = WebImageCacheManager(
      fetcher: (url, {headers, required timeout, required abortToken}) {
        calls++;
        return gate.future;
      },
    );
    addTearDown(manager.dispose);

    final first = manager.downloadFile('https://example.test/a.png');
    final second = manager.downloadFile('https://example.test/a.png');
    expect(calls, 1);

    gate.complete(_ok([1, 2, 3, 4]));
    final results = await Future.wait([first, second]);
    expect(await results[0].file.readAsBytes(), [1, 2, 3, 4]);
    expect(await results[1].file.readAsBytes(), [1, 2, 3, 4]);
    expect(results[0].source, FileSource.Online);

    final cached = await manager.downloadFile('https://example.test/a.png');
    expect(calls, 1);
    expect(cached.source, FileSource.Cache);
    expect(await cached.file.readAsBytes(), [1, 2, 3, 4]);
  });

  test('bounds memory cache by byte and entry caps via LRU eviction', () async {
    final manager = WebImageCacheManager(
      maxMemoryEntries: 2,
      maxMemoryBytes: 6,
      fetcher: (url, {headers, required timeout, required abortToken}) async {
        return _ok([1, 2, 3]);
      },
    );
    addTearDown(manager.dispose);

    await manager.downloadFile('https://example.test/1.png');
    await manager.downloadFile('https://example.test/2.png');
    expect(manager.debugCachedEntryCount, 2);
    expect(manager.debugCachedBytes, 6);

    // Promote 1.png to MRU, then add 3.png -> 2.png is evicted.
    await manager.downloadFile('https://example.test/1.png');
    await manager.downloadFile('https://example.test/3.png');
    expect(manager.debugCachedEntryCount, 2);
    expect(manager.debugCachedBytes, 6);
    expect(await manager.getFileFromMemory('https://example.test/1.png'), isNotNull);
    expect(await manager.getFileFromMemory('https://example.test/2.png'), isNull);
    expect(await manager.getFileFromMemory('https://example.test/3.png'), isNotNull);
  });

  test(
    'releases concurrency slots on timeout/error and allows clean retry',
    () async {
      var attempts = 0;
      final manager = WebImageCacheManager(
        maxConcurrentFetches: 1,
        requestTimeout: const Duration(milliseconds: 50),
        fetcher: (url, {headers, required timeout, required abortToken}) async {
          attempts++;
          if (attempts == 1) {
            throw WebImageFetchException('Timed out', url: url, timedOut: true);
          }
          return _ok([9, 8, 7]);
        },
      );
      addTearDown(manager.dispose);

      await expectLater(
        manager.downloadFile('https://example.test/slow.png'),
        throwsA(isA<WebImageFetchException>()),
      );
      expect(manager.debugActiveFetches, 0);

      // Failed fetch is never stuck in cache; retrying succeeds immediately.
      final recovered = await manager.downloadFile('https://example.test/slow.png');
      expect(await recovered.file.readAsBytes(), [9, 8, 7]);
      expect(attempts, 2);
    },
  );

  test(
    'cancels queued scrolled-past fetches and aborts orphaned active fetches',
    () async {
      final started = <String>[];
      final aborted = <String>[];
      final activeCompleters = <String, Completer<WebImageFetchResult>>{};

      final manager = WebImageCacheManager(
        maxConcurrentFetches: 1,
        fetcher: (url, {headers, required timeout, required abortToken}) {
          started.add(url);
          final completer = Completer<WebImageFetchResult>();
          activeCompleters[url] = completer;
          abortToken.addListener(() {
            aborted.add(url);
            if (!completer.isCompleted) {
              completer.completeError(
                WebImageFetchException('Aborted', url: url, aborted: true),
              );
            }
          });
          return completer.future;
        },
      );
      addTearDown(manager.dispose);

      final subA = manager
          .getFileStream('https://example.test/a.png')
          .listen((_) {}, onError: (Object _) {});
      final subB = manager
          .getFileStream('https://example.test/b.png')
          .listen((_) {}, onError: (Object _) {});
      final cFuture = manager.downloadFile('https://example.test/c.png');

      expect(started, ['https://example.test/a.png']);
      expect(manager.debugQueuedFetches, 2);

      // Cancel scrolled-past queued item B before it ever starts.
      await subB.cancel();
      expect(manager.debugQueuedFetches, 1);

      // Cancel active item A -> aborts A and immediately advances to C.
      await subA.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(aborted, ['https://example.test/a.png']);
      expect(started, ['https://example.test/a.png', 'https://example.test/c.png']);

      activeCompleters['https://example.test/c.png']!.complete(_ok([4, 5]));
      final cInfo = await cFuture;
      expect(await cInfo.file.readAsBytes(), [4, 5]);
    },
  );
}
