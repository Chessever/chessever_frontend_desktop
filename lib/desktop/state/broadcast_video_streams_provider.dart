import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever/desktop/services/broadcast_video_origin_resolver.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';

/// Interval the board panel re-reads the editor-curated stream list.
/// Matches the web's 30-second `VideoStreams` refresh.
const Duration broadcastVideoStreamsRefreshInterval = Duration(seconds: 30);

final broadcastVideoStreamsClientProvider =
    Provider<BroadcastVideoStreamsClient>((ref) {
      // `BROADCAST_API_BASE` is an optional debug/UAT override. Production
      // reads the public API, or the page's own relay in the web build.
      final override = DesktopEnv.maybeGet('BROADCAST_API_BASE');
      final client = BroadcastVideoStreamsClient(
        baseUrl:
            override == null || override.isEmpty
                ? broadcastApiDefaultBase(inBrowser: kIsWeb)
                : Uri.parse(override),
      );
      ref.onDispose(client.dispose);
      return client;
    });

/// Per-spectator stream list for one board context. Polls while a panel is
/// mounted, holds popularity snapshots steady across refreshes (so a metadata
/// update cannot reshuffle or swap the current video), and keeps the last
/// good list when a refresh fails. Mirrors `VideoStreams.tsx`.
class BroadcastVideoStreamsNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          ResolvedBroadcastVideoStreams,
          BroadcastVideoScope
        > {
  Timer? _timer;

  /// Riverpod 2 keeps this notifier instance across rebuilds (a
  /// `ref.invalidate`, for example) and runs `onDispose` before each one, so
  /// liveness is tracked per build rather than as a one-way flag on the
  /// instance; otherwise the first rebuild would silence polling for good.
  int _generation = 0;
  bool _live = false;
  final Map<String, ({BroadcastVideoAudience? audience, bool? preferred})>
  _snapshots =
      <String, ({BroadcastVideoAudience? audience, bool? preferred})>{};

  @override
  Future<ResolvedBroadcastVideoStreams> build(BroadcastVideoScope arg) async {
    final generation = ++_generation;
    _live = true;
    ref.onDispose(() {
      _live = false;
      _timer?.cancel();
      _timer = null;
    });
    _timer = Timer.periodic(
      broadcastVideoStreamsRefreshInterval,
      (_) => unawaited(_refresh(generation)),
    );
    // Re-read the moment the window returns to the foreground, like the
    // web's `visibilitychange` listener; the periodic tick skips a hidden
    // window (below) so a returning spectator would otherwise wait a cycle.
    ref.listen<bool>(liveGameStreamingLifecycleProvider, (previous, next) {
      if (next && previous == false) unawaited(_refresh(generation));
    });
    return _fetch(arg);
  }

  bool _isCurrent(int generation) => _live && generation == _generation;

  Future<ResolvedBroadcastVideoStreams> _fetch(
    BroadcastVideoScope scope,
  ) async {
    final client = ref.read(broadcastVideoStreamsClientProvider);
    final value = await client.fetch(scope);
    // Hold popularity / manual-priority snapshots for this viewed scope.
    final streams = value.streams
        .map((stream) {
          final key = '${stream.id}:${stream.url}';
          final snapshot = _snapshots.putIfAbsent(
            key,
            () => (audience: stream.audience, preferred: stream.preferred),
          );
          return stream.copyWith(
            audience: snapshot.audience,
            preferred: snapshot.preferred,
          );
        })
        .toList(growable: false);
    return ResolvedBroadcastVideoStreams(
      streams: streams,
      source: value.source,
    );
  }

  Future<void> _refresh(int generation) async {
    if (!_isCurrent(generation)) return;
    // A background window is not watching; mirror the web's document.hidden
    // pause so we do not poll (or wake radios) for nobody.
    if (!ref.read(liveGameStreamingLifecycleProvider)) return;
    try {
      final next = await _fetch(arg);
      if (!_isCurrent(generation)) return;
      state = AsyncData<ResolvedBroadcastVideoStreams>(next);
    } on BroadcastVideoStreamsException catch (error, stackTrace) {
      if (!_isCurrent(generation)) return;
      // A permanent failure (the scope is gone or the payload is invalid)
      // clears an already playing panel; transient failures keep it.
      if (error.permanent) {
        state = AsyncError<ResolvedBroadcastVideoStreams>(error, stackTrace);
      }
    } catch (_) {
      // Transient failures never interrupt an already playing video.
    }
  }
}

