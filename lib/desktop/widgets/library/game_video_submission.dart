import 'package:chessever/desktop/auth/web_account.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/game_video_source.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/providers/game_video_sources_provider.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart'
    show movesOnlyPgn;
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/theme/app_theme.dart';

/// Opens the add-video dialog over the board (the reader never leaves the
/// game) and answers the board stream id of the added video, if any.
///
/// The video is on the game on this device at once ([localGameVideosProvider],
/// under [gameKey]), shown like every other video. With [sendForReview] (a
/// game ChessEver provides) a YouTube video is stored as still to be sent,
/// and the board sends it to ChessEver for review quietly, again on a later
/// visit if that fails; once approved it is on the game for everyone. A Twitch
/// or Kick stream, and every video on a private game (such as collections or
/// Prep), never leaves the device. The dialog says which, before the reader
/// adds it. Mirrors the phone app's submission sheet.
Future<String?> showGameVideoSubmission(
  BuildContext context, {
  required String gameKey,
  required bool sendForReview,
  required String gameId,
  required String pgn,
}) async {
  // A video on a public ChessEver game is also sent for review, which takes an
  // account: ask once on the web. Declining still opens the dialog so the
  // video plays locally right away and sends once signed in later. Private
  // games never leave the device and never prompt for sign-in.
  if (sendForReview && needsWebAccount) {
    await requestVisitorGate(context, VisitorGateAction.shareVideo);
    if (!context.mounted) return null;
  }
  return showDesktopModal<String>(
    context,
    maxWidth: 600,
    builder:
        (_) => GameVideoSubmissionBody(
          gameKey: gameKey,
          sendForReview: sendForReview,
          gameId: gameId,
          pgn: pgn,
        ),
  );
}

/// Sends an added video to Gamebase's review queue, silently: it is on the
/// game on this device whatever the answer. Sent (or already there), it is
/// marked sent; otherwise (no account, offline, a live game with no moves
/// yet, a limit) it stays marked unsent and the board tries again on a
/// later visit. Answers whether it was sent.
Future<bool> sendGameVideoForReview(
  ProviderContainer container, {
  required String gameKey,
  required String gameId,
  required String pgn,
  required LocalGameVideo video,
}) async {
  User? user;
  try {
    user = Supabase.instance.client.auth.currentUser;
  } catch (_) {
    return false;
  }
  if (user == null || user.isAnonymous || pgn.trim().isEmpty) return false;
  try {
    await container
        .read(gamebaseRepositoryProvider)
        .submitGameAnalysisVideo(
          gameId: gameId,
          // The game's moves only: never the reader's own notes and lines.
          pgn: movesOnlyPgn(pgn),
          url: video.url,
          authorName: video.authorName,
          language: '',
        );
  } catch (_) {
    return false;
  }
  await container
      .read(localGameVideosProvider.notifier)
      .setUnsent(gameKey, video.videoId, false);
  container.invalidate(gameVideoSourcesProvider);
  return true;
}

/// What YouTube says about a video (oEmbed: no key, no quota).
typedef YoutubeVideoInfo = ({String title, String channel});

/// Reads a video's title and channel; null when YouTube does not answer.
typedef YoutubeVideoInfoReader = Future<YoutubeVideoInfo?> Function(String url);

