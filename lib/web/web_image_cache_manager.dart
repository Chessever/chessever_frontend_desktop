import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_cache_manager/file.dart' show File;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'web_image_fetcher.dart';

/// Browser [BaseCacheManager] replacing `flutter_cache_manager`'s default web
/// configuration (`NonStoringObjectProvider` + `MemoryCacheSystem` + 10-slot
/// timeout-free `HttpFileService`).
///
/// Why this exists:
/// - `DefaultCacheManager()` on web never hits its own cache (every lookup is a
///   miss), leaks every downloaded image as a UUID file inside a global
///   `MemoryFileSystem`, and serializes every `CachedNetworkImage(HttpGet)` in
///   the app behind a single 10-slot FIFO queue with NO timeout and NO abort.
///   A handful of slow or stalled image hosts permanently wedges every image in
///   the app.
/// - This manager raises concurrency (32 slots), enforces a strict per-request
///   timeout (`AbortController`), deduplicates concurrent requests per key,
///   cancels scrolled-past queued/active fetches when listeners disconnect, and
///   retains a strictly bounded LRU byte cache (default 160 entries / 16 MiB)
///   backed by lightweight read-only in-memory [File] handles with zero
///   `MemoryFileSystem` leakage.
class WebImageCacheManager implements BaseCacheManager {
  WebImageCacheManager({
    WebImageFetcher? fetcher,
    this.maxConcurrentFetches = 32,
    this.requestTimeout = const Duration(seconds: 12),
    this.maxMemoryEntries = 160,
    this.maxMemoryBytes = 16 * 1024 * 1024,
  }) : _fetcher = fetcher ?? fetchWebImageBytes;

  final WebImageFetcher _fetcher;
  final int maxConcurrentFetches;
  final Duration requestTimeout;
  final int maxMemoryEntries;
  final int maxMemoryBytes;

  final LinkedHashMap<String, _CachedImageEntry> _cache =
      LinkedHashMap<String, _CachedImageEntry>();
  int _cachedBytes = 0;

  final Map<String, _InFlightFetch> _inFlight = <String, _InFlightFetch>{};
  final Queue<_InFlightFetch> _queue = Queue<_InFlightFetch>();
  int _activeFetches = 0;
  bool _disposed = false;

  int get debugCachedEntryCount => _cache.length;
  int get debugCachedBytes => _cachedBytes;
  int get debugActiveFetches => _activeFetches;
  int get debugQueuedFetches => _queue.length;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    final cacheKey = (key != null && key.isNotEmpty) ? key : url;
    final cached = _readCached(cacheKey);
    if (cached != null) {
      return Stream<FileResponse>.value(
        _toFileInfo(cacheKey, url, cached, FileSource.Cache),
      );
    }

    late final StreamController<FileResponse> controller;
    _InFlightFetch? joined;
    var detached = false;

    void detach() {
      if (detached) return;
      detached = true;
      final task = joined;
      joined = null;
      if (task != null) {
        _removeWaiter(task, controller);
      }
    }

    controller = StreamController<FileResponse>(
      onCancel: detach,
    );

    final task = _joinOrStartFetch(
      cacheKey: cacheKey,
      url: url,
      headers: headers,
      waiter: controller,
    );
    joined = task;

