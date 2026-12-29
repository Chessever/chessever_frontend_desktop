import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/web/broadcast_video_show.dart';
import 'package:web/web.dart' as web;
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_web/webview_all_web.dart';

/// Permissions policy is delegated frame by frame: the provider player sits
/// inside chessever.com's embed page, which sits inside this iframe, so each
/// feature the player needs must be allowed here too. Without it the browser
/// blocks autoplay and the player's fullscreen control. Matches the `allow`
/// list the embed page gives the provider frame.
const String broadcastVideoFrameAllow =
    'autoplay; fullscreen; picture-in-picture; encrypted-media';

WebViewController? createBrowserBroadcastVideoController() {
  _installPlayerFocusRelease();
  return WebViewController.fromPlatformCreationParams(
    WebWebViewControllerCreationParams(
      iFrameAllow: broadcastVideoFrameAllow,
      // YouTube's embed consent needs an origin referrer on the way in.
      iFrameReferrerPolicy: 'strict-origin-when-cross-origin',
      iFrameAttributes: const <String, String?>{'allowfullscreen': ''},
    ),
  );
}

/// The player is a real DOM `<iframe>`, and the browser always delivers a
/// pointer over it to the frame itself, even when Flutter has painted an
/// overlay (the stream / camera / pin menus) on a canvas above it. Flutter
/// content over an iframe is visible but not clickable: the tap reaches the
/// player underneath, which is why selecting a stream from the language
/// menu did nothing while the video paused instead.
///
/// While one of those menus is open the toolbar calls this with
/// `interactive: false` so the click reaches Flutter's overlay. The frame
/// itself keeps playing; only its own controls are paused for the moment
/// the menu is open.
void setBrowserBroadcastVideoFrameInteractive(
  WebViewController? controller, {
  required bool interactive,
}) {
  _frameOf(controller)?.style.pointerEvents = interactive ? 'auto' : 'none';
}

/// YouTube's volume slider has one length, whatever the player's size. In a
/// player narrower than this it hangs down over the timeline and the YouTube
/// logo, where a slip rewinds the stream or leaves for YouTube.
const double _youtubeLayoutWidth = 640;

/// Lets YouTube lay its player out at [_youtubeLayoutWidth] in a narrower
/// slot, scaled down to fit, so its slider ends well above the timeline. A
/// touch screen keeps the player's full-size buttons: it has no such slider.
void fitBrowserBroadcastVideoFrame(
  WebViewController? controller, {
  required BroadcastVideoProvider provider,
  required double width,
}) {
  final frame = _frameOf(controller);
  if (frame == null || width <= 0) return;
  final fits =
      provider != BroadcastVideoProvider.youtube ||
      width >= _youtubeLayoutWidth ||
      !web.window.matchMedia('(hover: hover) and (pointer: fine)').matches;
  final scale = fits ? 1.0 : width / _youtubeLayoutWidth;
  final size = '${100 / scale}%';
  frame.style
    ..width = size
    ..height = size
    ..transformOrigin = '0 0'
    ..transform = fits ? '' : 'scale($scale)';
}

web.HTMLIFrameElement? _frameOf(WebViewController? controller) {
  final platform = controller?.platform;
  if (platform is! WebWebViewController) return null;
  final params = platform.params;
  if (params is! WebWebViewControllerCreationParams) return null;
  // The controller exposes its iframe through the creation params (the
  // plugin has no style setter). Web-only, and the frame is ours.
  // ignore: invalid_use_of_visible_for_testing_member
  return params.iFrame;
}

bool _playerFocusReleaseInstalled = false;

/// Hands keyboard focus back to Flutter when the user clicks anywhere on
/// the page after using the player.
///
/// A click inside the player moves DOM focus into its `<iframe>`, and from
/// then on every key press is delivered to the player's document, never to
/// this window, where Flutter listens. Flutter's own pointer-down handling
/// cannot recover from that: it suppresses the browser's default focus move
/// and refocuses its view only when the focused element lies outside it,
/// and the player frame is mounted inside the view. So after touching the
/// video, clicking the notation selected the move but the arrow keys (and
/// every other shortcut) stayed dead until the page was reloaded.
///
/// A pointer-down that reaches this window never came from inside the
/// player (the frame swallows its own events), so whenever the player still
/// holds focus at that moment, focus returns to the Flutter view that hosts
/// it. Flutter keeps its own focused node across the round trip, so keys
/// reach whatever the click focused.
void _installPlayerFocusRelease() {
  if (_playerFocusReleaseInstalled) return;
  _playerFocusReleaseInstalled = true;
  web.window.addEventListener(
    'pointerdown',
    ((web.Event _) {
      final active = web.document.activeElement;
      if (active == null || active.tagName != 'IFRAME') return;
      final view = active.closest('flutter-view');
      if (view == null) return;
      (view as web.HTMLElement).focus(web.FocusOptions(preventScroll: true));
    }).toJS,
    // Capture, so focus is back before Flutter handles the same press.
    true.toJS,
  );
}

