import 'package:chessever/desktop/services/broadcast_video_streams.dart';

/// What a playing stream sounds like. A stream that is not playing, or whose
/// player does not say, has none.
enum StreamSound { audible, muted }

/// Follows one player's own reports. Twitch and YouTube send only part of
/// their state at a time, so what a report leaves out stays as it was. Kick's
/// player reports nothing and takes no commands.
class StreamSoundReader {
  bool _playing = false;
  bool _hasPlayed = false;
  bool? _muted;
  num? _volume;

  /// Null until it has played: a player still loading says nothing yet about
  /// what the viewer wants.
  bool? get playing => _hasPlayed ? _playing : null;

  /// Null until the player says so.
  bool? get muted => _muted == null ? null : _muted! || turnedDown;

  /// The volume was turned down to nothing, so unmuting alone stays silent.
  bool get turnedDown => _volume == 0;

  StreamSound? read(Map<Object?, Object?> report) {
    final playback = report['playback'] ?? report['playerState'];
    _playing = switch (playback) {
      'Playing' || 1 => true,
      // Buffering, and reports that say nothing about it.
      'Buffering' || 3 || null => _playing,
      _ => false,
    };
    _hasPlayed |= _playing;
    if (report['muted'] case final bool muted) _muted = muted;
    if (report['volume'] case final num volume) _volume = volume;
    if (!_playing) return null;
    return switch (muted) {
      null => null,
      true => StreamSound.muted,
      false => StreamSound.audible,
    };
  }

  /// The player is changing to another stream and keeps its sound setting.
  void nextStream() => _playing = _hasPlayed = false;
}

/// Gives a new YouTube player the volume the viewer chose last, then only
/// listens. Once the player has it, or reports anything but the volume it
/// started with, every later change is the viewer's and is never taken back.
class StreamVolumeMemory {
  StreamVolumeMemory([this._wanted]);

  /// How often a player is asked to take the remembered volume.
  static const _attempts = 3;

  final int? _wanted;
  int? _startup;
  int _tries = 0;
  bool _settled = false;

  /// What to send the player, or what to remember of its report.
  ({int? restore, int? remember}) read(int? volume) {
    if (volume == null) return (restore: null, remember: null);
    final startup = _startup ??= volume;
    _settled |= volume == _wanted || volume != startup;
    if (!_settled) {
      final restores = _wanted != null && _tries++ < _attempts;
      return (restore: restores ? _wanted : null, remember: null);
    }
    // Silence is no volume to start the next stream with.
    return (restore: null, remember: volume > 0 ? volume : null);
  }
}

/// Snapshot taken before the first temporary mute report. Only undo changes
/// made for this preview. A paused player must never be started on exit.
class StreamPreviewPlayback {
  StreamPreviewPlayback(
    this.provider,
    StreamSound? sound, {
    required bool? playing,
  }) : audible = sound == StreamSound.audible,
       resume = provider == BroadcastVideoProvider.youtube && playing == true;

  final BroadcastVideoProvider provider;
  final bool audible;
  final bool resume;

  List<Map<String, Object?>> get enter => [
    if (audible)
      ...streamMuteCommands(provider, muted: true, turnedDown: false),
    // Keep one autoplaying YouTube player per screen.
    if (resume) youtubeCommand('pauseVideo', const []),
  ];

  List<Map<String, Object?>> leave({required bool restoreSound}) => [
    if (audible && restoreSound)
      ...streamMuteCommands(provider, muted: false, turnedDown: false),
    if (resume) ...streamPlayCommands(provider),
  ];
}

const twitchPlayerProxy = 'twitch-embed-player-proxy';

// Twitch's own command numbers (player.twitch.tv/js/embed/v1.js).
const twitchPlay = 3;
const twitchSetChannel = 5;
const twitchSetMuted = 10;
const twitchSetVolume = 11;

Map<String, Object?> twitchCommand(int command, Object? params) => {
  'namespace': twitchPlayerProxy,
  'eventName': command,
  'params': params,
};

Map<String, Object?> youtubeCommand(String command, List<Object> args) => {
  'event': 'command',
  'func': command,
  'args': args,
};

List<Map<String, Object?>> streamPlayCommands(
  BroadcastVideoProvider provider,
) => switch (provider) {
  BroadcastVideoProvider.twitch => [twitchCommand(twitchPlay, null)],
  BroadcastVideoProvider.youtube => [youtubeCommand('playVideo', const [])],
  BroadcastVideoProvider.kick => const [],
};

/// What to send a player to mute or unmute it. YouTube takes its commands as
/// JSON text, Twitch as they are. [turnedDown] also brings the volume back.
List<Map<String, Object?>> streamMuteCommands(
  BroadcastVideoProvider provider, {
  required bool muted,
  required bool turnedDown,
}) => switch (provider) {
  BroadcastVideoProvider.twitch => [
    if (!muted && turnedDown) twitchCommand(twitchSetVolume, 0.5),
    twitchCommand(twitchSetMuted, muted),
  ],
  BroadcastVideoProvider.youtube => [
    if (!muted && turnedDown) youtubeCommand('setVolume', const [50]),
    youtubeCommand(muted ? 'mute' : 'unMute', const []),
  ],
  BroadcastVideoProvider.kick => const [],
};
