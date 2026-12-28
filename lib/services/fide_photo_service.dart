import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Service for fetching FIDE player photos from Supabase storage.
///
/// Photos are stored/cached by an edge function. We call the function first so
/// missing photos get fetched/uploaded automatically. Returns null if no valid
/// photo exists for the player.
///
/// Caching strategy:
/// - Positive URLs are cached for the session.
/// - "Confirmed absent" (edge function returned no URL, or image was a
///   too-small placeholder) is cached permanently for the session.
/// - Transient failures (HTTP exception, non-200, HEAD validation error)
///   are backed off briefly then retried, so a single network blip does not
///   disable photos for the rest of the session.
class FidePhotoService {
  FidePhotoService._();

  /// Minimum file size in bytes for a valid photo (5KB).
  /// Placeholder/default images from FIDE are typically smaller.
  static const int _minValidPhotoSize = 5000;

  /// Only for a reviewed profile whose normal lookup returned no photo.
  /// A previous miss may still be cached, or the compressed thumbnail can
  /// be smaller than 5 KB. Check the stored JPEG itself without forcing a
  /// refresh or accepting an unverified file when the request fails.
  static Future<String?> reviewedOriginal(
    int fideId, {
    String Function(String path)? publicUrl,
  }) async {
    if (fideId <= 0) return null;
    final path = 'fide/$fideId.jpg';
    final url =
        publicUrl != null
            ? publicUrl(path)
            : Supabase.instance.client.storage
                .from('player-photos')
                .getPublicUrl(path);
    final status = await _checkPhotoValidity(url).timeout(
      const Duration(seconds: 5),
      onTimeout: () => _PhotoValidity.unknown,
    );
    return status == _PhotoValidity.valid ? url : null;
  }

  /// Where the photo of [fideId] lies when there is one: the address the
  /// photo service would answer with, without asking it. Loading it fails for
  /// a player whose photo was never stored.
  static String storedPhotoUrl(
    String fideId, {
    String Function(String path)? publicUrl,
  }) {
    final path = 'fide/$fideId.jpg';
    final url =
        publicUrl != null
            ? publicUrl(path)
            : Supabase.instance.client.storage
                .from('player-photos')
                .getPublicUrl(path);
    return '${url.replaceFirst('/object/public/', '/render/image/public/')}'
        '?width=300&height=300&resize=cover&quality=80';
  }

  /// How long to wait before retrying after a transient failure.
  static const Duration _transientRetryBackoff = Duration(minutes: 2);

  /// Positive cache: fideId -> resolved URL.
  static final Map<String, String> _urlCache = {};

  /// Confirmed-absent: edge function said no photo, or the image was a
  /// known placeholder (below [_minValidPhotoSize]). Persists for the session.
  static final Set<String> _confirmedAbsent = {};

  /// Transient-failure timestamps. Entries expire after [_transientRetryBackoff].
  static final Map<String, DateTime> _transientFailures = {};

  /// Lookups on their way. A table asks for its photos at every build.
  static final Map<String, Future<String?>> _pending = {};

  /// Fetches or retrieves a cached FIDE profile photo URL.
  ///
  /// Returns null if no valid photo exists for the player.
  /// Only returns a URL when the edge function confirms a photo exists
  /// AND the image file size is above the minimum threshold.
  ///
  /// [checkSize] false trusts the edge function and saves the extra request
  /// behind that threshold, for pictures that are only decoration.
  static Future<String?> getPhotoUrl(
    String fideId, {
    bool forceRefresh = false,
    bool checkSize = true,
  }) {
    if (forceRefresh || !checkSize) {
      return _lookUp(fideId, forceRefresh: forceRefresh, checkSize: checkSize);
    }
    return _pending[fideId] ??= _lookUp(fideId)
        .timeout(const Duration(seconds: 30), onTimeout: () => null)
        .whenComplete(() {
          _pending.remove(fideId);
        });
  }