Future<YoutubeVideoInfo?> readYoutubeVideoInfo(String url) async {
  try {
    final response = await http
        .get(
          Uri.https('www.youtube.com', '/oembed', {
            'url': url,
            'format': 'json',
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body);
    if (body is! Map) return null;
    final title = '${body['title'] ?? ''}'.trim();
    final channel = '${body['author_name'] ?? ''}'.trim();
    if (title.isEmpty && channel.isEmpty) return null;
    return (title: title, channel: channel);
  } catch (_) {
    return null;
  }
}

/// Paste a YouTube, Twitch or Kick link (a live stream or an analysis of
/// this game), see what it is, add it to the game on this device.
class GameVideoSubmissionBody extends ConsumerStatefulWidget {
  const GameVideoSubmissionBody({
    super.key,
    required this.gameKey,
    required this.sendForReview,
    required this.gameId,
    required this.pgn,
    this.readInfo = readYoutubeVideoInfo,
  });

  /// Where the game's added videos are kept ([desktopLocalGameVideoKey]).
  final String gameKey;

  /// A game ChessEver provides: the video is stored as still to be sent,
  /// and the board sends it. False for a private game: it stays here.
  final bool sendForReview;
  final String gameId;
  final String pgn;
  final YoutubeVideoInfoReader readInfo;

  @override
  ConsumerState<GameVideoSubmissionBody> createState() =>
      _GameVideoSubmissionBodyState();
}

class _GameVideoSubmissionBodyState
    extends ConsumerState<GameVideoSubmissionBody> {
  final _link = TextEditingController();
  static const _maxAuthorLength = 80;

  VideoSource? _video;
  YoutubeVideoInfo? _info;
  String? _infoFor;
  Future<YoutubeVideoInfo?>? _infoReading;
  String? _notice;
  bool _adding = false;
  List<Map<String, dynamic>> _submissions = const [];

  @override
  void initState() {
    super.initState();
    _link.addListener(_read);
    _loadSubmissions();
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _loadSubmissions() async {
    if (!widget.sendForReview || widget.gameId.isEmpty) return;
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null || user.isAnonymous) return;
      final items = await ref
          .read(gamebaseRepositoryProvider)
          .getOwnGameAnalysisVideos(widget.gameId);
      if (mounted) setState(() => _submissions = items);
    } catch (_) {
      /* A failed history read never prevents adding a video. */
    }
  }

  static String? _idOf(VideoSource? video) =>
      video == null ? null : localVideoIdOf(video);

  void _read() {
    // A link, share text around one, or a link with no scheme.
    final video = videoLinkIn(_link.text);
    if (_idOf(video) == _idOf(_video) && _notice == null) return;
    setState(() {
      _video = video;
      _notice = null;
    });
    // YouTube names a video and its channel; a Twitch or Kick link already
    // names its channel.
    if (video == null || video.platform != VideoPlatform.youtube) return;
    final id = video.id;
    if (_infoFor == id) return;
    _infoFor = id;
    _info = null;
    final reading = _infoReading = widget.readInfo(video.url.toString());
    unawaited(
      reading.then((info) {
        if (mounted && _infoFor == id) setState(() => _info = info);
      }),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      setState(() => _notice = 'Nothing to paste. Copy a video link first.');
      return;
    }
    _link.text = text;
  }

  static String _fit(String name) {
    final out = StringBuffer();
    for (final character in name.trim().characters) {
      if (out.length + character.length > _maxAuthorLength) break;
      out.write(character);
    }
    return out.toString();
  }

  Future<void> _add() async {
    if (_adding) return;
    final video = _video;
    if (video == null) {
      setState(
        () =>
            _notice =
                _link.text.trim().isEmpty
                    ? 'Paste a video link first.'
                    : 'That is not a YouTube, Twitch or Kick link.',
      );
      return;
    }
    setState(() => _adding = true);
    try {
      // Credited to the channel, as YouTube names it: wait for YouTube's
      // answer if it is still on its way (it gives up after six seconds).
      final youtube = video.platform == VideoPlatform.youtube;
      var info = youtube && _infoFor == video.id ? _info : null;
      final reading = _infoReading;
      if (youtube && info == null && _infoFor == video.id && reading != null) {
        info = await reading;
        if (!mounted) return;
      }
      // A Twitch or Kick stream is its channel.
      var author = _fit(youtube ? info?.channel ?? '' : video.id);
      if (author.length < 2) author = video.providerName;
      final added = LocalGameVideo(
        videoId: localVideoIdOf(video),
        url: video.url.toString(),
        authorName: author,
        addedAt: DateTime.now(),
        // ChessEver's review takes YouTube only.
        unsent: widget.sendForReview && youtube,
      );
      final container = ProviderScope.containerOf(context, listen: false);
      final streamId = added.toStream()['id'] as String;
      await ref
          .read(localGameVideosProvider.notifier)
          .add(widget.gameKey, added);
      if (!mounted) return;
      Navigator.of(context).pop(streamId);
      if (added.unsent) {
        unawaited(
          sendGameVideoForReview(
            container,
            gameKey: widget.gameKey,
            gameId: widget.gameId,
            pgn: widget.pgn,
            video: added,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  /// What happens to the video, said before the reader adds it.
  String _whereItGoes(VideoSource? video) {
    if (!widget.sendForReview) {
      return 'It stays on this device only: nothing is sent to ChessEver.';
    }
    if (video != null && video.platform != VideoPlatform.youtube) {
      return 'It is on this game for you right away, on this device only.';
    }
    return 'It is on this game for you right away. ChessEver reviews it too, '
        'and once approved everyone watching this game sees it.';
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final info = video != null && _infoFor == video.id ? _info : null;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Add Analysis',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'A live stream or an analysis of this game, from YouTube, '
              'Twitch or Kick.',
            ),
            const SizedBox(height: 16),
            FTextFormField(
              controller: _link,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              label: const Text('Video link'),
              hint: 'Paste a video link',
              maxLength: 2048,
              enabled: !_adding,
              onSubmit: (_) => _add(),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: DesktopDialogButton(
                label: 'Paste link',
                onPress: _adding ? null : _paste,
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _notice!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            if (video != null) ...[
              const SizedBox(height: 12),
              Container(
                key: ValueKey('video_preview_${video.id}'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.ondemand_video_rounded,
                      size: 20,
                      color: context.chessColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            video.platform == VideoPlatform.youtube
                                ? 'YouTube: ${info?.title.isNotEmpty == true ? info!.title : video.id}'
                                : '${video.providerName}: ${video.id}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (info?.channel.isNotEmpty == true)
                            Text(
                              'Channel: ${info!.channel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.chessColors.secondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _whereItGoes(video),
                key: const ValueKey('video_where_it_goes'),
              ),
            ),
            const SizedBox(height: 20),
            FButton(
              onPress: _adding ? null : _add,
              child: Expanded(child: Text(_adding ? 'Adding...' : 'Add')),
            ),
            const SizedBox(height: 12),
            DesktopDialogButton(
              label: 'Close',
              onPress: _adding ? null : () => Navigator.of(context).pop(),
            ),
            if (_submissions.isNotEmpty) ...[
              const SizedBox(height: 28),
              const Text(
                'Your submissions for review',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final item in _submissions)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item['authorName'] ?? ''} - ${item['status'] ?? ''}',
                      ),
                      if (item['note'] != null) Text(item['note'] as String),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
