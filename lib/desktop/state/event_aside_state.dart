import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What stands beside an event's games: its stream, its standings, or both.
typedef EventAsideChoice = ({bool video, bool standings});

/// Both are there until the viewer closes one. Each is closed on its own, and
/// the choice then holds for every event on this device.
class EventAsideChoiceNotifier extends AsyncNotifier<EventAsideChoice> {
  static const videoKey = 'ce-event-video.v1';
  static const standingsKey = 'ce-event-standings.v1';

  /// Chosen before the stored choice was read, which then no longer counts.
  bool? _video;
  bool? _standings;

  @override
  Future<EventAsideChoice> build() async {
    bool? video;
    bool? standings;
    try {
      final preferences = await SharedPreferences.getInstance();
      video = preferences.getBool(videoKey);
      standings = preferences.getBool(standingsKey);
    } catch (_) {
      // Storage is optional.
    }
    return (
      video: _video ?? video ?? true,
      standings: _standings ?? standings ?? true,
    );
  }

  Future<void> choose({bool? video, bool? standings}) async {
    _video = video ?? _video;
    _standings = standings ?? _standings;
    final now = state.valueOrNull;
    state = AsyncData((
      video: _video ?? now?.video ?? true,
      standings: _standings ?? now?.standings ?? true,
    ));
    try {
      final preferences = await SharedPreferences.getInstance();
      if (video != null) await preferences.setBool(videoKey, video);
      if (standings != null) await preferences.setBool(standingsKey, standings);
    } catch (_) {
      // The choice still holds while the app is open.
    }
  }
}

final eventAsideChoiceProvider =
    AsyncNotifierProvider<EventAsideChoiceNotifier, EventAsideChoice>(
      EventAsideChoiceNotifier.new,
    );

typedef EventStreamsQuery =
    ({BroadcastVideoScope scope, BroadcastVideoClientPlatform platform});

/// Whether an event has streams, asked once and as early as its section is
/// known, so the page can keep a player's place before the games are drawn.
/// The panel's own list decides what is played.
final eventHasStreamsProvider = FutureProvider.autoDispose
    .family<bool, EventStreamsQuery>((ref, query) async {
      try {
        final found = await ref
            .read(broadcastVideoStreamsClientProvider)
            .fetch(query.scope);
        return found.streams.any(
          (stream) => broadcastStreamSupportsPlatform(stream, query.platform),
        );
      } catch (_) {
        return false;
      }
    });

/// Whether an event has a table worth showing beside its games: none for a
/// knockout, or before somebody has played. Null until that is known.
final eventHasTableProvider = Provider.autoDispose.family<bool?, String>((
  ref,
  tourId,
) {
  final (pending, team, knockout) = ref.watch(
    knockoutTournamentStateProvider(tourId).select(
      (format) => (
        format.isDetectionPending,
        format.isTeamEvent,
        format.isKnockout,
      ),
    ),
  );
  if (pending) return null;
  // A failed read says nothing about a table that is already on the page.
  if (team) {
    final teams = ref.watch(teamStandingsForTourProvider(tourId));
    if (teams.hasError && !teams.hasValue) return false;
    return teams.valueOrNull?.isNotEmpty;
  }
  if (knockout) return false;
  final players = ref.watch(tournamentRosterStandingsProvider(tourId));
  if (players.hasError && !players.hasValue) return false;
  return players.valueOrNull?.any((player) => _hasPlayed(player.matchScore));
});

/// Whether a score such as `6.5/9` counts a game.
bool _hasPlayed(String? score) =>
    (int.tryParse(score?.split('/').last.trim() ?? '') ?? 0) > 0;