  static Future<String?> _lookUp(
    String fideId, {
    bool forceRefresh = false,
    bool checkSize = true,
  }) async {
    if (fideId.isEmpty) return null;

    if (!forceRefresh) {
      final cached = _urlCache[fideId];
      if (cached != null) return cached;
      if (_confirmedAbsent.contains(fideId)) return null;
      final lastFailure = _transientFailures[fideId];
      if (lastFailure != null &&
          DateTime.now().difference(lastFailure) < _transientRetryBackoff) {
        return null;
      }
    }

    try {
      final response = await Supabase.instance.client.functions.invoke(
        'fetch-fide-photo-webp',
        method: HttpMethod.get,
        queryParameters: <String, dynamic>{
          'fide_id': fideId,
          if (forceRefresh) 'force_refresh': 'true',
        },
      );

      final rawData = response.data;
      if (rawData is! Map) {
        debugPrint('FIDE photo error: unexpected edge-function response');
        _transientFailures[fideId] = DateTime.now();
        return null;
      }

      final data = Map<String, dynamic>.from(rawData);
      final url = data['url'] as String?;

      if (url == null || url.isEmpty) {
        _markConfirmedAbsent(fideId);
        return null;
      }

      if (!checkSize) return url;
      final validity = await _checkPhotoValidity(url);
      switch (validity) {
        case _PhotoValidity.valid:
          _markResolved(fideId, url);
          return url;
        case _PhotoValidity.tooSmall:
          debugPrint(
            'FIDE photo for $fideId rejected: too small (likely placeholder)',
          );
          _markConfirmedAbsent(fideId);
          return null;
        case _PhotoValidity.unknown:
          // HEAD failed or content-length missing. Trust the URL and let the
          // widget-level pixel validation catch real placeholders. Do not
          // poison the cache on a transient HEAD failure.
          _markResolved(fideId, url);
          return url;
      }
    } on FunctionException catch (e) {
      final details = e.details;
      final message = details is Map ? details['error'] : details;
      debugPrint(
        'FIDE photo error (${e.status}): ${message ?? e.reasonPhrase ?? 'unknown'}',
      );
    } catch (e) {
      debugPrint('Failed to fetch FIDE photo for $fideId: $e');
    }

    _transientFailures[fideId] = DateTime.now();
    return null;
  }

  static void _markResolved(String fideId, String url) {
    _urlCache[fideId] = url;
    _confirmedAbsent.remove(fideId);
    _transientFailures.remove(fideId);
  }

  static void _markConfirmedAbsent(String fideId) {
    _urlCache.remove(fideId);
    _confirmedAbsent.add(fideId);
    _transientFailures.remove(fideId);
  }

  /// Classifies a photo URL by HEAD request. Network errors collapse to
  /// [unknown] so transient issues never turn into permanent absences.
  static Future<_PhotoValidity> _checkPhotoValidity(String url) async {
    try {
      final response = await http.head(Uri.parse(url));
      if (response.statusCode != 200) return _PhotoValidity.unknown;

      final contentLength = response.headers['content-length'];
      if (contentLength == null) return _PhotoValidity.unknown;

      final size = int.tryParse(contentLength) ?? 0;
      if (size < _minValidPhotoSize) return _PhotoValidity.tooSmall;
      return _PhotoValidity.valid;
    } catch (e) {
      debugPrint('Failed to validate photo URL: $e');
      return _PhotoValidity.unknown;
    }
  }

  /// Returns the photo URL or null if fideId is null/empty.
  static Future<String?> getPhotoUrlOrNull(
    String? fideId, {
    bool forceRefresh = false,
    bool checkSize = true,
  }) async {
    if (fideId == null || fideId.isEmpty) return null;
    return getPhotoUrl(
      fideId,
      forceRefresh: forceRefresh,
      checkSize: checkSize,
    );
  }

  /// Clears all cached photo URLs. Useful when debugging or after updates.
  static void clearCache() {
    _urlCache.clear();
    _confirmedAbsent.clear();
    _transientFailures.clear();
    debugPrint('FidePhotoService: Cache cleared');
  }

  /// Clears the cache for a specific player.
  static void clearCacheFor(String fideId) {
    _urlCache.remove(fideId);
    _confirmedAbsent.remove(fideId);
    _transientFailures.remove(fideId);
  }
}

enum _PhotoValidity { valid, tooSmall, unknown }