    return controller.stream;
  }

  @override
  Future<File> getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) async {
    final info = await downloadFile(url, key: key, authHeaders: headers);
    return info.file;
  }

  @override
  @Deprecated('Prefer to use the new getFileStream method')
  Stream<FileInfo> getFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) {
    return getFileStream(
      url,
      key: key,
      headers: headers,
    ).where((event) => event is FileInfo).cast<FileInfo>();
  }

  @override
  Future<FileInfo> downloadFile(
    String url, {
    String? key,
    Map<String, String>? authHeaders,
    bool force = false,
  }) async {
    final cacheKey = (key != null && key.isNotEmpty) ? key : url;
    if (!force) {
      final cached = _readCached(cacheKey);
      if (cached != null) {
        return _toFileInfo(cacheKey, url, cached, FileSource.Cache);
      }
    } else {
      _evictKey(cacheKey);
    }

    final completer = Completer<FileInfo>();
    final sub = getFileStream(
      url,
      key: cacheKey,
      headers: authHeaders,
    ).listen(
      (response) {
        if (response is FileInfo && !completer.isCompleted) {
          completer.complete(response);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) {
          completer.completeError(error, stack);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            WebImageFetchException('Stream ended without image data', url: url),
          );
        }
      },
      cancelOnError: true,
    );
    try {
      return await completer.future;
    } finally {
      unawaited(sub.cancel());
    }
  }

  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async {
    if (ignoreMemCache) return null;
    return getFileFromMemory(key);
  }

  @override
  Future<FileInfo?> getFileFromMemory(String key) async {
    final cached = _readCached(key);
    if (cached == null) return null;
    return _toFileInfo(key, cached.originalUrl, cached, FileSource.Cache);
  }

  @override
  Future<File> putFile(
    String url,
    Uint8List fileBytes, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) async {
    final cacheKey = (key != null && key.isNotEmpty) ? key : url;
    final entry = _CachedImageEntry(
      bytes: fileBytes,
      originalUrl: url,
      validTill: DateTime.now().add(maxAge),
    );
    _storeCached(cacheKey, entry);
    return _InMemoryImageFile(cacheKey, fileBytes);
  }

  @override
  Future<File> putFileStream(
    String url,
    Stream<List<int>> source, {
    String? key,
    String? eTag,
    Duration maxAge = const Duration(days: 30),
    String fileExtension = 'file',
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in source) {
      builder.add(chunk);
    }
    return putFile(
      url,
      builder.takeBytes(),
      key: key,
      eTag: eTag,
      maxAge: maxAge,
      fileExtension: fileExtension,
    );
  }

  @override
  Future<void> removeFile(String key) async {
    _evictKey(key);
  }

  @override
  Future<void> emptyCache() async {
    _cache.clear();
    _cachedBytes = 0;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    for (final task in _inFlight.values.toList(growable: false)) {
      task.abortToken.abort();
      for (final waiter in task.waiters.toList(growable: false)) {
        if (!waiter.isClosed) {
          waiter.addError(
            WebImageFetchException(
              'Cache manager disposed',
              url: task.url,
              aborted: true,
            ),
          );
          unawaited(waiter.close());
        }
      }
      task.waiters.clear();
    }
    _inFlight.clear();
    _queue.clear();
    _cache.clear();
    _cachedBytes = 0;
  }

  _InFlightFetch _joinOrStartFetch({
    required String cacheKey,
    required String url,
    required Map<String, String>? headers,
    required StreamController<FileResponse> waiter,
  }) {
    final existing = _inFlight[cacheKey];
    if (existing != null && !existing.completed) {
      existing.waiters.add(waiter);
      return existing;
    }

    final task = _InFlightFetch(
      cacheKey: cacheKey,
      url: url,
      headers: headers,
    )..waiters.add(waiter);
    _inFlight[cacheKey] = task;

    if (_activeFetches < maxConcurrentFetches) {
      _startTask(task);
    } else {
      _queue.add(task);
    }
    return task;
  }

  void _removeWaiter(
    _InFlightFetch task,
    StreamController<FileResponse> waiter,
  ) {
    task.waiters.remove(waiter);
    if (task.waiters.isNotEmpty || task.completed) return;

    // Every widget listening to this image unmounted before it completed: drop
    // it from the queue or abort the active fetch so visible images aren't
    // delayed behind scrolled-past work.
    task.completed = true;
    if (identical(_inFlight[task.cacheKey], task)) {
      _inFlight.remove(task.cacheKey);
    }
    if (!task.started) {
      _queue.remove(task);
    } else {
      task.abortToken.abort();
    }
  }

  void _startTask(_InFlightFetch task) {
    if (task.completed || _disposed) {
      _drainQueue();
      return;
    }
    task.started = true;
    _activeFetches++;
    unawaited(_runTask(task));
  }

  Future<void> _runTask(_InFlightFetch task) async {
    try {
      final result = await _fetcher(
        task.url,
        headers: task.headers,
        timeout: requestTimeout,
        abortToken: task.abortToken,
      );
      if (_disposed || task.completed) return;

      final entry = _CachedImageEntry(
        bytes: result.bytes,
        originalUrl: task.url,
        validTill: result.validTill,
      );
      if (result.validTill.isAfter(DateTime.now())) {
        _storeCached(task.cacheKey, entry);
      }

      final info = _toFileInfo(task.cacheKey, task.url, entry, FileSource.Online);
      task.completed = true;
      if (identical(_inFlight[task.cacheKey], task)) {
        _inFlight.remove(task.cacheKey);
      }
      final waiters = task.waiters.toList(growable: false);
      task.waiters.clear();
      for (final waiter in waiters) {
        if (!waiter.isClosed) {
          waiter.add(info);
          unawaited(waiter.close());
        }
      }
    } catch (error, stackTrace) {
      if (!task.completed) {
        task.completed = true;
        if (identical(_inFlight[task.cacheKey], task)) {
          _inFlight.remove(task.cacheKey);
        }
        final waiters = task.waiters.toList(growable: false);
        task.waiters.clear();
        for (final waiter in waiters) {
          if (!waiter.isClosed) {
            waiter.addError(error, stackTrace);
            unawaited(waiter.close());
          }
        }
      }
    } finally {
      _activeFetches--;
      _drainQueue();
    }
  }

  void _drainQueue() {
    while (!_disposed &&
        _activeFetches < maxConcurrentFetches &&
        _queue.isNotEmpty) {
      final next = _queue.removeFirst();
      if (next.completed || next.waiters.isEmpty) continue;
      _startTask(next);
    }
  }

  _CachedImageEntry? _readCached(String cacheKey) {
    final entry = _cache.remove(cacheKey);
    if (entry == null) return null;
    if (!entry.validTill.isAfter(DateTime.now())) {
      _cachedBytes -= entry.bytes.lengthInBytes;
      return null;
    }
    // Promote to MRU.
    _cache[cacheKey] = entry;
    return entry;
  }

  void _storeCached(String cacheKey, _CachedImageEntry entry) {
    final size = entry.bytes.lengthInBytes;
    if (size <= 0 || size > maxMemoryBytes || maxMemoryEntries <= 0) {
      _evictKey(cacheKey);
      return;
    }
    _evictKey(cacheKey);
    while (_cache.isNotEmpty &&
        (_cache.length >= maxMemoryEntries ||
            _cachedBytes + size > maxMemoryBytes)) {
      final oldestKey = _cache.keys.first;
      _evictKey(oldestKey);
    }
    _cache[cacheKey] = entry;
    _cachedBytes += size;
  }

  void _evictKey(String cacheKey) {
    final removed = _cache.remove(cacheKey);
    if (removed != null) {
      _cachedBytes -= removed.bytes.lengthInBytes;
    }
  }

  FileInfo _toFileInfo(
    String cacheKey,
    String originalUrl,
    _CachedImageEntry entry,
    FileSource source,
  ) {
    return FileInfo(
      _InMemoryImageFile(cacheKey, entry.bytes),
      source,
      entry.validTill,
      originalUrl,
    );
  }
}