final broadcastVideoStreamsProvider = AsyncNotifierProvider.autoDispose.family<
  BroadcastVideoStreamsNotifier,
  ResolvedBroadcastVideoStreams,
  BroadcastVideoScope
>(BroadcastVideoStreamsNotifier.new);

class EventVideoScopeRequest extends Equatable {
  EventVideoScopeRequest({
    required this.preferred,
    required this.platform,
    required Iterable<String> recentCompletedRounds,
  }) : recentCompletedRounds = List.unmodifiable(recentCompletedRounds);

  final BroadcastVideoScope preferred;
  final BroadcastVideoClientPlatform platform;
  final List<String> recentCompletedRounds;

  @override
  List<Object> get props => [preferred, platform, recentCompletedRounds];
}

/// A Games overview can feature the next scheduled round before there are
/// streams assigned to it. Keep recent coverage available in that gap. An
/// explicitly selected round supplies no fallback candidates.
final eventVideoScopeProvider = Provider.autoDispose
    .family<BroadcastVideoScope, EventVideoScopeRequest>((ref, request) {
      final preferred = request.preferred;
      if (request.recentCompletedRounds.isEmpty) return preferred;

      bool playable(ResolvedBroadcastVideoStreams data) => data.streams.any(
        (stream) => broadcastStreamSupportsPlatform(stream, request.platform),
      );

      final current = ref.watch(broadcastVideoStreamsProvider(preferred));
      final currentData = current.valueOrNull;
      // A timeout or a pending read is not evidence that coverage is missing.
      if (currentData == null || playable(currentData)) return preferred;

      for (final roundId in request.recentCompletedRounds) {
        final scope = BroadcastVideoScope(
          tourId: preferred.tourId,
          roundId: roundId,
        );
        if (scope == preferred) continue;
        final archive = ref.watch(broadcastVideoStreamsProvider(scope));
        final archiveData = archive.valueOrNull;
        if (archiveData != null && playable(archiveData)) return scope;
        // Prefer the most recent candidate over an older cached result.
        if (archive.isLoading) return preferred;
      }
      return preferred;
    });

typedef BroadcastVideoGameKey = ({BroadcastVideoScope scope, String gameId});
typedef BroadcastVideoOriginLookup =
    Future<BroadcastVideoScope?> Function(
      BroadcastVideoScope scope,
      String gameId,
    );

final broadcastVideoOriginLookupProvider = Provider<BroadcastVideoOriginLookup>(
  (ref) {
    return (scope, gameId) => BroadcastVideoOriginResolver(
      Supabase.instance.client,
    ).resolve(scope, gameId);
  },
);

/// Keep round polling shared between games. Only an unassigned mirror's
/// exact original-game scope is looked up; an explicit empty/disabled
/// assignment has a source and must never fall back.
class BroadcastVideoGameStreamsNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          ResolvedBroadcastVideoStreams,
          BroadcastVideoGameKey
        > {
  Future<BroadcastVideoScope?>? _originLookup;

  @override
  Future<ResolvedBroadcastVideoStreams> build(BroadcastVideoGameKey arg) async {
    var current = true;
    ref.onDispose(() => current = false);
    try {
      final direct = await ref.watch(
        broadcastVideoStreamsProvider(arg.scope).future,
      );
      if (!current) return ResolvedBroadcastVideoStreams.empty;
      if (direct.source != null ||
          direct.streams.isNotEmpty ||
          arg.gameId.isEmpty) {
        return direct;
      }
      _originLookup ??= ref.read(broadcastVideoOriginLookupProvider)(
        arg.scope,
        arg.gameId,
      );
      final BroadcastVideoScope? origin;
      try {
        origin = await _originLookup;
      } catch (_) {
        // A failed lookup is retried by the existing round refresh, not a
        // new polling loop. Successfully resolved identities are reused.
        if (current) _originLookup = null;
        rethrow;
      }
      if (!current) return ResolvedBroadcastVideoStreams.empty;
      if (origin == null || origin == arg.scope) return direct;
      return await ref.watch(broadcastVideoStreamsProvider(origin).future);
    } on BroadcastVideoStreamsException catch (error) {
      if (error.permanent) return ResolvedBroadcastVideoStreams.empty;
      rethrow;
    }
  }
}

