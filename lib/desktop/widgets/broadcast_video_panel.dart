import 'package:chessever/desktop/auth/web_account.dart';
import 'desktop_toast.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/utils/analysis_video_order.dart';
import 'package:chessever/providers/game_video_sources_provider.dart';
import 'package:chessever/utils/youtube_video.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_windows/webview_all_windows.dart'
    show WindowsWebViewController;
import 'package:webview_all_wkwebview/webview_all_wkwebview.dart'
    show PlaybackMediaTypes, WebKitWebViewControllerCreationParams;
// Runs on window_manager's nativeapi-backed legacy bridge.
// ignore_for_file: deprecated_member_use
import 'package:chessever/web/shims/window_manager.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/state/board_picture_in_picture_mode.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/desktop/widgets/library/game_video_submission.dart'
    show sendGameVideoForReview;
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/broadcast_video_visibility_provider.dart';
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/broadcast_video_player_retention.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/web/broadcast_video_frame.dart';

/// Builds a panel's stream list, given the room to leave at its start.
typedef BroadcastVideoToolbarBuilder = Widget Function(double leadingInset);

/// Hands a panel's stream list to the page around it. Null while the event
/// has no streams.
class BroadcastVideoToolbarHost
    extends ValueNotifier<BroadcastVideoToolbarBuilder?> {
  BroadcastVideoToolbarHost() : super(null);

  bool _disposed = false;

  /// Takes back [toolbar] of a panel that is gone, unless another panel has
  /// put its own here meanwhile.
  void _release(BroadcastVideoToolbarBuilder? toolbar) {
    // The page is still being taken apart in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && toolbar != null && value == toolbar) value = null;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Inline stream picker and player for the Board workspace.
///
/// Parity port of the web broadcast Board screen's `VideoStreams`: the
/// editor-curated Twitch / YouTube / Kick list for the game's round (or
/// tour) is polled every 30 seconds, grouped by language, and the selected
/// stream plays inline. The player is a real WebView (WKWebView on macOS,
/// WebView2 composited as a Flutter texture on Windows, an <iframe> in the
/// web build at app.chessever.com) showing
/// chessever.com's own `/embed/video` document, so the provider is framed by
/// the site exactly as in the browser: no provider player is ever loaded
/// top-level, and no referrer or `parent` is asserted by the app itself.
///
/// Renders nothing while the scope has no configured streams, so the rail
/// collapses to the notation panel for ordinary analysis tabs.
class BroadcastVideoPanel extends ConsumerStatefulWidget {
  const BroadcastVideoPanel({
    super.key,
    required this.tourId,
    this.gameId = '',
    this.gamePgn,
    this.completed = false,
    required this.tournamentStorageId,
    this.roundId,
    this.active = true,
    this.maxPlayerHeight,
    this.maxPlayerWidth,
    this.eventOverview = false,
    this.clientPlatform = BroadcastVideoClientPlatform.desktop,
    this.surfaceSelected = true,
    this.onClose,
    this.onAvailabilityChanged,
    this.onLeastSize,
    this.onAddVideo,
    this.analysisLookup,
    this.collectionVideo,
    this.localVideoKey,
    this.localVideoPgn,
    this.localVideosSendForReview = false,
    this.toolbarLeadingInset,
    this.compactToolbar = false,
    this.toolbarHost,
    this.onPlayerShown,
    this.opensItself = false,
    this.streamsExpected = false,
    this.waits = false,
    this.onOpenChosen,
    this.watch,
  });

  /// One line over the player: the source, which opens the list of the
  /// others, and the button that closes the player.
  final bool compactToolbar;

  /// Non-null stands the stream list at the end of its line, past this much
  /// room, for a page whose own tabs share the line.
  final double? toolbarLeadingInset;

  /// Non-null leaves the stream list to the page, which shows it apart from
  /// the player (in its header, say). The panel then builds the player alone.
  final BroadcastVideoToolbarHost? toolbarHost;

  /// Whether an event's stream opens without a click, always without sound.
  /// Null while the page does not know yet; the first answer counts.
  final bool? opensItself;

  /// The event is known to have streams, so an opening player keeps its place
  /// on the page while the list of them is still on its way.
  final bool streamsExpected;

  /// The page still has something more important to load. A stream nobody has
  /// clicked in the meantime keeps its place and starts after it.
  final bool waits;

  /// The viewer opened or closed an event's stream themselves.
  final ValueChanged<bool>? onOpenChosen;

  /// Whether the player's place is on the page, after every change of it.
  final ValueChanged<bool>? onPlayerShown;

  /// A public Watch route owns its stream selection, independently of the
  /// Board pane's per-event playback preferences.
  final ({
    ResolvedBroadcastVideoStreams playlist,
    String streamId,
    ValueChanged<BroadcastVideoStream> onSelect,
  })?
  watch;

  /// Tournament that owns the game on the board.
  final String tourId;
  final String gameId;
  final String? gamePgn;
  final bool completed;

  /// What the panel asks Gamebase for this game's analysis videos. Null
  /// keeps the legacy (gameId, gamePgn) lookup. The board passes the phone
  /// app's lookup rules: a private game sends nothing (empty id, no PGN),
  /// so neither its PGN nor any video metadata leaves the device for it.
  final ({String gameId, String? pgn})? analysisLookup;

  /// The video a published collection attached to the game on the board, for
  /// a reader who may watch it. Never looked up: it came with the game.
  final CollectionGameVideo? collectionVideo;

  /// Where this game's reader-added videos are kept on the device
  /// ([desktopLocalGameVideoKey]). Null shows remote videos only.
  final String? localVideoKey;

  /// Current game PGN for retrying unsent YouTube review requests (even on
  /// live games where [analysisLookup.pgn] is intentionally null for reads).
  final String? localVideoPgn;

  /// Whether unsent local YouTube videos on this game go to ChessEver for
  /// review (a game ChessEver provides). The panel retries quietly.
  final bool localVideosSendForReview;

  /// When non-null, renders the circular "+" button at the leftmost corner of
  /// the stream circles row so readers can attach a local stream or analysis
  /// video (and shows the add bar even before any stream exists on desktop).
  final VoidCallback? onAddVideo;

  /// Whether the owning Board tab is the foreground surface. Inactive tabs
  /// keep rendering the player in place (the tab stack hides them) for a
  /// short grace so a switch-back keeps the same webview; after that they
  /// blank it so a hidden tab cannot keep a stream (and its audio) playing.
  final bool active;

  /// Optional cap when there are other panels below the player.
  final double? maxPlayerHeight;
  final double? maxPlayerWidth;

  /// The event overview starts with just the stream options, like the website.
  final bool eventOverview;
  final BroadcastVideoClientPlatform clientPlatform;

  /// The compact workspace can discover sources before the Watch view opens.
  final bool surfaceSelected;
  final VoidCallback? onClose;
  final ValueChanged<bool>? onAvailabilityChanged;

  /// Told the smallest player the selected stream's provider allows, also
  /// while [surfaceSelected] is off, so its owner can make room first.
  final ValueChanged<Size>? onLeastSize;

  /// Round of the game on the board, when known. The API resolves stream
  /// inheritance round → tour → group, so the panel asks for the narrowest
  /// scope it has.
  final String? roundId;

  /// Stable owning event identity for session stream choice and durable
  /// visibility, independent of the current round or inherited source.
  final String tournamentStorageId;

  static String _eventLeftKey(String? tabId, String tournamentStorageId) =>
      '$tabId|event|ce-video.v1:$tournamentStorageId';

  /// Whether an event's page left a stream open in this tab. Its panel opens
  /// that stream again, so the page can make room for it from the start.
  static bool eventStreamLeftOpen(
    BuildContext context,
    Map<String, StreamLeft> streamsLeft,
    String tournamentStorageId,
  ) => streamsLeft.containsKey(
    _eventLeftKey(DesktopTabScope.maybeOf(context), tournamentStorageId),
  );

  @override
  ConsumerState<BroadcastVideoPanel> createState() =>
      _BroadcastVideoPanelState();
}

class _BroadcastVideoPanelState extends ConsumerState<BroadcastVideoPanel> {
  /// Shared across panels: the first panel starts the environment and every
  /// later one awaits that same future instead of assuming it finished.
  static Future<void>? _windowsEnvironment;

  WebViewController? _controller;
  String? _loadedEmbedUrl;
  BroadcastVideoStreamIdentity? _loadedStreamIdentity;
  String? _loadedStreamId;
  ResolvedBroadcastVideoStreams? _lastResolvedBroadcast;
  String? _lastResolvedTourId;
  bool _overviewVideoVisible = false;

  /// [BroadcastVideoPanel.opensItself] was answered, or the viewer was faster.
  bool _openingDecided = false;

  /// Nobody asked for this stream yet, so it starts without sound.
  bool _openedItself = false;

  /// The viewer has clicked a stream or the camera on this page.
  bool _asked = false;
  bool get _waits => widget.waits && !_asked;
  bool _watchVideoVisible = true;

  /// A stream / pin menu is painted over the player. The web player is a
  /// real iframe DOM element under that Flutter canvas, so it must ignore
  /// pointer events while the menu is open or the click lands on the video.
  bool _toolbarMenuOpen = false;

  /// Flutter content outside this panel is painted over the player (the
  /// phone title's games panel), read from [BroadcastVideoFrameCover]. Same
  /// rule as [_toolbarMenuOpen]: the frame must let those pointers through.
  bool _coveredByOverlay = false;

  bool get _frameInteractive =>
      !_toolbarMenuOpen && !_coveredByOverlay && openMenusOverVideo.value == 0;

  void _onMenusOverVideo() => setBrowserBroadcastVideoFrameInteractive(
    _controller,
    interactive: _frameInteractive,
  );

  /// The embed document failed to arrive or did not carry a player (site
  /// unreachable, route missing): show a fallback for the broken frame.
  bool _frameFailed = false;
  bool _analysisRequested = false;
  bool? _reportedAvailability;

  /// Quiet review-send attempts already made this panel's life, keyed by
  /// game, video and the PGN length they were attempted with, so a live
  /// game is retried once its PGN exists.
  final Set<String> _unsentAttempts = {};

  ({String gameId, String? pgn}) get _lookup =>
      widget.analysisLookup ?? (gameId: widget.gameId, pgn: widget.gamePgn);

  /// A failed frame (site unreachable, page not deployed yet) retries on its
  /// own a few times with growing pauses, and at once from the row's Retry
  /// action. Bounded on purpose: a site that stays down must not be asked
  /// for a player forever. The providers are never in this loop; they are
  /// only reached once our own page has delivered its frame.
  static const List<Duration> _retryBackoff = <Duration>[
    Duration(seconds: 45),
    Duration(seconds: 90),
    Duration(minutes: 3),
  ];
  Timer? _retryTimer;
  int _autoRetries = 0;

  /// Leaving the tab or hiding the window does not blank the player at once:
  /// a quick switch back keeps the same player instead of asking the
  /// provider for it again. After the grace the player is blanked, so
  /// nothing keeps playing from a screen the user is not viewing.
  static const Duration _stopGrace = Duration(seconds: 20);
  Timer? _stopTimer;

  /// Windows only. WebView2 is drawn into a Flutter texture, so when the
  /// player's own fullscreen button puts an element in full screen, WebView2
  /// can only size it to the WebView's widget box: the rail slot. While
  /// `ContainsFullScreenElementChanged` is set, the panel moves the same
  /// player into a window-filling root overlay and takes the main window
  /// full screen. macOS needs none of this: WebKit opens a full-screen
  /// window of its own once the preference is on.
  ///
  /// The move goes through [_playerKey], so Flutter carries the player's
  /// element, State and texture across in one frame: nothing is disposed,
  /// the WebView2 controller is untouched, and the stream keeps playing. Only
  /// the reported surface size changes. An unkeyed remount (a new player
  /// State) is what restarted streams in later Board tabs, and is never
  /// used here.
  final GlobalKey _playerKey = GlobalKey(
    debugLabel: 'desktop-broadcast-video-player',
  );
  OverlayEntry? _fullscreenEntry;
  bool _restoreWindowFromFullscreen = false;

  /// The app tab this player belongs to, for the speaker icon on it.
  String? _tabId;
  late TabStreamSoundNotifier _tabSound;
  StreamSound? _sound;

  /// The player as it reports itself, and what it was asked to do.
  StreamSoundReader _player = StreamSoundReader();
  BroadcastVideoProvider? _playerProvider;
  bool _askedToPlay = true;

  // Only the hovered card owns a temporary player. Leave the main player's
  // controller and selection intact, including the viewer's original volume.
  WebViewController? _preview;
  StreamPreviewPlayback? _previewPlayback;
  bool _anotherStreamStarted = false;

  /// How long the main player stays quiet after a preview: on the way to the
  /// next one, or to the stream just picked, it must not start up between.
  static const _previewGap = Duration(milliseconds: 700);
  Timer? _previewEnd;

  /// The player changed its stream while it was quiet for a preview. If the
  /// new one still plays muted, it is asked once more.
  bool _owesSound = false;
  bool get _previewing => _preview != null || _previewEnd != null;

  /// The preview as it reports itself. Its own controls can unmute it.
  StreamSoundReader _previewPlayer = StreamSoundReader();
  bool _previewAudible = false;

  WebViewController _startPreview(
    BroadcastVideoStream stream,
    Uri? page,
    ValueChanged<bool> onFrameHover,
  ) {
    final controller = _createController();
    _closePreview();
    _previewEnd?.cancel();
    _previewEnd = null;
    _preview = controller;
    final provider = _playerProvider;
    var playback = _previewPlayback;
    // Coming from another preview, the main player is quiet already.
    if (playback == null) {
      _anotherStreamStarted = false;
      if (provider != null) {
        playback =
            _previewPlayback = StreamPreviewPlayback(
              provider,
              _sound,
              playing: _player.playing,
            );
        if (provider == BroadcastVideoProvider.kick) {
          _quietNativeKick(true);
        } else {
          final commands = playback.enter;
          if (commands.isNotEmpty) {
            _send(commands, forAnotherStream: playback.audible);
          }
        }
      }
    }
    final sound = (playback?.audible ?? false) && !_anotherStreamStarted;
    if (kIsWeb) {
      showBrowserBroadcastVideo(
        controller,
        provider: stream.provider,
        sourceId: stream.sourceId,
        play: true,
        sound: sound,
        privacyEnhanced: stream.publication?.madeForKids == true,
        videoParameters: _videoParameters(stream),
        onFrameHover: onFrameHover,
        onReport: (report) => _onPreviewReport(controller, report),
        onShown: () {},
      );
    } else {
      _ignoreWebViewFailure(
        _loadNativePreview(controller, page!, stream, sound),
      );
    }
    return controller;
  }

  // Kick has no player API. Native webviews can still silence its audio
  // independently of the volume the viewer chose in the provider frame.
  void _quietNativeKick(bool quiet) {
    final main = _controller;
    if (kIsWeb || main == null) return;
    _ignoreWebViewFailure(
      (hostIsMacOS
              ? main.setMediaPlaybackSuspended(quiet)
              : main.setAudioMuted(quiet))
          .then<void>((_) {}),
    );
  }

  /// One sound at a time over all tabs, previews included.
  void _onPreviewReport(
    WebViewController controller,
    Map<Object?, Object?> report,
  ) {
    if (controller != _preview) return;
    _setPreviewAudible(_previewPlayer.read(report) == StreamSound.audible);
  }

  void _setPreviewAudible(bool audible) {
    if (audible == _previewAudible) return;
    _previewAudible = audible;
    if (audible) {
      _tabSound.soundStarted(this, _quiet);
    } else if (_sound != StreamSound.audible &&
        _playerProvider != BroadcastVideoProvider.kick) {
      _tabSound.soundStopped(this);
    }
  }

  void _closePreview() {
    final controller = _preview;
    if (controller == null) return;
    _preview = null;
    _setPreviewAudible(false);
    _previewPlayer = StreamSoundReader();
    releaseBrowserBroadcastVideo(controller);
    final platform = controller.platform;
    if (platform is WindowsWebViewController) {
      _ignoreWebViewFailure(platform.dispose());
    } else if (!kIsWeb) {
      _ignoreWebViewFailure(controller.loadRequest(Uri.parse('about:blank')));
    }
  }

  /// The pointer left the preview, or its stream was picked.
  void _leavePreview(WebViewController controller) {
    if (controller != _preview) return;
    _closePreview();
    if (_previewPlayback != null) _previewEnd = Timer(_previewGap, _endPreview);
  }

  /// The main player goes on at once, unless [restore] is false.
  void _endPreview({bool restore = true}) {
    _closePreview();
    final playback = _takePreviewPlayback();
    if (playback == null) return;
    if (playback.provider == BroadcastVideoProvider.kick) {
      _quietNativeKick(false);
    }
    if (restore &&
        mounted &&
        _loadedEmbedUrl != null &&
        playback.provider == _playerProvider) {
      _send(playback.leave(restoreSound: !_anotherStreamStarted));
    }
  }

  StreamPreviewPlayback? _takePreviewPlayback() {
    _previewEnd?.cancel();
    _previewEnd = null;
    final playback = _previewPlayback;
    _previewPlayback = null;
    return playback;
  }

  // Native players keep the site's real embedding origin. First load the
  // site's document without autoplay, then start its frame with the desired
  // sound. Only the outer, ChessEver-owned document runs this script.
  Future<void> _loadNativePreview(
    WebViewController controller,
    Uri page,
    BroadcastVideoStream stream,
    bool sound,
  ) async {
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    if (_preview != controller) return;
    await controller.addJavaScriptChannel(
      _soundChannel,
      onMessageReceived: (message) {
        if (jsonDecode(message.message) case final Map<String, dynamic> report) {
          _onPreviewReport(controller, report);
        }
      },
    );
    if (_preview != controller) return;
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _playerNavigation,
        onPageFinished: (_) {
          if (_preview != controller) return;
          _ignoreWebViewFailure(
            controller.runJavaScript('''
(() => {
  const original = document.querySelector('iframe');
  if (!original || original.dataset.preview) return;
  const youtube = ${stream.provider == BroadcastVideoProvider.youtube};
  // A frame of its own. The page knows only the one it was made with: it can
  // neither turn the preview's sound on, as the viewer last had it, nor
  // remember what is done to it.
  const frame = original.cloneNode();
  frame.removeAttribute('id');
  frame.dataset.preview = 'true';
  const url = new URL(original.src);
  url.searchParams.set('autoplay', youtube ? '1' : 'true');
  url.searchParams.set(youtube ? 'mute' : 'muted',
    youtube ? '${sound ? 0 : 1}' : '${!sound}');
  frame.src = url.toString();
  // YouTube's volume slider needs this width (EmbedVideoAudio on the site).
  const fit = () => {
    const narrow = youtube && innerWidth > 0 && innerWidth < 640
      && matchMedia('(hover: hover) and (pointer: fine)').matches;
    const scale = narrow ? innerWidth / 640 : 1;
    frame.style.width = frame.style.height = 100 / scale + '%';
    frame.style.transformOrigin = '0 0';
    frame.style.transform = narrow ? 'scale(' + scale + ')' : 'translateZ(0)';
  };
  fit();
  addEventListener('resize', fit);
  let last = '';
  addEventListener('message', (event) => {
    if (event.source !== frame.contentWindow) return;
    let data = event.data;
    if (typeof data === 'string') {
      try { data = JSON.parse(data); } catch { return; }
    }
    const state = data && (data.eventName === 'UPDATE_STATE' ? data.params : data.info);
    if (!state || typeof state !== 'object') return;
    const report = JSON.stringify({
      playback: state.playback,
      playerState: state.playerState,
      muted: state.muted,
      volume: state.volume,
    });
    if (report === '{}' || report === last) return;
    last = report;
    $_soundChannel.postMessage(report);
  });
  original.replaceWith(frame);
  // YouTube reports only to a page that says it listens.
  let asked = 0;
  const asking = youtube && setInterval(() => {
    if (last || ++asked > 120) return clearInterval(asking);
    frame.contentWindow.postMessage(
      '{"event":"listening","id":"preview","channel":"widget"}', '*');
  }, 250);
})();
'''),
          );
        },
      ),
    );
    if (_preview != controller) return;
    // Analysis URLs carry their own autoplay preference. Never start the
    // original frame with that preference before the preview takes over.
    final url =
        stream.isAnalysis
            ? page.replace(
              queryParameters: {
                'url':
                    Uri.https('www.youtube.com', '/watch', {
                      'v': stream.sourceId,
                      ...?_videoParameters(stream),
                      'autoplay': '0',
                      'mute': '1',
                    }).toString(),
              },
            )
            : page;
    await controller.loadRequest(url);
  }

  Map<String, String>? _videoParameters(BroadcastVideoStream stream) {
    if (!stream.isAnalysis ||
        stream.provider != BroadcastVideoProvider.youtube) {
      return null;
    }
    try {
      return YoutubeVideo.parse(stream.url).parameters;
    } on FormatException {
      return null;
    }
  }

  void _onReport(Map<Object?, Object?> report) {
    // Temporary mute / pause reports must not become the saved tab state.
    if (_previewing) {
      if (report['muted'] == false &&
          _playerProvider != null &&
          (_previewPlayback?.audible == true ||
              report['playerState'] == 1 ||
              report['playback'] == 'Playing')) {
        _send(
          streamMuteCommands(_playerProvider!, muted: true, turnedDown: false),
          forAnotherStream: _previewPlayback?.audible == true,
        );
      }
      return;
    }
    final sound = _player.read(report);
    if (_owesSound && sound != null) {
      _owesSound = false;
      if (sound == StreamSound.muted) {
        _send(
          streamMuteCommands(_playerProvider!, muted: false, turnedDown: false),
        );
      }
    }
    if (_quietUntil case final until? when _player.muted == false) {
      _quietUntil = null;
      if (_playerProvider case final provider?
          when DateTime.now().isBefore(until)) {
        _send(
          streamMuteCommands(provider, muted: true, turnedDown: false),
          forAnotherStream: true,
        );
        return;
      }
    }
    _onSound(sound);
    // Muted or unmuted from its tab while hidden: that is how to go on.
    final left = _streamsLeft[_leftKey];
    final muted = _player.muted;
    if (!widget.active && left != null && muted != null) {
      _streamsLeft[_leftKey] = (
        streamId: left.streamId,
        playing: left.playing,
        muted: muted,
      );
    }
  }

  /// Until then an app's player that turns its remembered sound on is muted.
  DateTime? _quietUntil;

  void _newPlayer(BroadcastVideoProvider? provider, {bool quiet = false}) {
    _quietUntil =
        quiet && !kIsWeb
            ? DateTime.now().add(const Duration(seconds: 15))
            : null;
    final previous = _playerProvider;
    _owesSound = false;
    _player = StreamSoundReader();
    _playerProvider = provider;
    _onSound(null);
    final tabs = _tabSound;
    // Kick starts with sound and never says so.
    if (provider == BroadcastVideoProvider.kick && !quiet) {
      scheduleMicrotask(() => tabs.soundStarted(this, _quiet));
    } else if (previous == BroadcastVideoProvider.kick) {
      scheduleMicrotask(() => tabs.soundStopped(this));
    }
  }

  /// Another stream started with sound.
  void _quiet() {
    _anotherStreamStarted = true;
    _endPreview();
    final provider = _playerProvider;
    if (!mounted || provider == null) return;
    if (provider == BroadcastVideoProvider.kick) {
      // It takes no commands. The one on screen is left to the viewer.
      if (!widget.active) _stopPlaybackNow();
      return;
    }
    _send(
      streamMuteCommands(provider, muted: true, turnedDown: false),
      forAnotherStream: true,
    );
  }

  late Map<String, StreamLeft> _streamsLeft;
  bool _windowVisible = true;
  Timer? _continueTimer;

  /// An event page and a board of the same event can take turns in one tab;
  /// each keeps its own.
  String get _leftKey =>
      widget.eventOverview
          ? BroadcastVideoPanel._eventLeftKey(
            _tabId,
            widget.tournamentStorageId,
          )
          : '$_tabId|board|$_storageKey';

  /// Called as the stream's page leaves the screen, before the player hears
  /// of it: Twitch pauses itself as soon as it is hidden.
  void _rememberLeft() {
    final streamId = _loadedStreamId;
    if (_loadedEmbedUrl == null || streamId == null) return;
    _streamsLeft[_leftKey] = (
      streamId: streamId,
      playing: _player.playing ?? _askedToPlay,
      muted: _player.muted,
    );
  }

  /// Back on screen with the player still there: one that paused itself goes
  /// on. One that is gone is loaded again as it was left ([_loadEmbed]).
  void _continueKeptPlayer() {
    if (!_hasPreservedPlayer) return;
    final left = _streamsLeft.remove(_leftKey);
    if (left == null || !left.playing) return;
    _continueTimer?.cancel();
    // It first has to notice that it is visible again.
    _continueTimer = Timer(const Duration(milliseconds: 400), () {
      final provider = _playerProvider;
      if (!mounted || !widget.active || provider == null) return;
      if (_player.playing == false) _send(streamPlayCommands(provider));
    });
  }

  late DesktopTabsNotifier _tabs;
  bool get _tabIsOpen =>
      _tabId == null || _tabs.currentState.tabs.any((tab) => tab.id == _tabId);

  /// True when another page took this one's place. False for a tab the viewer
  /// picked themselves: there the stream plays on, and the speaker on its tab
  /// says so.
  bool get _leftForAnotherPage {
    final tabId = _tabId;
    if (tabId == null) return false;
    final tabs = ref.read(desktopTabsProvider.notifier);
    return tabs.currentState.activeId != tabId && !tabs.activeTabWasPicked;
  }

  void _onSound(StreamSound? sound) {
    if (_sound == sound) return;
    _sound = sound;
    final tabId = _tabId;
    final tabs = _tabSound;
    // Players are also stopped while widgets build or go away.
    scheduleMicrotask(() {
      if (sound == StreamSound.audible) {
        tabs.soundStarted(this, _quiet);
      } else {
        tabs.soundStopped(this);
      }
      if (tabId == null) return;
      tabs.report(
        tabId,
        this,
        sound == null ? null : (sound: sound, toggle: _toggleSound),
      );
    });
  }

  /// One player beside several boards passes from tab to tab: the speaker
  /// goes along to the tab it now belongs to.
  void _moveSoundFrom(String tabId) {
    final tabs = _tabSound;
    scheduleMicrotask(() {
      tabs.report(tabId, this, null);
      final now = _tabId;
      final sound = _sound;
      if (!mounted || now == null || sound == null) return;
      tabs.report(now, this, (sound: sound, toggle: _toggleSound));
    });
  }

  void _toggleSound() {
    _endPreview();
    final sound = _sound;
    final provider = _playerProvider;
    if (sound == null || provider == null) return;
    _send(
      streamMuteCommands(
        provider,
        muted: sound == StreamSound.audible,
        turnedDown: _player.turnedDown,
      ),
    );
  }

  void _send(
    List<Map<String, Object?>> commands, {
    bool forAnotherStream = false,
  }) {
    final controller = _controller;
    if (controller == null) return;
    if (kIsWeb) {
      return sendBrowserBroadcastVideo(
        controller,
        commands,
        forAnotherStream: forAnotherStream,
      );
    }
    if (forAnotherStream) {
      _ignoreWebViewFailure(
        controller.runJavaScript(
          'window.__chesseverQuiet = window.__chesseverQuiet || 1;',
        ),
      );
    }
    for (final command in commands) {
      final message = jsonEncode(
        _playerProvider == BroadcastVideoProvider.youtube
            ? jsonEncode(command)
            : command,
      );
      _ignoreWebViewFailure(
        controller.runJavaScript(
          'document.querySelector("iframe")?.contentWindow'
          '?.postMessage($message, "*");',
        ),
      );
    }
  }

  void _releasePlayer(WebViewController controller) {
    _endPreview(restore: false);
    releaseBrowserBroadcastVideo(controller);
    _newPlayer(null);
  }

  static const _soundChannel = 'ChessEverStreamSound';

  /// Runs in the site's own embed page, which the providers report to, and
  /// passes on what the tab's speaker icon needs. It goes in while the page
  /// still loads, because YouTube gives its full state only once.
  ///
  /// The page remembers sound that is turned off as the viewer's wish for all
  /// streams. When the app did it for another stream (`__chesseverQuiet`: 1
  /// asked, 2 done), that wish stays as it is until there is sound again.
  static const _soundScript = '''
(() => {
  if (window.__chesseverStreamSound) return;
  window.__chesseverStreamSound = true;
  for (const name of ['removeItem', 'setItem']) {
    const own = Storage.prototype[name];
    Storage.prototype[name] = function (key, value) {
      if (key === 'ce-video-sound.v1' && value !== 'on' && window.__chesseverQuiet) return;
      return own.apply(this, arguments);
    };
  }
  let last = '';
  addEventListener('message', (event) => {
    const frame = document.querySelector('iframe');
    if (!frame || event.source !== frame.contentWindow) return;
    let data = event.data;
    if (typeof data === 'string') {
      try { data = JSON.parse(data); } catch { return; }
    }
    const state = data && (data.eventName === 'UPDATE_STATE' ? data.params : data.info);
    if (!state || typeof state !== 'object') return;
    if (window.__chesseverQuiet && state.muted === true) {
      window.__chesseverQuiet = 2;
    } else if (window.__chesseverQuiet === 2 && state.muted === false) {
      window.__chesseverQuiet = 0;
    }
    const report = JSON.stringify({
      playback: state.playback,
      playerState: state.playerState,
      muted: state.muted,
      volume: state.volume,
    });
    if (report === '{}' || report === last) return;
    last = report;
    $_soundChannel.postMessage(report);
  });
})();
''';

  void _followNativeSound(WebViewController controller) {
    if (kIsWeb || _playerProvider == null) return;
    _ignoreWebViewFailure(controller.runJavaScript(_soundScript));
  }

  void _onNativeSound(String message) {
    if (_playerProvider == null) return;
    if (jsonDecode(message) case final Map<String, dynamic> report) {
      _onReport(report);
    }
  }

  void _markFrameFailed() {
    if (!mounted || _frameFailed) return;
    setState(() => _frameFailed = true);
    _retryTimer?.cancel();
    if (_autoRetries < _retryBackoff.length) {
      _retryTimer = Timer(_retryBackoff[_autoRetries], () {
        _autoRetries++;
        _retryEmbed();
      });
    }
  }

  void _scheduleStopPlaybackAfterGrace() {
    if (_loadedEmbedUrl == null || _stopTimer != null) return;
    _stopTimer = Timer(_stopGrace, () {
      _stopTimer = null;
      if (mounted) _stopPlaybackNow();
    });
  }

  void _cancelStopGrace() {
    _stopTimer?.cancel();
    _stopTimer = null;
  }

  @override
  void didUpdateWidget(covariant BroadcastVideoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _decideOpening();
    if (oldWidget.active && !widget.active) {
      _endPreview();
      _rememberLeft();
      if (_leftForAnotherPage) {
        _cancelStopGrace();
        _stopPlaybackNow();
      }
    } else if (!oldWidget.active && widget.active) {
      _continueKeptPlayer();
    }
    if (oldWidget.tourId != widget.tourId) {
      _lastResolvedBroadcast = null;
      _lastResolvedTourId = null;
    }
    if ((oldWidget.gameId != widget.gameId ||
            oldWidget.localVideoKey != widget.localVideoKey) &&
        (_loadedEmbedUrl?.contains('/embed/analysis-video') ?? false)) {
      _stopPlaybackNow();
    }
    // Another game's collection video, or one this reader may no longer
    // watch (signed out, Premium ended), stops at once.
    if (oldWidget.collectionVideo != null &&
        oldWidget.collectionVideo != widget.collectionVideo &&
        _loadedStreamId == oldWidget.collectionVideo!.streamId) {
      _stopPlaybackNow();
    }
  }

  void _stopPlaybackNow() {
    if (_loadedEmbedUrl == null) return;
    _loadedEmbedUrl = null;
    _loadedStreamIdentity = null;
    _loadedStreamId = null;
    _exitWindowsFullscreen(leavePage: false);
    final controller = _controller;
    if (controller != null) {
      _releasePlayer(controller);
      unawaited(
        controller
            .loadRequest(Uri.parse('about:blank'))
            .catchError((Object _) {}),
      );
    }
    _playerShown();
    if (mounted) setState(() {});
  }

  void _retryEmbed() {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (!mounted) return;
    setState(() {
      _frameFailed = false;
      // Forget the failed load so the next build issues a fresh request.
      _loadedEmbedUrl = null;
      _loadedStreamIdentity = null;
      _loadedStreamId = null;
    });
  }

  /// Windows only: WebView2's environment must exist before the first
  /// controller is constructed, or the controller wins the race and creates a
  /// default environment that can no longer receive the autoplay policy.
  bool _environmentReady = !hostIsWindows;

  BroadcastVideoScope get _scope =>
      BroadcastVideoScope(tourId: widget.tourId, roundId: widget.roundId);

  String get _storageKey => 'ce-video.v1:${widget.tournamentStorageId}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final leftTab = _tabId;
    _tabId = DesktopTabScope.maybeOf(context);
    _streamsLeft = ref.read(streamsLeftProvider);
    _tabSound = ref.read(tabStreamSoundProvider.notifier);
    _tabs = ref.read(desktopTabsProvider.notifier);
    if (leftTab != null && leftTab != _tabId) _moveSoundFrom(leftTab);
    // The overview starts with the stream closed, except on the way back to
    // one that was open.
    if (widget.eventOverview &&
        _controller == null &&
        _streamsLeft.containsKey(_leftKey)) {
      _overviewVideoVisible = _openingDecided = true;
    }
    _decideOpening();
    final covered = BroadcastVideoFrameCover.coveredOf(context);
    if (covered == _coveredByOverlay) return;
    _coveredByOverlay = covered;
    setBrowserBroadcastVideoFrameInteractive(
      _controller,
      interactive: _frameInteractive,
    );
  }

  @override
  void initState() {
    super.initState();
    openMenusOverVideo.addListener(_onMenusOverVideo);
    if (hostIsWindows) {
      // WebView2 blocks autoplay with sound by default. The web embeds start
      // muted=false with autoplay on; request the same policy so the desktop
      // panel behaves identically. Idempotent across panels.
      unawaited(
        _ensureWindowsEnvironment().whenComplete(() {
          if (mounted) setState(() => _environmentReady = true);
        }),
      );
    }
  }

  void _decideOpening() {
    final opens = widget.opensItself;
    if (!widget.eventOverview || _openingDecided || opens == null) return;
    _openingDecided = true;
    if (!opens) return;
    _overviewVideoVisible = _openedItself = true;
  }

  static Future<void> _ensureWindowsEnvironment() {
    return _windowsEnvironment ??= _createWindowsEnvironment();
  }

  static Future<void> _createWindowsEnvironment() async {
    try {
      await WindowsWebViewController.ensureEnvironment(
        additionalArguments: '--autoplay-policy=no-user-gesture-required',
      );
    } catch (_) {
      // The panel still works; the provider's own play control remains.
    }
  }

  NavigationDecision _playerNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    // Provider players load inside the embed document's iframe;
    // their own sub-frame navigations are theirs to make. The one
    // exception is YouTube's passive Google sign-in frame: without
    // a signed-in browser profile it reloads itself without end
    // (`signin_passive?reload=9&reload=9…`), and the player plays
    // exactly the same without it.
    if (!request.isMainFrame) {
      return _isGoogleSignInFrame(uri)
          ? NavigationDecision.prevent
          : NavigationDecision.navigate;
    }
    if (uri.scheme == 'about') return NavigationDecision.navigate;
    if (broadcastEmbedPageHosts.contains(uri.host.toLowerCase())) {
      return NavigationDecision.navigate;
    }
    // Anything taking over the top frame is cancelled; the rail
    // stays on the embed document. Only a provider destination
    // ("Watch on Twitch", a channel page, a YouTube title) earns a
    // browser tab, and never more than one per moment: an ad or a
    // fingerprinting frame that tries the top frame in a loop must
    // not turn the user's browser into a tab fountain.
    _maybeOpenExternally(uri);
    return NavigationDecision.prevent;
  }

  WebViewController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final controller = _createController();
    if (hostIsMacOS) {
      _ignoreWebViewFailure(
        controller.setFullscreenDelegate(
          WebViewFullscreenDelegate(onEnter: (_) {}, onExit: () {}),
        ),
      );
    } else if (hostIsWindows) {
      _ignoreWebViewFailure(
        controller.setFullscreenDelegate(
          WebViewFullscreenDelegate(
            onEnter: (_) => _onWindowsFullscreenChanged(true),
            onExit: () => _onWindowsFullscreenChanged(false),
          ),
        ),
      );
    }
    // Each setter awaits the native WebView. Without the WebView2 runtime, or
    // once the controller is torn down, that future fails, and a discarded
    // failure reached the zone as fatal (CHESSEVER-1ZW/1Z4). The load below
    // surfaces the same failure as the frame fallback.
    _ignoreWebViewFailure(
      controller.setJavaScriptMode(JavaScriptMode.unrestricted),
    );
    _ignoreWebViewFailure(controller.setBackgroundColor(kBlackColor));
    if (!kIsWeb) {
      _ignoreWebViewFailure(
        controller.addJavaScriptChannel(
          _soundChannel,
          onMessageReceived: (message) => _onNativeSound(message.message),
        ),
      );
    }
    _ignoreWebViewFailure(
      controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _playerNavigation,
          onProgress: (_) => _followNativeSound(controller),
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            _markFrameFailed();
          },
          // Deliberately not filtered on the reported url: a redirect (or a
          // normalized trailing slash) would no longer match the url we asked
          // for and the frame check would never run, leaving a dead embed with
          // no fallback. Staleness is handled inside the check instead.
          onPageFinished: (_) {
            _playerShown();
            unawaited(_verifyEmbedDocument());
            _followNativeSound(controller);
          },
        ),
      ),
    );
    _controller = controller;
    // A menu or the games panel can already be open while the player slot
    // is still being created (a slow or collapsed first build); keep the
    // same hit-testing rule from the player's first frame.
    setBrowserBroadcastVideoFrameInteractive(
      controller,
      interactive: _frameInteractive,
    );
    return controller;
  }

  void _onToolbarMenuVisibilityChanged(bool open) {
    if (_toolbarMenuOpen == open) return;
    _toolbarMenuOpen = open;
    setBrowserBroadcastVideoFrameInteractive(
      _controller,
      interactive: _frameInteractive,
    );
  }

  static void _ignoreWebViewFailure(Future<void> call) {
    unawaited(call.catchError((Object _) {}));
  }

  /// No WebView2 runtime is a failed frame like any other: the rail offers
  /// a retry instead of crashing.
  Future<void> _loadEmbed(Uri url, BroadcastVideoStream? stream) async {
    try {
      _closePreview();
      final held = _takePreviewPlayback();
      final controller = _ensureController();
      var left = _streamsLeft.remove(_leftKey);
      if (left?.streamId != stream?.id) left = null;
      final quiet = _openedItself && left == null;
      // Kick has sound from the start, and the app cannot turn it off.
      final play =
          _askedToPlay =
              left?.playing ??
              widget.watch == null &&
                  !(quiet &&
                      !kIsWeb &&
                      stream?.provider == BroadcastVideoProvider.kick);
      final parameters = stream == null ? null : _videoParameters(stream);
      final shown =
          stream == null || (stream.isAnalysis && parameters == null)
              ? BrowserBroadcastVideoShow.unsupported
              : showBrowserBroadcastVideo(
                controller,
                provider: stream.provider,
                sourceId: stream.sourceId,
                play:
                    parameters == null || left != null
                        ? play
                        : parameters['autoplay'] == '1',
                privacyEnhanced: stream.publication?.madeForKids == true,
                videoParameters: parameters,
                sound: switch (left?.muted) {
                  final muted? => !muted,
                  null when quiet => false,
                  null when parameters != null => parameters['mute'] != '1',
                  null => null,
                },
                onShown: _playerShown,
                onReport: _onReport,
              );
      // A player that changes its own stream shows that itself.
      if (shown == BrowserBroadcastVideoShow.switched) {
        _player.nextStream();
        _onSound(null);
        _playerShown();
        // Quiet for the preview, it takes its sound to the new stream.
        if (held != null && held.audible && !_anotherStreamStarted) {
          _owesSound = true;
          _send(
            streamMuteCommands(held.provider, muted: false, turnedDown: false),
          );
        }
        return;
      }
      _showLoading(stream?.label);
      if (shown == BrowserBroadcastVideoShow.loading) {
        _newPlayer(stream?.provider, quiet: quiet);
        return;
      }
      _releasePlayer(controller);
      _newPlayer(stream?.provider, quiet: quiet);
      if (held?.provider == BroadcastVideoProvider.kick) {
        // The webview was silenced, not the player: lift that without a word
        // from the old stream.
        await controller
            .runJavaScript('document.querySelector("iframe")?.remove();')
            .catchError((Object _) {});
        _quietNativeKick(false);
      }
      await controller.loadRequest(
        url.queryParameters.containsKey('autoplay')
            ? url.replace(
              queryParameters: {
                ...url.queryParameters,
                'autoplay': play ? '1' : '0',
              },
            )
            : url,
      );
    } catch (_) {
      if (mounted && _loadedEmbedUrl == url.toString()) _markFrameFailed();
    }
  }

  /// The stream a new player is being loaded for, named over its slot until
  /// the player draws itself.
  String? _loadingLabel;
  Timer? _loadingTimer;

  void _showLoading(String? label) {
    if (!mounted || label == null) return;
    _loadingTimer?.cancel();
    // A player that never reports back must not stay covered.
    _loadingTimer = Timer(const Duration(seconds: 3), _playerShown);
    setState(() => _loadingLabel = label);
  }

  void _playerShown() {
    _loadingTimer?.cancel();
    _loadingTimer = null;
    if (mounted && _loadingLabel != null) setState(() => _loadingLabel = null);
  }

  WebViewController _createController() {
    final browserController = createBrowserBroadcastVideoController();
    if (browserController != null) return browserController;
    if (hostIsMacOS) {
      // Inline HTML5 playback and autoplay, matching the web's autoplay
      // behaviour. Defaults (inline false, media requires a gesture) would
      // push the embed fullscreen and demand a click.
      return WebViewController.fromPlatformCreationParams(
        WebKitWebViewControllerCreationParams(
          allowsInlineMediaPlayback: true,
          mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
        ),
      );
    }
    return WebViewController();
  }

  void _onWindowsFullscreenChanged(bool fullscreen) {
    if (!mounted) return;
    if (fullscreen) {
      _enterWindowsFullscreen();
    } else {
      // The player left full screen itself (its exit button or Esc).
      _exitWindowsFullscreen(leavePage: false);
    }
  }

  void _enterWindowsFullscreen() {
    if (_fullscreenEntry != null) return;
    final controller = _controller;
    // Only the foreground tab's playing player may take the window.
    if (controller == null || _loadedEmbedUrl == null || !widget.active) {
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = OverlayEntry(
      builder:
          (_) => Positioned.fill(
            child: Focus(
              autofocus: true,
              // Esc normally reaches WebView2 and the page exits on its own;
              // this covers the case where Flutter holds keyboard focus.
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _askPageToLeaveFullscreen();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: ColoredBox(
                color: kBlackColor,
                child: _playerView(controller),
              ),
            ),
          ),
    );
    _fullscreenEntry = entry;
    overlay.insert(entry);
    // The rail drops its keyed player in the same frame the overlay builds
    // it, so the GlobalKey moves the player instead of duplicating it.
    setState(() {});
    // A detached board window is not the main window: the overlay already
    // fills it, and window_manager only drives the main window.
    if (!ref.read(boardPictureInPictureModeProvider)) {
      unawaited(_takeWindowFullscreen());
    }
  }

  /// Returns the player to the rail and restores the window. [leavePage]
  /// also tells our embed page to leave full screen, for exits the player
  /// did not start (tab switch, hidden window, stop), so the provider's
  /// control does not stay in its "exit" state inside the rail.
  void _exitWindowsFullscreen({bool leavePage = true, bool rebuild = true}) {
    final entry = _fullscreenEntry;
    if (entry == null) return;
    _fullscreenEntry = null;
    entry.remove();
    if (rebuild && mounted) setState(() {});
    if (leavePage) _askPageToLeaveFullscreen();
    if (_restoreWindowFromFullscreen) {
      _restoreWindowFromFullscreen = false;
      unawaited(windowManager.setFullScreen(false).catchError((Object _) {}));
    }
  }

  /// Exit requested from inside a build: the overlay cannot be touched until
  /// this frame is out.
  void _scheduleExitWindowsFullscreen() {
    if (_fullscreenEntry == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _exitWindowsFullscreen();
    });
  }

  /// Runs in our own chessever.com embed document only (the top frame),
  /// never in the provider's frame.
  void _askPageToLeaveFullscreen() {
    final controller = _controller;
    if (controller == null) return;
    _ignoreWebViewFailure(
      controller.runJavaScript(
        'if (document.fullscreenElement) document.exitFullscreen();',
      ),
    );
  }

  Future<void> _takeWindowFullscreen() async {
    try {
      // Already full screen (the user's choice): leave it as it is on exit.
      if (await windowManager.isFullScreen()) return;
      // The element may already have left full screen while we asked.
      if (_fullscreenEntry == null) return;
      _restoreWindowFromFullscreen = true;
      await windowManager.setFullScreen(true);
    } catch (_) {
      // The overlay already fills the window; OS full screen is the extra.
    }
  }

  /// The one player widget. On Windows it carries [_playerKey] so it can move
  /// between the rail and the fullscreen overlay without a remount; macOS
  /// never moves it and keeps it unkeyed.
  Widget _playerView(WebViewController controller) {
    final view = WebViewWidget(controller: controller);
    if (!hostIsWindows) return view;
    return KeyedSubtree(key: _playerKey, child: view);
  }

  static bool _isGoogleSignInFrame(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 'accounts.google.com' ||
        host.endsWith('.accounts.google.com') ||
        (host.endsWith('youtube.com') &&
            uri.path.toLowerCase().contains('signin_passive'));
  }

  /// Destinations worth a browser tab: the providers' own watch pages.
  static const Set<String> _externalHosts = <String>{
    'twitch.tv',
    'www.twitch.tv',
    'm.twitch.tv',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'kick.com',
    'www.kick.com',
  };
  static const Duration _externalLaunchSpacing = Duration(seconds: 2);
  static const Duration _externalRepeatSpacing = Duration(seconds: 15);

  DateTime? _lastExternalLaunch;
  String? _lastExternalUrl;

  void _maybeOpenExternally(Uri uri) {
    if (uri.scheme != 'https' ||
        !_externalHosts.contains(uri.host.toLowerCase())) {
      return;
    }
    final now = DateTime.now();
    final last = _lastExternalLaunch;
    final url = uri.toString();
    if (last != null) {
      final since = now.difference(last);
      if (since < _externalLaunchSpacing) return;
      if (url == _lastExternalUrl && since < _externalRepeatSpacing) return;
    }
    _lastExternalLaunch = now;
    _lastExternalUrl = url;
    unawaited(launchDesktopWebUrl(uri));
  }

  /// The embed document is a bare player; a Next "not found" or error page
  /// (route not deployed, site down) has no frame at all and should be
  /// hidden from the rail.
  Future<void> _verifyEmbedDocument() async {
    final controller = _controller;
    final expectedUrl = _loadedEmbedUrl;
    if (controller == null || expectedUrl == null) return;
    Object? result;
    try {
      result = await controller.runJavaScriptReturningResult(
        'document.querySelector("iframe") !== null',
      );
    } catch (_) {
      return; // Not answerable (page torn down); the next load re-checks.
    }
    final hasFrame = result == true || result.toString() == 'true';
    // The stream was switched while the query was in flight: that answer
    // describes the old document, so it can neither clear nor fail this one.
    if (!mounted || _loadedEmbedUrl != expectedUrl) return;
    if (hasFrame) {
      _autoRetries = 0;
      return;
    }
    _markFrameFailed();
  }

  void _scheduleEmbedLoad(
    Uri url, {
    BroadcastVideoStreamIdentity? streamIdentity,
    BroadcastVideoStream? stream,
  }) {
    final streamId = stream?.id;
    final key = url.toString();
    if (!shouldReloadBroadcastVideoEmbed(
      loadedEmbedUrl: _loadedEmbedUrl,
      nextEmbedUrl: key,
      loadedStreamIdentity: _loadedStreamIdentity,
      nextStreamIdentity: streamIdentity,
      frameFailed: _frameFailed,
    )) {
      if (streamId != null) _loadedStreamId = streamId;
      return;
    }
    _loadedEmbedUrl = key;
    _loadedStreamIdentity = streamIdentity;
    _loadedStreamId = streamId;
    _frameFailed = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A newer selection (or a stop) already claimed the slot in this frame.
      if (!mounted || _loadedEmbedUrl != key) return;
      if (!widget.active ||
          !widget.surfaceSelected ||
          !ref.read(liveGameStreamingLifecycleProvider) ||
          !_visibilityAllowsPlayback()) {
        _loadedEmbedUrl = null;
        _loadedStreamIdentity = null;
        _loadedStreamId = null;
        return;
      }
      unawaited(_loadEmbed(url, stream));
    });
  }

  bool _visibilityAllowsPlayback() {
    if (widget.watch != null) return _watchVideoVisible;
    if (widget.eventOverview) return _overviewVideoVisible;
    if (widget.onClose != null) return true;
    final visibility = ref.read(
      broadcastVideoVisibilityProvider(widget.tournamentStorageId),
    );
    return !visibility.isLoading &&
        !visibility.hasError &&
        visibility.valueOrNull == true;
  }

  void _scheduleStopPlayback() {
    if (_loadedEmbedUrl == null) return;
    _loadedEmbedUrl = null;
    _loadedStreamIdentity = null;
    _loadedStreamId = null;
    _scheduleExitWindowsFullscreen();
    final controller = _controller;
    if (controller == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A load that landed in the same frame must survive the queued stop.
      if (!mounted || _loadedEmbedUrl != null) return;
      _releasePlayer(controller);
      _playerShown();
      _ignoreWebViewFailure(controller.loadRequest(Uri.parse('about:blank')));
    });
  }

  @override
  void dispose() {
    _endPreview(restore: false);
    // A page of the same tab took its place. A closed tab has nothing to go
    // back to.
    if (widget.active && _tabIsOpen) _rememberLeft();
    openMenusOverVideo.removeListener(_onMenusOverVideo);
    widget.toolbarHost?._release(_shownToolbar);
    _continueTimer?.cancel();
    _retryTimer?.cancel();
    _stopTimer?.cancel();
    _loadingTimer?.cancel();
    _exitWindowsFullscreen(leavePage: false, rebuild: false);
    final controller = _controller;
    if (controller != null) {
      _releasePlayer(controller);
      final platform = controller.platform;
      if (platform is WindowsWebViewController) {
        // Windows keeps a native controller alive until it is disposed; do
        // it deterministically instead of leaving a WebView2 renderer for
        // the GC.
        _ignoreWebViewFailure(platform.dispose());
      } else {
        // WKWebView outlives its widget until the controller is collected,
        // so a torn-down pane would otherwise keep the stream (and its
        // audio) playing invisibly. Blank it now.
        unawaited(
          controller
              .loadRequest(Uri.parse('about:blank'))
              .catchError((Object _) {}),
        );
      }
    }
    super.dispose();
  }

  void _selectStream(BroadcastVideoStream stream) {
    // The old stream stays quiet until the new one takes its place.
    if (_preview case final preview?) _leavePreview(preview);
    _streamsLeft.remove(_leftKey);
    if (widget.watch case final watch?) {
      _setVisible(true);
      watch.onSelect(stream);
      return;
    }
    if (widget.onClose == null) _setVisible(true);
    ref
        .read(broadcastVideoSessionPreferencesProvider.notifier)
        .write(
          _storageKey,
          BroadcastVideoPreference(
            selectedId: stream.id,
            countryCode: stream.countryCode,
            visible: true,
          ),
        );
    if (stream.isAnalysis) return;
    final languageGroupKey = broadcastVideoLanguageGroupKey(stream);
    unawaited(
      ref
          .read(broadcastVideoLanguageProvider.notifier)
          .remember(languageGroupKey),
    );
  }

  void _setVisible(bool visible) {
    if (!visible) {
      _streamsLeft.remove(_leftKey);
      _retryTimer?.cancel();
      _retryTimer = null;
      _cancelStopGrace();
      _stopPlaybackNow();
    }
    if (widget.watch != null) {
      setState(() => _watchVideoVisible = visible);
      return;
    }
    if (widget.eventOverview) {
      _openingDecided = _asked = true;
      _openedItself = false;
      setState(() => _overviewVideoVisible = visible);
      widget.onOpenChosen?.call(visible);
      return;
    }
    unawaited(
      ref
          .read(
            broadcastVideoVisibilityProvider(
              widget.tournamentStorageId,
            ).notifier,
          )
          .remember(visible)
          .catchError((Object error) {
            debugPrint('Could not persist video visibility: $error');
          }),
    );
    final preferences =
        ref.read(broadcastVideoSessionPreferencesProvider)[_storageKey] ??
        const BroadcastVideoPreference();
    ref
        .read(broadcastVideoSessionPreferencesProvider.notifier)
        .write(
          _storageKey,
          BroadcastVideoPreference(
            selectedId: preferences.selectedId,
            countryCode: preferences.countryCode,
            visible: visible,
          ),
        );
  }

  void _toggleVisible() {
    if (widget.watch != null) {
      _setVisible(!_watchVideoVisible);
      return;
    }
    if (widget.eventOverview) {
      _setVisible(!_overviewVideoVisible);
      return;
    }
    final visibility = ref.read(
      broadcastVideoVisibilityProvider(widget.tournamentStorageId),
    );
    if (visibility.isLoading || visibility.hasError || !visibility.hasValue) {
      return;
    }
    _setVisible(!visibility.requireValue);
  }

  void _togglePin(String streamId) {
    unawaited(
      ref
          .read(broadcastVideoPinsProvider(widget.tournamentStorageId).notifier)
          .toggle(streamId),
    );
  }

  Iterable<Map<String, dynamic>> get _authorSources =>
      ref
          .read(
            gameVideoSourcesProvider((
              gameId: _analysisRequested ? _lookup.gameId : '',
              pgn: _analysisRequested ? _lookup.pgn : null,
            )),
          )
          .valueOrNull ??
      const <Map<String, dynamic>>[];

  /// Sends unsent local videos to review, quietly, once per user/PGN attempt.
  /// The videos are on the game on this device whatever the answer.
  void _retryUnsentLocalVideos(List<LocalGameVideo> videos) {
    final key = widget.localVideoKey;
    if (key == null || key.isEmpty || videos.isEmpty) return;
    User? user;
    try {
      user = Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return;
    }
    if (user == null || user.isAnonymous) return;
    final lookup = _lookup;
    final reviewPgn = (widget.localVideoPgn ?? lookup.pgn ?? '').trim();
    if (reviewPgn.isEmpty) return;
    final container = ProviderScope.containerOf(context);
    for (final video in videos) {
      if (!video.unsent || !video.reviewable) continue;
      final attempt = '$key|${user.id}|${video.videoId}|${reviewPgn.length}';
      if (!_unsentAttempts.add(attempt)) continue;
      unawaited(
        sendGameVideoForReview(
          container,
          gameKey: key,
          gameId: lookup.gameId,
          pgn: reviewPgn,
          video: video,
        ),
      );
    }
  }

  void _removeLocalVideo(String streamId) {
    final key = widget.localVideoKey;
    final videoId = localGameVideoIdFromStreamId(streamId);
    if (key == null || key.isEmpty || videoId == null) return;
    unawaited(ref.read(localGameVideosProvider.notifier).remove(key, videoId));
  }

  void _toggleAuthorFollow(String streamId) async {
    final raw =
        _authorSources.where((stream) => stream['id'] == streamId).firstOrNull;
    if (needsWebAccount &&
        (!await requestVisitorGate(
              context,
              VisitorGateAction.followVideoAuthor,
              about: VisitorGateAbout(name: raw?['authorName'] as String?),
            ) ||
            !mounted)) {
      return;
    }
    if (raw?['authorId'] case final String authorId) {
      unawaited(
        ref
            .read(gamebaseRepositoryProvider)
            .followGameVideoAuthor(authorId, raw?['followed'] != true)
            .then((_) {
              if (mounted) ref.invalidate(gameVideoSourcesProvider);
            })
            .catchError((Object _) {
              if (mounted) {
                showDesktopToast(
                  context,
                  'Could not update the author follow. Please try again.',
                  error: true,
                );
              }
            }),
      );
    }
  }

  List<BroadcastVideoStream> _supportedStreams(
    ResolvedBroadcastVideoStreams? data,
  ) {
    if (data == null) return const <BroadcastVideoStream>[];
    return data.streams
        .where(
          (stream) =>
              broadcastStreamSupportsPlatform(stream, widget.clientPlatform),
        )
        .toList(growable: false);
  }

  bool get _hasPreservedPlayer =>
      _controller != null && _loadedEmbedUrl != null && !_frameFailed;

  /// What this build hands to the page: its stream list, and whether there is
  /// a player.
  BroadcastVideoToolbarBuilder? _hostedToolbar;

  /// What the page has from this panel.
  BroadcastVideoToolbarBuilder? _shownToolbar;
  bool _playerInPage = false;
  bool? _reportedPlayer;

  /// The stream left open here is still being looked up.
  bool _playerExpected = false;

  @override
  Widget build(BuildContext context) {
    _hostedToolbar = null;
    _playerInPage = _playerExpected = false;
    final panel = _buildPanel(context);
    if (widget.toolbarHost != null || widget.onPlayerShown != null) {
      final toolbar = _hostedToolbar;
      final player = _playerInPage || _playerExpected;
      // The page around the panel is already built in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.toolbarHost?.value = _shownToolbar = toolbar;
        if (_reportedPlayer == player) return;
        _reportedPlayer = player;
        widget.onPlayerShown?.call(player);
      });
    }
    return panel;
  }

  Widget _buildPanel(BuildContext context) {
    // Always watch the stream list while this panel's State is mounted,
    // including background Board tabs. The family is autoDispose: an early
    // return that skipped the watch used to drop the listener, refetch on
    // return, and blank the player because `data` looked empty.
    final windowVisible = ref.watch(liveGameStreamingLifecycleProvider);
    if (windowVisible != _windowVisible) {
      _windowVisible = windowVisible;
      if (!windowVisible) _endPreview();
      // The browser tab or window itself was left, not the page in it.
      if (widget.active) {
        windowVisible ? _continueKeptPlayer() : _rememberLeft();
      }
    }
    // A tab switch or a hidden window ends the Windows fullscreen overlay
    // at once; the stop grace below still applies to playback.
    if (!widget.active || !windowVisible) _scheduleExitWindowsFullscreen();
    if (widget.watch != null) return _buildWatchPlayer(windowVisible);
    final streamsState =
        widget.tourId.isEmpty
            ? const AsyncValue<ResolvedBroadcastVideoStreams>.data(
              ResolvedBroadcastVideoStreams.empty,
            )
            : ref.watch(
              broadcastVideoGameStreamsProvider((
                scope: _scope,
                gameId: widget.gameId,
              )),
            );
    if (widget.active) _analysisRequested = true;
    final analyses = ref.watch(
      gameVideoSourcesProvider((
        gameId: _analysisRequested ? _lookup.gameId : '',
        pgn: _analysisRequested ? _lookup.pgn : null,
      )),
    );
    final localKey = widget.localVideoKey;
    final localVideos =
        localKey == null || localKey.isEmpty
            ? const <LocalGameVideo>[]
            : ref.watch(localGameVideosProvider)[localKey] ??
                const <LocalGameVideo>[];
    if (widget.localVideosSendForReview && widget.active) {
      _retryUnsentLocalVideos(localVideos);
    }
    final analysisStreams =
        analyses.isLoading &&
                localVideos.isEmpty &&
                widget.collectionVideo == null
            ? <BroadcastVideoStream>[]
            : [
              for (final raw in withLocalGameVideos([
                ...?analyses.valueOrNull,
                if (widget.collectionVideo case final video?) video.toStream(),
              ], localVideos))
                if (BroadcastVideoStream.fromJson(raw)
                    case final BroadcastVideoStream stream)
                  stream,
            ];
    final languageState = ref.watch(broadcastVideoLanguageProvider);
    final preferences =
        ref.watch(broadcastVideoSessionPreferencesProvider)[_storageKey] ??
        const BroadcastVideoPreference();
    final resolvedBroadcast = streamsState.valueOrNull;
    if (resolvedBroadcast != null && widget.tourId.isNotEmpty) {
      _lastResolvedBroadcast = resolvedBroadcast;
      _lastResolvedTourId = widget.tourId;
    }
    // Switching games or rounds within the same event briefly puts the
    // per-game family into AsyncLoading. Carry the last resolved broadcast
    // list across that gap so the toolbar never collapses and an active
    // stream never stops or flickers.
    final broadcast =
        resolvedBroadcast ??
        (streamsState.isLoading &&
                widget.tourId.isNotEmpty &&
                _lastResolvedTourId == widget.tourId
            ? _lastResolvedBroadcast
            : null);
    final localAddedStreams = <BroadcastVideoStream>[
      for (final stream in analysisStreams)
        if (isLocalGameVideoId(stream.id)) stream,
    ];
    final remoteAnalysisStreams = <BroadcastVideoStream>[
      for (final stream in analysisStreams)
        if (!isLocalGameVideoId(stream.id)) stream,
    ]..sort(
      (a, b) => compareAnalysisVideoRanks(
        a.analysisRank,
        b.analysisRank,
        languageState.valueOrNull,
      ),
    );
    final data =
        broadcast == null &&
                localAddedStreams.isEmpty &&
                remoteAnalysisStreams.isEmpty
            ? null
            : ResolvedBroadcastVideoStreams(
              streams: [
                ...localAddedStreams,
                ...(widget.completed
                    ? [...remoteAnalysisStreams, ...?broadcast?.streams]
                    : [...?broadcast?.streams, ...remoteAnalysisStreams]),
              ],
              source: broadcast?.source,
            );
    final streams = _supportedStreams(data);
    _playerExpected =
        widget.eventOverview &&
        _overviewVideoVisible &&
        data == null &&
        streamsState.isLoading &&
        (!_openedItself || widget.streamsExpected);
    if (streams.isNotEmpty ||
        (!streamsState.isLoading && !analyses.isLoading)) {
      _reportAvailability(streams.isNotEmpty);
    }
    final showEmptyAddToolbar =
        widget.onAddVideo != null &&
        widget.watch == null &&
        !widget.eventOverview &&
        widget.onClose == null;
    final keepPlayingLiveBroadcast =
        _hasPreservedPlayer &&
        _loadedStreamIdentity != null &&
        !_loadedStreamIdentity!.isAnalysis &&
        _loadedStreamId != null &&
        streams.any(
          (stream) => !stream.isAnalysis && stream.id == _loadedStreamId,
        );
    final selected =
        data == null
            ? null
            : resolveBroadcastVideoSelection(
              streams,
              selectedId:
                  preferences.selectedId ??
                  (keepPlayingLiveBroadcast
                      ? _loadedStreamId
                      : _streamsLeft.containsKey(_leftKey)
                      ? _streamsLeft[_leftKey]!.streamId
                      : localAddedStreams.isNotEmpty
                      ? localAddedStreams.first.id
                      : widget.completed && remoteAnalysisStreams.isNotEmpty
                      ? remoteAnalysisStreams.first.id
                      : null),
              language:
                  languageState.isLoading ? null : languageState.valueOrNull,
              countryCode: preferences.countryCode,
            );
    if (selected != null) _reportLeastSize(selected.provider);
    if (!widget.surfaceSelected) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _cancelStopGrace();
      _scheduleStopPlayback();
      return const SizedBox.shrink();
    }
    final visibility =
        widget.eventOverview
            ? AsyncData(_overviewVideoVisible)
            : widget.onClose != null
            ? const AsyncData(true)
            : ref.watch(
              broadcastVideoVisibilityProvider(widget.tournamentStorageId),
            );
    // Restore before creating a player; storage errors fail closed. Keep
    // watching the streams above so restoration cannot trigger a refetch.
    if (visibility.isLoading || visibility.hasError || !visibility.hasValue) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _cancelStopGrace();
      _scheduleStopPlayback();
      if (showEmptyAddToolbar &&
          streams.isEmpty &&
          widget.active &&
          windowVisible) {
        return _playerSkeleton(
          stream: null,
          source: null,
          mayLoad: false,
          showPlayer: false,
          toolbar: _toolbar(
            streams: const <BroadcastVideoStream>[],
            selected: null,
            expanded: false,
          ),
        );
      }
      return const SizedBox.shrink();
    }
    final userHidden = !visibility.requireValue;
    if (userHidden) {
      // Explicit Hide also stops other mounted tabs of this owning event,
      // without waiting for the background-player grace period.
      _retryTimer?.cancel();
      _retryTimer = null;
      _cancelStopGrace();
      _scheduleStopPlayback();
    }
    final retention = resolveBroadcastVideoPlayerRetention(
      tabActive: widget.active,
      windowVisible: windowVisible,
      hasPreservedPlayer: _hasPreservedPlayer,
      streamsResolved: data != null,
      languageReady: !languageState.isLoading,
      hasPlayableStream: streams.isNotEmpty && selected != null,
      userHidden: userHidden,
    );
    switch (retention) {
      case BroadcastVideoPlayerRetention.hide:
        if (!widget.active || !windowVisible) {
          _scheduleStopPlaybackAfterGrace();
          return const SizedBox.shrink();
        }
        _cancelStopGrace();
        _scheduleStopPlayback();
        // Web keeps the language/camera rail when the spectator collapses
        // the player; only the frame goes away. Returning shrink here used
        // to lose the toggle so the stream could not be turned back on.
        if (userHidden &&
            streams.isNotEmpty &&
            selected != null &&
            !languageState.isLoading) {
          return _playerSkeleton(
            stream: selected,
            source: data!.source,
            mayLoad: false,
            showPlayer: false,
            toolbar: _toolbar(
              streams: streams,
              selected: selected,
              source: data.source,
              expanded: false,
            ),
          );
        }
        if (showEmptyAddToolbar && streams.isEmpty) {
          return _playerSkeleton(
            stream: null,
            source: null,
            mayLoad: false,
            showPlayer: false,
            toolbar: _toolbar(
              streams: const <BroadcastVideoStream>[],
              selected: null,
              expanded: false,
            ),
          );
        }
        return const SizedBox.shrink();
      case BroadcastVideoPlayerRetention.preserveOffstage:
        // Background tab (or hidden window) with a loaded player: render
        // the exact same skeleton as the foreground tab. The tab stack
        // already hides inactive tabs behind its own Offstage; the player
        // element itself never moves, so a switch back cannot dispose or
        // reload it. Playback still stops via the grace when it expires.
        _scheduleStopPlaybackAfterGrace();
        break;
      case BroadcastVideoPlayerRetention.show:
        _cancelStopGrace();
        break;
    }
    // Only the foreground surface may start a load: a background tab that
    // shares its tournament's stream choice must not autoplay a newly
    // selected stream while hidden. It picks the new selection up when it
    // returns to the foreground.
    final mayLoad = retention == BroadcastVideoPlayerRetention.show;
    // A loading gap (or a list that cannot pick a stream) keeps the loaded
    // player mounted in its slot; the toolbar slot is reserved from the
    // first frame so resolving the rail never reparents the webview.
    if (data == null ||
        streams.isEmpty ||
        selected == null ||
        languageState.isLoading) {
      return _playerSkeleton(
        stream: selected,
        source: data?.source,
        mayLoad: mayLoad,
      );
    }
    return _playerSkeleton(
      stream: selected,
      source: data.source,
      mayLoad: mayLoad,
      toolbar: _toolbar(
        streams: streams,
        selected: selected,
        source: data.source,
        expanded: true,
      ),
    );
  }

  Widget _buildWatchPlayer(bool windowVisible) {
    final watch = widget.watch!;
    final streams = _supportedStreams(watch.playlist);
    final stream =
        streams.where((item) => item.id == watch.streamId).firstOrNull;
    final showPlayer =
        _watchVideoVisible && stream?.publication?.sessionMismatch != true;
    final active = widget.active && windowVisible;
    if (stream == null || !showPlayer) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _cancelStopGrace();
      _scheduleStopPlayback();
    } else if (active) {
      _cancelStopGrace();
    } else {
      _scheduleStopPlaybackAfterGrace();
    }
    if (stream == null || (!active && !_hasPreservedPlayer)) {
      return const SizedBox.shrink();
    }
    return _playerSkeleton(
      stream: stream,
      source: watch.playlist.source,
      mayLoad: active && showPlayer,
      showPlayer: showPlayer,
      toolbar: _toolbar(
        streams: streams,
        selected: stream,
        source: watch.playlist.source,
        expanded: showPlayer,
      ),
    );
  }

  Size? _reportedLeastSize;

  void _reportLeastSize(BroadcastVideoProvider provider) {
    final least = Size(provider.minWidth, provider.minHeight);
    if (widget.onLeastSize == null || _reportedLeastSize == least) return;
    _reportedLeastSize = least;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedLeastSize == least) {
        widget.onLeastSize?.call(least);
      }
    });
  }

  void _reportAvailability(bool available) {
    if (widget.onAvailabilityChanged == null ||
        _reportedAvailability == available) {
      return;
    }
    _reportedAvailability = available;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedAvailability == available) {
        widget.onAvailabilityChanged?.call(available);
      }
    });
  }

  Widget _toolbar({
    BroadcastVideoSourceRef? source,
    required List<BroadcastVideoStream> streams,
    required BroadcastVideoStream? selected,
    required bool expanded,
  }) {
    final pins =
        ref
            .watch(broadcastVideoPinsProvider(widget.tournamentStorageId))
            .valueOrNull ??
        const <String>[];
    if (widget.compactToolbar) {
      return BroadcastVideoSourceBar(
        streams: streams,
        selectedId: selected?.id ?? '',
        onSelect: _selectStream,
        onClose: widget.onClose ?? _toggleVisible,
        onMenuVisibilityChanged: _onToolbarMenuVisibilityChanged,
      );
    }
    Widget build(double? leadingInset) => BroadcastVideoToolbar(
      previewBuilder: (stream, onFrameHover) {
        if (!mounted ||
            !widget.active ||
            !_windowVisible ||
            !_environmentReady ||
            _coveredByOverlay ||
            !widget.surfaceSelected) {
          return null;
        }
        final page = _embedPage(stream, source, play: false, preview: true);
        if (page == null && !kIsWeb) return null;
        return _PreviewPlayer(
          key: ValueKey((this, page, stream.sourceId)),
          provider: stream.provider,
          start: () => _startPreview(stream, page, onFrameHover),
          stop: _leavePreview,
        );
      },
      streams: streams,
      selectedId: selected?.id ?? '',
      visible: expanded,
      pins: pins,
      onSelect: _selectStream,
      onToggle: widget.onClose ?? _toggleVisible,
      onPin: _togglePin,
      onAddVideo: widget.onAddVideo,
      onRemoveLocalVideo:
          widget.localVideoKey?.isNotEmpty == true ? _removeLocalVideo : null,
      followedAuthors: {
        for (final source in _authorSources)
          if (source['id'] case final String id
              when source['authorId'] is String)
            id: source['followed'] == true,
      },
      onFollowAuthor: _toggleAuthorFollow,
      openMenusBelow: widget.maxPlayerHeight != null || widget.onClose != null,
      groupLikeBoard: widget.eventOverview,
      leadingInset: leadingInset,
      onMenuVisibilityChanged: _onToolbarMenuVisibilityChanged,
    );
    if (widget.toolbarHost == null) return build(widget.toolbarLeadingInset);
    _hostedToolbar = build;
    return const SizedBox.shrink();
  }

  /// The one stable shape every non-hide frame renders: the language rail
  /// at index 0 (web's `VideoStreamToolbar`), the player slot at index 1.
  ///
  /// A tab switch flips only ancestor Offstage/TickerMode flags; this
  /// subtree is identical foreground and background, so the platform view
  /// is never detached and the broadcast continues instead of restarting.
  /// Collapsing the player (web's camera toggle) drops only the slot; the
  /// toolbar stays so the spectator can turn the stream back on.
  Widget _playerSkeleton({
    required BroadcastVideoStream? stream,
    required BroadcastVideoSourceRef? source,
    required bool mayLoad,
    Widget? toolbar,
    bool showPlayer = true,
  }) {
    // Same order as the site's `.ce-video`: flags and overflow sit above
    // the frame. Menus and tooltips open upward off the player (see the
    // toolbar), matching Twitch / YouTube overlay rules.
    final player =
        showPlayer ? _playerSlot(stream, source, mayLoad: mayLoad) : null;
    _playerInPage = player != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        // In a page's own header the player ends where the header does.
        border:
            widget.toolbarLeadingInset == null &&
                    widget.toolbarHost == null &&
                    !widget.compactToolbar
                ? Border(bottom: BorderSide(color: context.chessColors.divider))
                : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KeyedSubtree(
            key: const ValueKey<String>('desktop-broadcast-video-toolbar-slot'),
            child: toolbar ?? const SizedBox.shrink(),
          ),
          if (player != null)
            if (widget.maxPlayerWidth case final width?)
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: player,
                ),
              )
            else
              player,
        ],
      ),
    );
  }

  /// The site embed page for an analysis video. It frames YouTube only, so
  /// a Twitch or Kick video (a reader's own addition: Gamebase review takes
  /// YouTube only) gets no embed page and the panel's fallback offers the
  /// provider link instead of a broken frame.
  Uri? _analysisEmbedPage(BroadcastVideoStream stream) {
    try {
      return Uri.parse('$broadcastWatchOrigin/embed/analysis-video').replace(
        queryParameters: {'url': YoutubeVideo.parse(stream.url).url.toString()},
      );
    } catch (_) {
      return null;
    }
  }

  Uri? _embedPage(
    BroadcastVideoStream? stream,
    BroadcastVideoSourceRef? source, {
    required bool play,
    bool preview = false,
  }) =>
      stream?.isAnalysis == true
          ? _analysisEmbedPage(stream!)
          : stream == null || source == null
          ? null
          : broadcastVideoEmbedPageUri(
            scope: source.scope,
            scopeId: source.id,
            streamId: stream.id,
            play: play,
            preview: preview,
          );

  /// The player lives here for the whole life of the panel State: one
  /// [WebViewWidget] at one tree position, with no [GlobalKey] because it
  /// never moves. A rail too narrow for the provider, or a load that
  /// delivered no frame, hides it in place (an [Offstage] flag flip, not a
  /// reparent) and shows a fallback. Detaching the platform view restarts
  /// the broadcast on every tab but the first.
  Widget _playerSlot(
    BroadcastVideoStream? stream,
    BroadcastVideoSourceRef? source, {
    required bool mayLoad,
  }) {
    // Windows boots the controller only once the shared environment is
    // ready; before that there is no player to preserve, so this branch is
    // a one-way first mount, never a detach.
    if (!_environmentReady && !_hasPreservedPlayer) {
      return const SizedBox(height: 8);
    }
    final provider = stream?.provider;
    final embedPage = _embedPage(stream, source, play: widget.watch == null);
    return LayoutBuilder(
      builder: (context, constraints) {
        final tooNarrow =
            provider != null && constraints.maxWidth < provider.minWidth;
        final minHeight = provider?.minHeight ?? 200.0;
        final heightBudget = widget.maxPlayerHeight;
        final tooShort = heightBudget != null && heightBudget < minHeight;
        // Hide (never unmount) when the rail cannot show this provider's
        // player, when the last load delivered no frame, when the viewer
        // explicitly switched to a non-embeddable stream (e.g. a local Twitch
        // or Kick addition), or when there is neither a URL nor a kept page
        // to show. A kept player whose scope lost its source (a refresh
        // anomaly of the same stream) stays visible.
        final switchedToUnembeddable =
            stream != null && embedPage == null && stream.id != _loadedStreamId;
        if (switchedToUnembeddable) _scheduleStopPlayback();
        final hidePlayer =
            tooNarrow ||
            tooShort ||
            _frameFailed ||
            switchedToUnembeddable ||
            (embedPage == null && !_hasPreservedPlayer);
        // Only a visible slot on the foreground surface may load: a hidden
        // webview must not autoplay (provider policy), a background tab
        // must not start a newly selected stream, and a loading gap has no
        // URL yet. The loaded page of a kept player is left untouched.
        final embedUrl =
            hidePlayer || !mayLoad || (_waits && !_hasPreservedPlayer)
                ? null
                : embedPage;
        if (embedUrl != null) {
          final streamIdentity =
              stream == null
                  ? null
                  : BroadcastVideoStreamIdentity(
                    provider: stream.provider,
                    url: stream.url.trim(),
                    isAnalysis: stream.isAnalysis,
                  );
          _scheduleEmbedLoad(
            embedUrl,
            streamIdentity: streamIdentity,
            stream: stream,
          );
        }
        // 16:9 for the rail width, never below the provider's minimum player
        // height, and capped so the notation below keeps a usable share of
        // the rail on short windows.
        final maxHeight = math.max(minHeight, heightBudget ?? 340.0);
        final height =
            (constraints.maxWidth * 9 / 16)
                .clamp(minHeight, maxHeight)
                .toDouble();
        // The player is mounted once and never taken out.
        final player =
            _fullscreenEntry == null && (!_waits || _controller != null)
                ? _ensureController()
                : null;
        if (provider != null) {
          fitBrowserBroadcastVideoFrame(
            player,
            provider: provider,
            width: constraints.maxWidth,
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Offstage(
              offstage: hidePlayer,
              child: SizedBox(
                height: height,
                width: double.infinity,
                child: ColoredBox(
                  color: kBlackColor,
                  // While the Windows fullscreen overlay holds the player,
                  // the slot stays black so the rail keeps its layout.
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (player != null) _playerView(player),
                      if (_loadingLabel ??
                              (_waits && _controller == null
                                  ? stream?.label
                                  : null)
                          case final label?)
                        _PlayerLoading(label: label),
                    ],
                  ),
                ),
              ),
            ),
            if (hidePlayer && stream != null)
              _VideoPlayerFallback(
                stream: stream,
                tooNarrow: tooNarrow,
                tooShort: tooShort,
                compact: widget.onClose != null,
                onRetry: _frameFailed ? _retryEmbed : null,
              ),
          ],
        );
      },
    );
  }
}