final _players = Expando<_ProviderPlayer>('broadcast-video-player');

/// Frames the provider's player in the page itself, without the site's embed
/// page in between. Twitch and YouTube take commands only from the page that
/// frames them, so this is also what lets the next stream start in the player
/// already on screen: about 0.2 s, where a new player takes about 2 s.
///
/// [sound] is how this stream was left; null follows the remembered setting.
/// [onReport] gets each of the player's own reports, partial as they come.
///
/// The embed page (chessever_web_frontend, `/embed/video`) stays the native
/// apps' player; its URLs and its sound memory are followed here.
BrowserBroadcastVideoShow showBrowserBroadcastVideo(
  WebViewController controller, {
  required BroadcastVideoProvider provider,
  required String sourceId,
  required bool play,
  required void Function() onShown,
  required bool? sound,
  void Function(bool)? onFrameHover,
  bool privacyEnhanced = false,
  Map<String, String>? videoParameters,
  required void Function(Map<Object?, Object?> report) onReport,
}) {
  final frame = _frameOf(controller);
  if (frame == null) return BrowserBroadcastVideoShow.unsupported;
  final player = _players[controller.platform] ??= _ProviderPlayer(frame);
  player.onReport = onReport;
  return player.show(
    provider,
    sourceId,
    play: play,
    sound: sound,
    onFrameHover: onFrameHover,
    privacyEnhanced: privacyEnhanced,
    videoParameters: videoParameters,
    onShown: onShown,
  );
}

/// [forAnotherStream] mutes it for one that started with sound: that is not
/// the viewer turning sound off, so the shared setting stays.
void sendBrowserBroadcastVideo(
  WebViewController controller,
  List<Map<String, Object?>> commands, {
  bool forAnotherStream = false,
}) => _players[controller.platform]?.send(
  commands,
  forAnotherStream: forAnotherStream,
);

/// Stops the player at once and forgets it. The frame is blanked here, not
/// left to the page leaving the screen, so nothing is heard from it after.
void releaseBrowserBroadcastVideo(WebViewController controller) {
  _players[controller.platform]?.release();
  _players[controller.platform] = null;
}

/// The site's keys (`video-playback.ts`): one sound setting for every player.
const _soundKey = 'ce-video-sound.v1';
const _volumeKey = 'ce-video-volume.v1';

/// How often a player is asked to turn its sound on.
const _soundAttempts = 3;

class _ProviderPlayer {
  _ProviderPlayer(this._frame);

  final web.HTMLIFrameElement _frame;
  late final JSFunction _listener = _onMessage.toJS;
  late final JSFunction _loadListener = _onLoad.toJS;
  bool _listening = false;

  BroadcastVideoProvider? _provider;
  String _sourceId = '';
  String? _src;
  bool _play = false;
  void Function()? _onShown;
  Timer? _handshake;

  /// The player has answered, so it takes commands.
  bool _ready = false;
  bool _resume = false;

  bool _wantsSound = false;
  StreamVolumeMemory _volume = StreamVolumeMemory();
  bool _sawSound = false;
  int _unmuteTries = 0;
  bool _recovered = false;

  void Function(Map<Object?, Object?> report)? onReport;

  /// Muted for another stream, and not unmuted since.
  bool _quieted = false;
  bool _customVideo = false;
  void Function(bool)? _onFrameHover;
  late final JSFunction _enter =
      ((web.Event _) => _onFrameHover?.call(true)).toJS;
  late final JSFunction _leave =
      ((web.Event _) => _onFrameHover?.call(false)).toJS;

  void send(
    List<Map<String, Object?>> commands, {
    required bool forAnotherStream,
  }) {
    final provider = _provider;
    if (!_ready || provider == null) return;
    if (forAnotherStream) {
      _quieted = true;
      _wantsSound = false;
    }
    for (final command in commands) {
      _send(provider, command);
    }
  }