final broadcastVideoGameStreamsProvider = AsyncNotifierProvider.autoDispose
    .family<
      BroadcastVideoGameStreamsNotifier,
      ResolvedBroadcastVideoStreams,
      BroadcastVideoGameKey
    >(BroadcastVideoGameStreamsNotifier.new);

/// Session-scoped per-tournament preference: which stream, which legacy
/// country fallback, and whether the panel is expanded. Mirrors the web's
/// `sessionStorage` key `ce-video.v1:<tournamentId>`.
class BroadcastVideoPreference {
  const BroadcastVideoPreference({
    this.selectedId,
    this.countryCode,
    this.visible,
  });

  final String? selectedId;
  final String? countryCode;
  final bool? visible;

  BroadcastVideoPreference copyWith({
    String? selectedId,
    String? countryCode,
    bool? visible,
  }) {
    return BroadcastVideoPreference(
      selectedId: selectedId ?? this.selectedId,
      countryCode: countryCode ?? this.countryCode,
      visible: visible ?? this.visible,
    );
  }
}

class BroadcastVideoSessionPreferences
    extends Notifier<Map<String, BroadcastVideoPreference>> {
  @override
  Map<String, BroadcastVideoPreference> build() =>
      <String, BroadcastVideoPreference>{};

  BroadcastVideoPreference read(String storageKey) =>
      state[storageKey] ?? const BroadcastVideoPreference();

  void write(String storageKey, BroadcastVideoPreference preference) {
    state = <String, BroadcastVideoPreference>{
      ...state,
      storageKey: preference,
    };
  }
}

final broadcastVideoSessionPreferencesProvider = NotifierProvider<
  BroadcastVideoSessionPreferences,
  Map<String, BroadcastVideoPreference>
>(BroadcastVideoSessionPreferences.new);

/// Last watched language group, shared across tournaments and persisted like
/// the web's `localStorage` key `ce-video-language.v1`.
class BroadcastVideoLanguageController extends AsyncNotifier<String?> {
  static const String storageKey = 'ce-video-language.v1';

  @override
  Future<String?> build() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final value = preferences.getString(storageKey);
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> remember(String languageGroupKey) async {
    state = AsyncData<String?>(languageGroupKey);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(storageKey, languageGroupKey);
    } catch (_) {
      // Storage is optional; the in-memory value still applies this session.
    }
  }
}

final broadcastVideoLanguageProvider =
    AsyncNotifierProvider<BroadcastVideoLanguageController, String?>(
      BroadcastVideoLanguageController.new,
    );

/// Browser-local stream pins, same key the web writes (`ce-video-pins.v1:<id>`).
class BroadcastVideoPinsController
    extends AutoDisposeFamilyAsyncNotifier<List<String>, String> {
  static String storageKey(String scopeId) => 'ce-video-pins.v1:$scopeId';

  @override
  Future<List<String>> build(String scopeId) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(storageKey(scopeId));
      if (raw == null || raw.isEmpty) return const <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return decoded
          .whereType<String>()
          .toSet()
          .take(200)
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  Future<void> toggle(String streamId) async {
    final current = state.valueOrNull ?? const <String>[];
    final next =
        current.contains(streamId)
            ? current.where((id) => id != streamId).toList(growable: false)
            : <String>[streamId, ...current].take(200).toList(growable: false);
    state = AsyncData<List<String>>(next);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(storageKey(arg), jsonEncode(next));
    } catch (_) {
      // Storage is optional; the in-memory pin set still applies.
    }
  }
}

final broadcastVideoPinsProvider = AsyncNotifierProvider.autoDispose
    .family<BroadcastVideoPinsController, List<String>, String>(
      BroadcastVideoPinsController.new,
    );
