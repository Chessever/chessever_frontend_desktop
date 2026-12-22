import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Shortest time between two routine board sweeps. A little under the live
/// ids' one-minute refresh, so that timer always finds the next one due.
const kLiveBoardSweepGap = Duration(seconds: 50);

/// How long one sweep may take. Everyone joins the sweep already running, so
/// one that never answered would stop the Live marks until a restart.
const kLiveBoardSweepTimeout = Duration(seconds: 30);

/// Board evidence older than this proves nothing: a game in it may have
/// ended since.
const kLiveBoardEvidenceMaxAge = Duration(minutes: 5);

/// Kept for the whole app, not per surface: moving between event pages
/// rebuilds the live ids, and must not sweep the boards again each time.
final liveBoardActivityProvider = Provider<LiveBoardActivity>(
  (ref) => LiveBoardActivity(),
);

/// The last sweep of the boards being played, shared by everyone who asks.
///
/// A sweep downloads one row per unfinished game, so it runs at most once per
/// [kLiveBoardSweepGap]. In between, the same evidence is judged again at the
/// current time, so an event still stops being live when its time control's
/// window ends.
class LiveBoardActivity {
  LiveBoardActivity({DateTime Function() now = DateTime.now}) : _now = now;

  final DateTime Function() _now;
  final LiveTourDirectory _tours = LiveTourDirectory();
  LiveGameActivity? _activity;
  DateTime? _readAt;
  DateTime? _attemptedAt;
  Future<void>? _sweep;

  /// Whether [refresh] has something to add: a sweep is running, or the last
  /// one (failed or not) started long enough ago.
  bool get isDue {
    final attemptedAt = _attemptedAt;
    if (_sweep != null || attemptedAt == null) return true;
    final age = _now().difference(attemptedAt);
    return age.isNegative || age >= kLiveBoardSweepGap;
  }

  /// The events the last sweep proves live now. Null without a sweep recent
  /// enough to tell.
  List<String>? get liveEventIds {
    final activity = _activity;
    final readAt = _readAt;
    if (activity == null || readAt == null) return null;
    final now = _now();
    final age = now.difference(readAt);
    if (age.isNegative || age > kLiveBoardEvidenceMaxAge) return null;
    return liveEventIdsFromGameActivity(activity, now: now);
  }

  /// Sweeps now, or joins the sweep already running. A failed sweep keeps
  /// the previous evidence until it is too old.
  Future<void> refresh(GameRepository games) =>
      _sweep ??= _run(games).whenComplete(() => _sweep = null);

  Future<void> _run(GameRepository games) async {
    final startedAt = _attemptedAt = _now();
    try {
      _activity = await games
          .getLiveGameActivityByEvent(
            within: kLiveGameActivityLookback,
            tours: _tours,
          )
          .timeout(kLiveBoardSweepTimeout);
      _readAt = startedAt;
    } catch (error) {
      debugPrint('[StrictLiveEvents] board activity query failed: $error');
    }
  }
}
