import 'package:chessever/web/broadcast_video_show.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:webview_all/webview_all.dart';

/// Native builds create their own WKWebView / WebView2 controller.
WebViewController? createBrowserBroadcastVideoController() => null;

/// Native players are not DOM elements inside a Flutter canvas, so an
/// overlay above them receives input normally. Nothing to do here.
void setBrowserBroadcastVideoFrameInteractive(
  WebViewController? controller, {
  required bool interactive,
}) {}

/// Native players load the site's embed page.
BrowserBroadcastVideoShow showBrowserBroadcastVideo(
  WebViewController controller, {
  required BroadcastVideoProvider provider,
  required String sourceId,
  required bool play,
  required void Function() onShown,
  required void Function(StreamSound? sound) onSound,
}) => BrowserBroadcastVideoShow.unsupported;

void setBrowserBroadcastVideoMuted(
  WebViewController controller, {
  required bool muted,
}) {}

void releaseBrowserBroadcastVideo(WebViewController controller) {}
