// Ported from the phone app's `screens/chessboard/video/video_stream.dart`
// (VideoSource and VideoPlatform only) and
// `providers/local_game_videos_provider.dart` (videoLinkIn). The desktop
// broadcast panel plays streams through chessever.com embed pages, so this
// parser is used to recognize and normalize links a reader pastes, never to
// load a provider player top-level in the app.
import 'package:chessever/utils/youtube_video.dart';

enum VideoPlatform { youtube, twitch, kick }

class VideoSource {
  const VideoSource(this.platform, this.id, this.url);
  final VideoPlatform platform;
  final String id;
  final Uri url;

  static VideoSource parse(String input, {bool strict = false}) {
    final uri = Uri.parse(input.trim());
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasPort) {
      throw const FormatException('Expected a public HTTPS video URL');
    }
    final host = uri.host;
    String? id;
    if (const {
      'youtu.be',
      'youtube.com',
      'www.youtube.com',
      'm.youtube.com',
      'youtube-nocookie.com',
      'www.youtube-nocookie.com',
    }.contains(host)) {
      try {
        final video = YoutubeVideo.parse(input);
        return VideoSource(VideoPlatform.youtube, video.id, video.url);
      } on FormatException {
        if (strict) rethrow;
        // Legacy broadcasts ignored unrelated/invalid playback query values.
        final legacyId =
            host == 'youtu.be'
                ? RegExp(r'^/([\w-]{11})/?$').firstMatch(uri.path)?.group(1)
                : uri.path == '/watch'
                ? uri.queryParameters['v']
                : RegExp(
                  r'^/live/([\w-]{11})/?$',
                ).firstMatch(uri.path)?.group(1);
        if (legacyId == null || !RegExp(r'^[\w-]{11}$').hasMatch(legacyId)) {
          rethrow;
        }
        return VideoSource(
          VideoPlatform.youtube,
          legacyId,
          Uri.https('www.youtube.com', '/watch', {'v': legacyId}),
        );
      }
    }
    if (const ['twitch.tv', 'www.twitch.tv', 'm.twitch.tv'].contains(host)) {
      id =
          RegExp(
            r'^/([a-zA-Z0-9_]{1,25})/?$',
          ).firstMatch(uri.path)?.group(1)?.toLowerCase();
      if (id != null &&
          !const [
            'directory',
            'downloads',
            'videos',
            'settings',
            'subscriptions',
            'jobs',
            'search',
          ].contains(id)) {
        return VideoSource(
          VideoPlatform.twitch,
          id,
          Uri.https('www.twitch.tv', '/$id'),
        );
      }
    }
    if (const ['kick.com', 'www.kick.com'].contains(host)) {
      id =
          RegExp(
            r'^/([a-zA-Z0-9_-]{1,50})/?$',
          ).firstMatch(uri.path)?.group(1)?.toLowerCase();
      if (id != null &&
          !const [
            'categories',
            'search',
            'following',
            'browse',
            'dashboard',
            'settings',
            'login',
            'signup',
            'video',
            'videos',
            'clips',
          ].contains(id)) {
        return VideoSource(
          VideoPlatform.kick,
          id,
          Uri.https('kick.com', '/$id'),
        );
      }
    }
    throw const FormatException('Unsupported video URL');
  }

  String get providerName => switch (platform) {
    VideoPlatform.youtube => 'YouTube',
    VideoPlatform.twitch => 'Twitch',
    VideoPlatform.kick => 'Kick',
  };

  /// The wire name the broadcast stream models and Gamebase use.
  String get wireName => platform.name;
}

/// The first video link in [text] the board can play: a YouTube video or
/// live stream, or a Twitch or Kick channel. A pasted link, share text with
/// a link in it, or a link without its scheme ("youtu.be/...", "twitch.tv/...").
VideoSource? videoLinkIn(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  VideoSource? parse(String candidate) {
    try {
      return VideoSource.parse(candidate, strict: true);
    } on FormatException {
      return null;
    }
  }

  final whole = parse(trimmed);
  if (whole != null) return whole;
  // The host must start the link (never "fakeyoutube.com"), and a sentence's
  // closing punctuation is not part of it.
  final match = RegExp(
    r'(?:^|[\s(<"])((?:https?://)?(?:www\.|m\.)?(?:youtube\.com|youtu\.be|youtube-nocookie\.com|twitch\.tv|kick\.com)/[^\s<>"]+)',
    caseSensitive: false,
  ).firstMatch(trimmed);
  var link = match?.group(1);
  if (link == null) return null;
  link = link.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
  // These sites are https; an http:// copy reads as the same video.
  link = link.replaceFirst(
    RegExp(r'^http://', caseSensitive: false),
    'https://',
  );
  return parse(link.startsWith('http') ? link : 'https://$link');
}