/// Covers the last stream, or an empty slot, while a new player loads.
/// Mount only on pointer entry. The portal can rebuild for a score update
/// without restarting playback, and removing it always releases the player.
class _PreviewPlayer extends StatefulWidget {
  const _PreviewPlayer({
    required super.key,
    required this.provider,
    required this.start,
    required this.stop,
  });

  final BroadcastVideoProvider provider;
  final WebViewController Function() start;
  final ValueChanged<WebViewController> stop;

  @override
  State<_PreviewPlayer> createState() => _PreviewPlayerState();
}

class _PreviewPlayerState extends State<_PreviewPlayer> {
  late final WebViewController _controller = widget.start();

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        fitBrowserBroadcastVideoFrame(
          controller,
          provider: widget.provider,
          width: constraints.maxWidth,
        );
        return WebViewWidget(controller: controller);
      },
    );
  }

  @override
  void dispose() {
    widget.stop(_controller);
    super.dispose();
  }
}

class _PlayerLoading extends StatelessWidget {
  const _PlayerLoading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ColoredBox(
      color: kBlackColor,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 14,
        children: [
          SizedBox.square(
            dimension: 22,
            child: DesktopSpinner(
              fixedArc: true,
              color: context.chessColors.accent,
              strokeWidth: 2.5,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Loading $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFD6D6D6),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _VideoPlayerFallback extends StatelessWidget {
  const _VideoPlayerFallback({
    required this.stream,
    required this.tooNarrow,
    required this.tooShort,
    required this.compact,
    this.onRetry,
  });

  final BroadcastVideoStream stream;
  final bool tooNarrow;
  final bool tooShort;
  final bool compact;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final provider = stream.provider;
    final offersExternalLink = provider != BroadcastVideoProvider.youtube;
    final String message;
    if (onRetry != null) {
      message = 'The player could not load here.';
    } else if (tooShort) {
      message = 'Make the window taller to watch the stream here.';
    } else if (tooNarrow) {
      message =
          offersExternalLink
              ? 'Open ${provider.displayName} to watch at this width.'
              : 'Widen the panel to watch this video.';
    } else {
      message =
          offersExternalLink
              ? 'This stream can only be watched on ${provider.displayName}.'
              : 'This video is unavailable here.';
    }
    if (compact) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              stream.label,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!tooNarrow || !offersExternalLink)
              Text(
                message,
                style: TextStyle(color: context.chessColors.secondary),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onRetry != null)
                  DesktopToolbarPillButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    height: 44,
                    onPress: onRetry,
                  ),
                if (offersExternalLink)
                  DesktopToolbarPillButton(
                    label: 'Watch on ${provider.displayName}',
                    icon: Icons.open_in_new_rounded,
                    height: 44,
                    onPress:
                        () => unawaited(
                          launchDesktopWebUrl(Uri.parse(stream.url)),
                        ),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 11.5,
                color: context.chessColors.secondary,
              ),
            ),
          ),
          if (onRetry != null)
            DesktopToolbarPillButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              height: 28,
              onPress: onRetry,
            ),
          if (offersExternalLink) ...[
            if (onRetry != null) const SizedBox(width: 6),
            DesktopToolbarPillButton(
              label: 'Open ${provider.displayName}',
              icon: Icons.open_in_new_rounded,
              height: 28,
              onPress:
                  () => unawaited(launchDesktopWebUrl(Uri.parse(stream.url))),
            ),
          ],
        ],
      ),
    );
  }
}