class _CachedImageEntry {
  const _CachedImageEntry({
    required this.bytes,
    required this.originalUrl,
    required this.validTill,
  });

  final Uint8List bytes;
  final String originalUrl;
  final DateTime validTill;
}

class _InFlightFetch {
  _InFlightFetch({
    required this.cacheKey,
    required this.url,
    required this.headers,
  });

  final String cacheKey;
  final String url;
  final Map<String, String>? headers;
  final WebImageAbortToken abortToken = WebImageAbortToken();
  final List<StreamController<FileResponse>> waiters =
      <StreamController<FileResponse>>[];
  bool started = false;
  bool completed = false;
}

/// Ephemeral read-only [File] handle wrapping downloaded image bytes directly
/// without allocating into a growing global `MemoryFileSystem`.
class _InMemoryImageFile implements File {
  _InMemoryImageFile(this._path, this._bytes);

  final String _path;
  final Uint8List _bytes;

  @override
  String get path => _path;

  @override
  Uri get uri => Uri.file(_path);

  @override
  Future<Uint8List> readAsBytes() => Future<Uint8List>.value(_bytes);

  @override
  Uint8List readAsBytesSync() => _bytes;

  @override
  Future<bool> exists() => Future<bool>.value(true);

  @override
  bool existsSync() => true;

  @override
  Future<int> length() => Future<int>.value(_bytes.lengthInBytes);

  @override
  int lengthSync() => _bytes.lengthInBytes;

  @override
  Stream<List<int>> openRead([int? start, int? end]) {
    final sliceStart = start ?? 0;
    final sliceEnd = end ?? _bytes.lengthInBytes;
    return Stream<List<int>>.value(_bytes.sublist(sliceStart, sliceEnd));
  }

  @override
  Future<File> delete({bool recursive = false}) => Future<File>.value(this);

  @override
  void deleteSync({bool recursive = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
