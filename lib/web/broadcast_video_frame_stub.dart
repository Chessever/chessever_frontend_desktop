import 'package:chessever/web/broadcast_video_show.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:webview_all/webview_all.dart';

/// Native builds create their own WKWebView / WebView2 controller.
WebViewController? createBrowserBroadcastVideoController() => null;

/// Native players are not DOM elements inside a Flutter canvas, so an
/// overlay above them receives input normally. Nothing to do here.
void setBrowserBroadcastVideoFrameInteractive(
  WebViewController? controller, {
  required bool interactive,
}) {}

/// The embed page fits its own player (chessever-web-frontend,
/// `fitYoutubeFrame`).
void fitBrowserBroadcastVideoFrame(
  WebViewController? controller, {
  required BroadcastVideoProvider provider,
  required double width,
}) {}

/// Native players load the site's embed page.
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
}) => BrowserBroadcastVideoShow.unsupported;

void sendBrowserBroadcastVideo(
  WebViewController controller,
  List<Map<String, Object?>> commands, {
  bool forAnotherStream = false,
}) {}

void releaseBrowserBroadcastVideo(WebViewController controller) {}