  BrowserBroadcastVideoShow show(
    BroadcastVideoProvider provider,
    String sourceId, {
    required bool play,
    required bool? sound,
    required void Function(bool)? onFrameHover,
    required bool privacyEnhanced,
    required Map<String, String>? videoParameters,
    required void Function() onShown,
  }) {
    final customVideo = videoParameters != null || privacyEnhanced;
    final inPlace =
        !_customVideo &&
        !customVideo &&
        _ready &&
        provider == _provider &&
        provider != BroadcastVideoProvider.kick &&
        _frame.src == _src;
    _customVideo = customVideo;
    _provider = provider;
    _sourceId = sourceId;
    _play = play;
    if (inPlace) {
      if (provider == BroadcastVideoProvider.twitch) {
        _resume = play;
        _twitch(twitchSetChannel, sourceId);
      } else {
        _youtube(play ? 'loadVideoById' : 'cueVideoById', [sourceId]);
      }
      return BrowserBroadcastVideoShow.switched;
    }
    _reset();
    _onFrameHover = onFrameHover;
    if (onFrameHover != null) {
      _frame.addEventListener('pointerenter', _enter);
      _frame.addEventListener('pointerleave', _leave);
    }
    _onShown = onShown;
    _wantsSound = sound ?? _read(_soundKey) == 'on';
    final volume = double.tryParse(_read(_volumeKey) ?? '');
    _volume = StreamVolumeMemory(
      volume != null && volume > 0 && volume <= 100 ? volume.round() : null,
    );
    web.window.addEventListener('message', _listener);
    _frame.addEventListener('load', _loadListener);
    _listening = true;
    _frame.src =
        _url(
          provider,
          sourceId,
          play: play,
          quiet: sound == false,
          privacyEnhanced: privacyEnhanced,
          videoParameters: videoParameters,
        ).toString();
    // As the browser writes it, to notice when something else is loaded.
    _src = _frame.src;
    if (provider == BroadcastVideoProvider.youtube) {
      // YouTube reports only to a page that says it listens, and only once
      // its player is up; its own API repeats this too.
      _handshake = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        if (timer.tick > 80) timer.cancel();
        _post(
          jsonEncode({
            'event': 'listening',
            'id': _frame.id,
            'channel': 'widget',
          }).toJS,
        );
      });
    }
    return BrowserBroadcastVideoShow.loading;
  }

  void release() {
    final playing = _src != null;
    _reset();
    if (playing) _frame.src = 'about:blank';
  }

  void _reset() {
    _handshake?.cancel();
    _handshake = null;
    if (_listening) {
      web.window.removeEventListener('message', _listener);
      _frame.removeEventListener('load', _loadListener);
      _listening = false;
    }
    if (_onFrameHover != null) {
      _frame.removeEventListener('pointerenter', _enter);
      _frame.removeEventListener('pointerleave', _leave);
      _onFrameHover = null;
    }
    _src = null;
    _onShown = null;
    _ready = _resume = _sawSound = _recovered = _quieted = false;
    _unmuteTries = 0;
  }

  static Uri _url(
    BroadcastVideoProvider provider,
    String sourceId, {
    required bool play,
    required bool quiet,
    required bool privacyEnhanced,
    required Map<String, String>? videoParameters,
  }) => switch (provider) {
    // Both start muted, which browsers allow; the remembered sound follows
    // once they play.
    BroadcastVideoProvider.twitch => Uri.https('player.twitch.tv', '/', {
      'channel': sourceId,
      'parent': Uri.base.host,
      'autoplay': '$play',
      'muted': 'true',
    }),
    BroadcastVideoProvider.youtube => Uri.https(
      privacyEnhanced ? 'www.youtube-nocookie.com' : 'www.youtube.com',
      '/embed/$sourceId',
      {
        ...?videoParameters,
        if (videoParameters?['loop'] == '1') 'playlist': sourceId,
        'autoplay': play ? '1' : '0',
        'playsinline': '1',
        'enablejsapi': '1',
        'origin': Uri.base.origin,
        'mute': '1',
      },
    ),
    // Kick has no way to unmute from here, so it asks for sound, unless the
    // stream was left without it or opened by itself.
    BroadcastVideoProvider.kick => Uri.https('player.kick.com', '/$sourceId', {
      'autoplay': '$play',
      'muted': '$quiet',
    }),
  };

  void _shown() {
    _onShown?.call();
    _onShown = null;
  }

  void _onLoad(web.Event _) => _shown();

  void _onMessage(web.MessageEvent event) {
    if (!event.source.strictEquals(_frame.contentWindow).toDart) return;
    var data = event.data.dartify();
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        return;
      }
    }
    if (data is! Map) return;
    final state = switch (_provider) {
      BroadcastVideoProvider.twitch
          when data['namespace'] == twitchPlayerProxy &&
              data['eventName'] == 'UPDATE_STATE' =>
        data['params'],
      BroadcastVideoProvider.youtube
          when data['event'] == 'initialDelivery' ||
              data['event'] == 'infoDelivery' =>
        data['info'],
      _ => null,
    };
    if (state is! Map) return;
    _ready = true;
    _handshake?.cancel();
    _shown();
    onReport?.call(state);
    final muted = state['muted'];
    if (_provider == BroadcastVideoProvider.twitch) {
      final playback = state['playback'];
      if (_resume && playback == 'Ready' && state['channelName'] == _sourceId) {
        _resume = false;
        _twitch(twitchPlay, null);
      }
      _syncTwitch(
        muted is bool ? muted : null,
        playing: switch (playback) {
          'Playing' => true,
          'Idle' || 'Ready' => false,
          _ => null,
        },
      );
    } else {
      final volume = state['volume'];
      _syncYoutube(
        muted is bool ? muted : null,
        volume is num && volume >= 0 && volume <= 100 ? volume.round() : null,
      );
    }
  }

  /// The embed page's rules (`video-sound.ts`): the remembered sound is
  /// restored once the stream plays, and only sound the viewer heard, then
  /// changed, is remembered.
  void _syncTwitch(bool? muted, {required bool? playing}) {
    if (_wantsSound &&
        muted == true &&
        playing == true &&
        !_sawSound &&
        _unmuteTries < _soundAttempts) {
      _unmuteTries++;
      _twitch(twitchSetMuted, false);
    } else if (_unmuteTries > 0 &&
        muted == false &&
        playing == false &&
        !_sawSound &&
        !_recovered &&
        _play) {
      // The browser stopped it for making sound without a click: better
      // playing muted than stopped.
      _recovered = true;
      _twitch(twitchSetMuted, true);
      _twitch(twitchPlay, null);
    }
    _rememberSound(muted, playing: playing);
  }

  void _syncYoutube(bool? muted, int? volume) {
    final (:restore, :remember) = _volume.read(volume);
    if (restore != null) _youtube('setVolume', [restore]);
    if (remember != null) _write(_volumeKey, '$remember');
    if (_wantsSound &&
        muted == true &&
        !_sawSound &&
        _unmuteTries < _soundAttempts) {
      _unmuteTries++;
      _youtube('unMute', const []);
    }
    _rememberSound(muted, playing: null);
  }

  void _rememberSound(bool? muted, {required bool? playing}) {
    if (muted == false && playing != false) {
      _sawSound = true;
      _quieted = false;
      _write(_soundKey, 'on');
    } else if (muted == true && _sawSound && !_quieted) {
      _write(_soundKey, null);
    }
  }

  void _twitch(int command, Object? params) =>
      _send(BroadcastVideoProvider.twitch, twitchCommand(command, params));

  void _youtube(String command, List<Object> args) =>
      _send(BroadcastVideoProvider.youtube, youtubeCommand(command, args));

  void _send(BroadcastVideoProvider provider, Map<String, Object?> command) =>
      _post(
        provider == BroadcastVideoProvider.youtube
            ? jsonEncode(command).toJS
            : command.jsify(),
      );

  // Nothing in these messages is private, and until the player is there the
  // frame has no origin of its own to name.
  void _post(JSAny? message) =>
      _frame.contentWindow?.postMessage(message, '*'.toJS);

  static String? _read(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  void _write(String key, String? value) {
    // A temporary preview must never change the next stream's defaults.
    if (_onFrameHover != null) return;
    try {
      if (value == null) {
        web.window.localStorage.removeItem(key);
      } else if (web.window.localStorage.getItem(key) != value) {
        web.window.localStorage.setItem(key, value);
      }
    } catch (_) {
      // Storage is optional.
    }
  }
}
