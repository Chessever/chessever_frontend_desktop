import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:chessever/desktop/services/board_share_service.dart';
import 'package:chessever/desktop/services/cloudflare_gif_service.dart';
import 'package:chessever/desktop/share/game_card.dart';
import 'package:chessever/desktop/share/share_picture.dart';
import 'package:chessever/desktop/share/share_poster.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_pgn.dart';
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/repository/library/library_game_event.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart'
    show exportGameToPgn;
import 'package:chessever/screens/chessboard/utils/pgn_external_compat.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:chessever/web/text_download.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

const _defaultBoardShareShowEvalBar = false;

/// Desktop-suitable share dialog for the board pane.
///
/// Presents a compact preview of the current position plus a grid of
/// share actions. Works with plain [ChessGame] + headers — no mobile
/// [GamesTourModel] required.
class BoardShareDialog extends ConsumerStatefulWidget {
  const BoardShareDialog({
    super.key,
    required this.chessGame,
    required this.headers,
    required this.position,
    required this.lastMove,
    required this.pointer,
    required this.flipped,
    this.evaluation,
    this.mate,
    this.isEvaluating = false,
    this.showEvalBar = _defaultBoardShareShowEvalBar,
    this.liveBoardPngBytes,
    this.shareUrl,
    this.allowPgnCopy = true,
    this.copyLevel = CollectionCopyLevel.full,
    this.whiteFideId,
    this.blackFideId,
    this.whitePhotoUrl,
    this.blackPhotoUrl,
  });

  final ChessGame chessGame;
  final Map<String, String> headers;
  final Position position;
  final Move? lastMove;
  final List<int> pointer;
  final bool flipped;
  final double? evaluation;
  final int? mate;
  final bool isEvaluating;
  final bool showEvalBar;

  /// The open board exactly as it stands, with the reader's arrows and marks.
  /// The picture carries it; without one it draws the position itself.
  final Uint8List? liveBoardPngBytes;
  final String? shareUrl;

  /// Whether the dialog offers "Copy PGN" and a GIF. False for a
  /// game read from a published collection this reader may not copy, which
  /// is shared as a still image and never as text or an animation.
  final bool allowPgnCopy;

  /// What "Copy PGN" and the GIF carry for a collection game (CONTRACT
  /// §10): at `moves`, the headers and main line only. `full` everywhere
  /// else.
  final CollectionCopyLevel copyLevel;
  final int? whiteFideId;
  final int? blackFideId;
  final String? whitePhotoUrl;
  final String? blackPhotoUrl;

  @override
  ConsumerState<BoardShareDialog> createState() => _BoardShareDialogState();
}

class _BoardShareDialogState extends ConsumerState<BoardShareDialog> {
  bool _isCapturing = false;
  bool _isGeneratingGif = false;
  bool _isSavingGif = false;
  String? _generatedGifPath;
  String _gifProgressLabel = 'Submitting…';
  final Map<_PictureChoice, BoardShareRaster> _pictures = {};
  late _PictureChoice _choice;
  bool _onGif = false;
  Uint8List? _picture;
  bool _pictureFailed = false;

  @override
  void initState() {
    super.initState();
    WebEvent.shareClick.track(WebPlacement.board);
    _choice = (
      // Nobody means to send an untouched board: before the first move the
      // picture opens on the end of the game.
      gameEnd: _offersGameEnd && widget.position.fen == _startFen,
      result: true,
      evalBar: widget.showEvalBar,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPicture());
  }

  String get _startFen => widget.chessGame.startingFen;

  /// Whether the end of the game is a picture of its own.
  bool get _offersGameEnd {
    final line = widget.chessGame.mainline;
    return line.isNotEmpty && line.last.fen != widget.position.fen;
  }

  bool get _hasEval => widget.evaluation != null || widget.mate != null;

  BoardShareRaster get _staticImage {
    final choice = _choice;
    return _pictures[choice] ??= BoardShareRaster(
      () => _capturePicture(choice),
    );
  }

  Future<void> _showPicture() async {
    final choice = _choice;
    try {
      final picture = await _staticImage.bytes();
      if (mounted && choice == _choice) {
        setState(() {
          _picture = picture;
          _pictureFailed = false;
        });
      }
    } catch (error) {
      debugPrint('Share picture failed: $error');
      if (mounted && choice == _choice) setState(() => _pictureFailed = true);
    }
  }

  void _choose(_PictureChoice choice) {
    setState(() => _choice = choice);
    unawaited(_showPicture());
  }

  @override
  void dispose() {
    unawaited(_deleteTemporaryGif(_generatedGifPath));
    super.dispose();
  }

  String get _whiteName => widget.headers['White']?.trim() ?? 'White';
  String get _blackName => widget.headers['Black']?.trim() ?? 'Black';
  String get _event => boardShareDisplayEvent(widget.headers) ?? '';
  String get _result => widget.headers['Result']?.trim() ?? '';
  String get _whiteTitle => _header('WhiteTitle') ?? '';
  String get _blackTitle => _header('BlackTitle') ?? '';
  String get _whiteFederation =>
      _header('WhiteFed') ??
      _header('WhiteFederation') ??
      _header('WhiteCountry') ??
      '';
  String get _blackFederation =>
      _header('BlackFed') ??
      _header('BlackFederation') ??
      _header('BlackCountry') ??
      '';
  int? get _whiteRating => _headerInt('WhiteElo');
  int? get _blackRating => _headerInt('BlackElo');
  int? get _whiteFideId => widget.whiteFideId ?? _headerInt('WhiteFideId');
  int? get _blackFideId => widget.blackFideId ?? _headerInt('BlackFideId');
  String? get _whiteScore => _scoreFor(isWhite: true);
  String? get _blackScore => _scoreFor(isWhite: false);
  String? get _shareUrl => boardShareVisibleUrl(widget.shareUrl);

  String get _pgn => exportGameToPgn(widget.chessGame);

  String? _header(String key) {
    final value = widget.headers[key]?.trim();
    return value == null || value.isEmpty || value == '?' ? null : value;
  }

  int? _headerInt(String key) {
    final value = int.tryParse(_header(key) ?? '');
    return value == null || value <= 0 ? null : value;
  }

  String? _scoreFor({required bool isWhite}) {
    switch (_result) {
      case '1-0':
        return isWhite ? '1' : '0';
      case '0-1':
        return isWhite ? '0' : '1';
      case '1/2-1/2':
        return '½';
      default:
        return null;
    }
  }

  bool get _hasMoves => widget.chessGame.mainline.isNotEmpty;

  /// The picture that is shown, copied and saved: the players, the board, the
  /// event and the move.
  Future<Uint8List> _capturePicture(_PictureChoice choice) async {
    final end = choice.gameEnd ? widget.chessGame.mainline.last : null;
    final path =
        end == null ? _pathForCurrentPointer() : widget.chessGame.mainline;
    final settings =
        ref.read(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final photos = await _resolvePlayerPhotos();
    final faces =
        mounted
            ? await Future.wait([
              loadSharePhoto(context, photos.whitePhotoUrl),
              loadSharePhoto(context, photos.blackPhotoUrl),
            ])
            : const <ImageProvider?>[null, null];
    final clocks = _clocksAfter(path);
    final poster = GameShareImageCard(
      width: kSharePictureWidth,
      white: GameSharePlayer(
        name: _whiteName,
        title: _whiteTitle,
        rating: _whiteRating,
        federation: _whiteFederation,
        photo: faces[0],
        clock: clocks.whiteClock,
        score: choice.result ? _whiteScore : null,
      ),
      black: GameSharePlayer(
        name: _blackName,
        title: _blackTitle,
        rating: _blackRating,
        federation: _blackFederation,
        photo: faces[1],
        clock: clocks.blackClock,
        score: choice.result ? _blackScore : null,
      ),
      fen: end?.fen ?? widget.position.fen,
      boardSettings: cg.ChessboardSettings(
        enableCoordinates: true,
        animationDuration: Duration.zero,
        colorScheme: settings.colorScheme,
        pieceAssets: settings.pieceAssets,
        borderRadius: BorderRadius.zero,
        boxShadow: const [],
      ),
      boardPng: end == null ? widget.liveBoardPngBytes : null,
      lastMove: end == null ? widget.lastMove : Move.parse(end.uci),
      event: [
        if (_event.isNotEmpty) _event,
        if (boardShareRoundLabel(_header('Round')) case final round?) round,
      ].join('  ·  '),
      move: _moveLabel(path),
      flipped: widget.flipped,
      // The evaluation belongs to the position on the board.
      showEvalBar: choice.evalBar && end == null,
      evaluation: widget.evaluation,
      mate: widget.mate,
    );
    if (!mounted) throw StateError('The share dialog was closed');
    final bytes = await captureSharePoster(context, poster: poster);
    if (bytes == null) throw StateError('Capture returned null');
    return bytes;
  }

  /// "40…Nb6" for the move on the board; the whole game's last move where the
  /// dialog was opened from a list.
  String? _moveLabel(List<ChessMove> path) {
    final line = widget.chessGame.mainline;
    final move =
        path.isNotEmpty
            ? path.last
            : widget.pointer.isEmpty &&
                line.isNotEmpty &&
                line.last.fen == widget.position.fen
            ? line.last
            : null;
    if (move == null) return null;
    return '${move.num}${move.turn == ChessColor.white ? '. ' : '…'}${move.san}';
  }

  Future<void> _copyImage() async {
    setState(() => _isCapturing = true);
    try {
      await BoardShareService.copyPngBytesToClipboard(_staticImage.bytes());
      _showToast('Image copied', isError: false);
    } catch (e) {
      _showToast('Couldn’t copy image. Try Save image.', isError: true);
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  /// A phone's own share sheet, which reaches the apps on it.
  Future<void> _sendImage() async {
    try {
      await BoardShareService.sharePngBytes(await _staticImage.bytes());
      WebEvent.shareComplete.track(WebPlacement.board);
    } catch (error) {
      debugPrint('Share sheet failed: $error');
      _showToast('Couldn’t share. Try Save image.', isError: true);
    }
  }

  Future<void> _downloadImage() async {
    setState(() => _isCapturing = true);
    try {
      final bytes = await _staticImage.bytes();
      await BoardShareService.savePngBytesToDisk(
        bytes,
        defaultName: _defaultExportName('png'),
      );
      _showToast('Image saved', isError: false);
    } catch (e) {
      _showToast('Failed to save image', isError: true);
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _generateGif() async {
    if (!boardShareOffersGif(
      allowPgnCopy: widget.allowPgnCopy,
      copyLevel: widget.copyLevel,
    )) {
      return;
    }
    if (!_hasMoves) {
      _showToast('No moves to animate', isError: true);
      return;
    }
    if (needsWebAccount &&
        (!await requestVisitorGate(context, VisitorGateAction.generateGif) ||
            !mounted)) {
      return;
    }
    setState(() {
      _isGeneratingGif = true;
      _gifProgressLabel = 'Submitting…';
    });
    CloudflareGifService? service;
    try {
      service = CloudflareGifService.fromDesktopEnvironment();
      if (mounted) {
        setState(() => _gifProgressLabel = 'Loading player photos…');
      }
      final photos = await _resolvePlayerPhotos();
      final photoData = await Future.wait([
        _cloudPhotoData(photos.whitePhotoUrl, playerLabel: 'white'),
        _cloudPhotoData(photos.blackPhotoUrl, playerLabel: 'black'),
      ]);
      if (mounted) {
        setState(() => _gifProgressLabel = 'Submitting…');
      }
      final job = await service.submitJob(
        // The GIF renders the game's moves and marks, so it carries what a
        // copy of a collection game may carry (CONTRACT §10).
        pgn: collectionCopyPgn(_pgn, widget.copyLevel),
        flipped: widget.flipped,
        metadata: <String, Object?>{
          'white': _whiteName,
          'black': _blackName,
          if (_whiteTitle.isNotEmpty) 'whiteTitle': _whiteTitle,
          if (_blackTitle.isNotEmpty) 'blackTitle': _blackTitle,
          if (_whiteRating != null) 'whiteRating': _whiteRating,
          if (_blackRating != null) 'blackRating': _blackRating,
          if (_whiteFederation.isNotEmpty) 'whiteFederation': _whiteFederation,
          if (_blackFederation.isNotEmpty) 'blackFederation': _blackFederation,
          if (photoData[0] != null) 'whitePhotoData': photoData[0],
          if (photoData[1] != null) 'blackPhotoData': photoData[1],
          if (_event.isNotEmpty) 'event': _event,
          if (_result.isNotEmpty) 'result': _result,
        },
      );
      debugPrint('Cloud GIF job submitted: ${job.id}');
      final completed = await service.waitUntilComplete(
        job.id,
        isCancelled: () => !mounted,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _gifProgressLabel = _gifProgressText(progress));
        },
      );
      if (!mounted) return;
      setState(() => _gifProgressLabel = 'Loading GIF preview…');
      final temporaryDirectory = await getTemporaryDirectory();
      final temporaryPath =
          '${temporaryDirectory.path}$hostPathSeparator'
          'chessever_gif_preview_${DateTime.now().microsecondsSinceEpoch}.gif';
      await service.downloadToFile(
        jobId: completed.id,
        outputPath: temporaryPath,
      );
      if (!mounted) {
        await _deleteTemporaryGif(temporaryPath);
        return;
      }
      final previousPath = _generatedGifPath;
      setState(() => _generatedGifPath = temporaryPath);
      unawaited(_deleteTemporaryGif(previousPath));
      _showToast('GIF ready to preview', isError: false);
    } on CloudflareGifCancelled {
      // Closing the dialog only stops polling. The Workflow continues and the
      // deterministic request will resume when Share is opened again.
    } on CloudflareGifException catch (error) {
      debugPrint(
        'Cloud GIF failed: code=${error.code}, '
        'status=${error.statusCode ?? 'n/a'}, message=${error.message}',
      );
      _showToast('${error.message} [${error.code}]', isError: true);
    } catch (error, stackTrace) {
      debugPrint('Unexpected Cloud GIF failure: $error\n$stackTrace');
      _showToast(
        'Cloud GIF generation failed. [unexpected_client_error]',
        isError: true,
      );
    } finally {
      service?.close();
      if (mounted) setState(() => _isGeneratingGif = false);
    }
  }

  Future<void> _saveGeneratedGif() async {
    final generatedGifPath = _generatedGifPath;
    if (generatedGifPath == null) return;

    if (kIsWeb) {
      // The browser's download stands in for the desktop save dialog.
      try {
        final bytes = await io.File(generatedGifPath).readAsBytes();
        downloadBytesFile(_defaultExportName('gif'), bytes, 'image/gif');
        _showToast('GIF downloaded', isError: false);
      } catch (error) {
        debugPrint('Failed to download generated GIF: $error');
        _showToast('Failed to download GIF', isError: true);
      }
      return;
    }

    setState(() => _isSavingGif = true);
    try {
      final savedPath = await BoardShareService.saveGifFileToDisk(
        io.File(generatedGifPath),
        defaultName: _defaultExportName('gif'),
      );
      if (savedPath == null || !mounted) return;
      _showToast('GIF saved', isError: false);
    } catch (error, stackTrace) {
      debugPrint('Failed to save generated GIF: $error\n$stackTrace');
      if (mounted) _showToast('Failed to save GIF', isError: true);
    } finally {
      if (mounted) setState(() => _isSavingGif = false);
    }
  }

  Future<void> _deleteTemporaryGif(String? path) async {
    if (path == null) return;
    try {
      final file = io.File(path);
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Failed to remove temporary GIF preview: $error');
    }
  }

  Future<String?> _cloudPhotoData(
    String? photoUrl, {
    required String playerLabel,
  }) async {
    final uri = Uri.tryParse(photoUrl?.trim() ?? '');
    if (uri == null || uri.scheme != 'https') {
      debugPrint(
        'Cloud GIF $playerLabel photo omitted: no valid HTTPS photo URL.',
      );
      return null;
    }
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final response = await http
            .get(uri)
            .timeout(const Duration(seconds: 5));
        if (response.statusCode != 200) {
          if (attempt == 1 && response.statusCode >= 500) {
            debugPrint(
              'Cloud GIF $playerLabel photo download returned '
              'HTTP ${response.statusCode}; retrying once.',
            );
            continue;
          }
          debugPrint(
            'Cloud GIF $playerLabel photo omitted: '
            'download returned HTTP ${response.statusCode}.',
          );
          return null;
        }
        if (response.bodyBytes.isEmpty) {
          debugPrint('Cloud GIF $playerLabel photo omitted: empty response.');
          return null;
        }
        if (response.bodyBytes.length > 512 * 1024) {
          debugPrint(
            'Cloud GIF $playerLabel photo omitted: '
            '${response.bodyBytes.length} bytes exceeds 512 KiB.',
          );
          return null;
        }
        final rawContentType =
            response.headers['content-type']?.split(';').first.trim() ?? '';
        final contentType = cloudGifPhotoMimeType(response.bodyBytes);
        if (contentType == null) {
          debugPrint(
            'Cloud GIF $playerLabel photo omitted: '
            'unsupported image bytes (response type: '
            '${rawContentType.isEmpty ? 'missing' : rawContentType}).',
          );
          return null;
        }
        debugPrint(
          'Cloud GIF $playerLabel photo attached: '
          '${response.bodyBytes.length} bytes, $contentType.',
        );
        return 'data:$contentType;base64,${base64Encode(response.bodyBytes)}';
      } catch (error) {
        if (attempt == 1) {
          debugPrint(
            'Cloud GIF $playerLabel photo download failed; retrying once: '
            '$error',
          );
          continue;
        }
        debugPrint('Cloud GIF $playerLabel photo unavailable: $error');
        return null;
      }
    }
    return null;
  }

  String _gifProgressText(CloudflareGifJob job) =>
      boardShareGifProgressText(job);

  String _defaultExportName(String extension) {
    final date = _header('Date')?.replaceAll('.', '-');
    final parts = [
      'chessever',
      _sanitizeFilename('$_whiteName vs $_blackName'),
      if (date != null && date.isNotEmpty) _sanitizeFilename(date),
    ].where((part) => part.isNotEmpty).join('_');
    final normalizedExtension =
        extension.startsWith('.') ? extension.substring(1) : extension;
    return '$parts.$normalizedExtension';
  }

  ({String? whiteClock, String? blackClock}) _clocksAfter(
    List<ChessMove> path,
  ) {
    String? whiteClock;
    String? blackClock;
    for (var i = path.length - 1; i >= 0; i--) {
      final move = path[i];
      final clockTime = move.clockTime?.trim();
      if (clockTime == null || clockTime.isEmpty) continue;
      if (move.turn == ChessColor.white && whiteClock == null) {
        whiteClock = clockTime;
      } else if (move.turn == ChessColor.black && blackClock == null) {
        blackClock = clockTime;
      }
      if (whiteClock != null && blackClock != null) break;
    }
    return (whiteClock: whiteClock, blackClock: blackClock);
  }

  Future<({String? whitePhotoUrl, String? blackPhotoUrl})>
  _resolvePlayerPhotos() async {
    Future<String?> photoFor(String? preferredUrl, int? fideId) async {
      final url =
          preferredUrl?.trim().isNotEmpty == true
              ? preferredUrl!.trim()
              : fideId == null || fideId <= 0
              ? null
              : await FidePhotoService.getPhotoUrlOrNull('$fideId');
      final trimmed = url?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    }

    final urls = await Future.wait([
      photoFor(widget.whitePhotoUrl, _whiteFideId),
      photoFor(widget.blackPhotoUrl, _blackFideId),
    ]);
    return (whitePhotoUrl: urls[0], blackPhotoUrl: urls[1]);
  }

  List<ChessMove> _pathForCurrentPointer() {
    final pointer = widget.pointer;
    final path = <ChessMove>[];
    if (pointer.isEmpty) return path;

    ChessLine? currentLine = widget.chessGame.mainline;
    ChessMove? currentMove;

    for (var i = 0; i < pointer.length; i++) {
      final index = pointer[i];
      if (i.isEven) {
        if (currentLine == null || index >= currentLine.length) break;
        path.addAll(currentLine.take(index + 1));
        currentMove = currentLine[index];
        if (i == pointer.length - 1) break;
      } else {
        if (currentMove == null ||
            currentMove.variations == null ||
            index >= currentMove.variations!.length) {
          break;
        }
        final variation = currentMove.variations![index];
        if (variation.isNotEmpty && variation.first.turn == currentMove.turn) {
          path.removeLast();
        }
        currentLine = variation;
      }
    }
    return path;
  }

  Future<void> _copyPgn() async {
    if (!await ensureWebPgnAccess(context, importing: false)) return;
    try {
      // The clipboard leaves the app; the GIF job above keeps the native
      // `$240`–`$247` block it renders badges from.
      await BoardShareService.copyToClipboard(
        toExternalCompatiblePgn(collectionCopyPgn(_pgn, widget.copyLevel)),
      );
      WebEvent.copyPgn.track(WebPlacement.board);
      _showToast('PGN copied to clipboard', isError: false);
    } catch (e) {
      _showToast('Failed to copy PGN', isError: true);
    }
  }

  Future<void> _copyLink() async {
    final url = _shareUrl;
    if (url == null) {
      _showToast('No shareable link for this game', isError: true);
      return;
    }
    try {
      await BoardShareService.copyToClipboard(url);
      WebEvent.copyLink.track(WebPlacement.board);
      _showToast('Link copied to clipboard', isError: false);
    } catch (e) {
      _showToast('Failed to copy link', isError: true);
    }
  }

  /// The link with its Copy button, and the places it can go straight to.
  Widget _buildLink(String url) {
    final colors = context.chessColors;
    final title = '$_whiteName vs $_blackName';
    final targets = <(String, Uri)>[
      ('WhatsApp', Uri.https('wa.me', '/', {'text': '$title $url'})),
      (
        'Telegram',
        Uri.https('t.me', '/share/url', {'url': url, 'text': title}),
      ),
      ('X', Uri.https('x.com', '/intent/post', {'url': url, 'text': title})),
      (
        'Facebook',
        Uri.https('www.facebook.com', '/sharer/sharer.php', {'u': url}),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: DesktopButtonMetrics.height,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: BorderRadius.circular(
                    DesktopButtonMetrics.radius,
                  ),
                  border: Border.all(color: colors.divider),
                ),
                child: Text(
                  url.replaceFirst('https://', ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.secondary, fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 8),
            DesktopDialogButton(
              label: 'Copy link',
              icon: Icons.link_rounded,
              onPress: _copyLink,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (index, (label, uri)) in targets.indexed) ...[
              if (index > 0) const SizedBox(width: 6),
              // The one-letter name needs less of the row.
              Expanded(
                flex: label.length > 1 ? 9 : 5,
                child: DesktopDialogButton(
                  label: label,
                  tooltip: 'Send the link on $label',
                  tone: DesktopDialogButtonTone.ghost,
                  fillWidth: true,
                  onPress: () => _openTarget(uri),
                  child: Center(
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<void> _openTarget(Uri uri) async {
    if (await launchDesktopWebUrl(uri)) {
      WebEvent.shareComplete.track(WebPlacement.board);
    } else {
      _showToast('Couldn’t open ${uri.host}', isError: true);
    }
  }

  /// The GIF once there is one, else the picture itself, as it goes out.
  Widget _buildPreview({required double height}) {
    final gif = _onGif ? _generatedGifPath : null;
    final picture = _picture;
    if (gif == null && picture == null) {
      return SizedBox(
        height: height,
        width: height * 0.7,
        child: Center(
          child:
              // The link and the PGN are still there to share.
              _pictureFailed
                  ? Text(
                    'The picture could not be drawn.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.chessColors.secondary),
                  )
                  : SizedBox.square(
                    dimension: 22,
                    child: DesktopSpinner(
                      strokeWidth: 2.5,
                      color: context.chessColors.accent,
                    ),
                  ),
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child:
            gif != null
                ? Image.file(
                  io.File(gif),
                  key: ValueKey<String>('board-share-gif-preview:$gif'),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.high,
                )
                : Image.memory(
                  picture!,
                  key: const ValueKey<String>('board-share-live-preview'),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.high,
                ),
      ),
    );
  }

  Widget _buildSwitch(
    String label, {
    required bool value,
    required ValueChanged<bool> onChange,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 14,
            ),
          ),
        ),
        FSwitch(
          style: (style) => style.copyWith(childPadding: EdgeInsets.zero),
          value: value,
          onChange: onChange,
          semanticsLabel: label,
        ),
      ],
    ),
  );

  Widget _buildPictureOptions({required bool phone}) {
    final evalOffered = widget.showEvalBar && _hasEval && !_choice.gameEnd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_offersGameEnd)
          DesktopSegmentedTabs<bool>(
            expand: true,
            tabs: const [
              DesktopSegmentedTab(value: false, label: 'This position'),
              DesktopSegmentedTab(value: true, label: 'End of game'),
            ],
            selected: _choice.gameEnd,
            onChanged:
                (end) => _choose((
                  gameEnd: end,
                  result: _choice.result,
                  evalBar: _choice.evalBar,
                )),
          ),
        if (_whiteScore != null)
          _buildSwitch(
            'Show the result',
            value: _choice.result,
            onChange:
                (on) => _choose((
                  gameEnd: _choice.gameEnd,
                  result: on,
                  evalBar: _choice.evalBar,
                )),
          ),
        if (evalOffered)
          _buildSwitch(
            'Show the engine bar',
            value: _choice.evalBar,
            onChange:
                (on) => _choose((
                  gameEnd: _choice.gameEnd,
                  result: _choice.result,
                  evalBar: on,
                )),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: DesktopDialogButton(
                label: phone ? 'Share image' : 'Copy image',
                icon: phone ? Icons.ios_share_rounded : Icons.copy_rounded,
                tone: DesktopDialogButtonTone.primary,
                fillWidth: true,
                onPress:
                    _isCapturing || _pictureFailed
                        ? null
                        : phone
                        ? _sendImage
                        : _copyImage,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DesktopDialogButton(
                label: 'Save image',
                icon: Icons.download_rounded,
                fillWidth: true,
                onPress: _isCapturing || _pictureFailed ? null : _downloadImage,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGifOptions() {
    final note = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 14,
      height: 1.4,
    );
    final busy = _isGeneratingGif || _isSavingGif;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _generatedGifPath != null
              ? 'Your GIF is ready.'
              : 'The whole game, move by move. It takes a few seconds to make.',
          style: note,
        ),
        const SizedBox(height: 16),
        if (busy)
          SizedBox(
            height: DesktopButtonMetrics.height,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: DesktopSpinner(
                    strokeWidth: 2.5,
                    color: context.chessColors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _isGeneratingGif ? _gifProgressLabel : 'Saving GIF…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: note,
                  ),
                ),
              ],
            ),
          )
        else
          DesktopDialogButton(
            label: _generatedGifPath == null ? 'Create GIF' : 'Save GIF',
            icon:
                _generatedGifPath == null
                    ? Icons.gif_box_outlined
                    : Icons.download_rounded,
            tone: DesktopDialogButtonTone.primary,
            fillWidth: true,
            onPress:
                _generatedGifPath == null ? _generateGif : _saveGeneratedGif,
          ),
      ],
    );
  }

  Widget _buildControls({required bool phone}) {
    final actions = boardShareActions(
      allowPgnCopy: widget.allowPgnCopy,
      copyLevel: widget.copyLevel,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (actions.contains(BoardShareAction.gif)) ...[
          DesktopSegmentedTabs<bool>(
            expand: true,
            tabs: const [
              DesktopSegmentedTab(
                value: false,
                label: 'Picture',
                icon: Icons.image_outlined,
              ),
              DesktopSegmentedTab(
                value: true,
                label: 'GIF',
                icon: Icons.gif_box_outlined,
              ),
            ],
            selected: _onGif,
            onChanged: (gif) => setState(() => _onGif = gif),
          ),
          const SizedBox(height: 14),
        ],
        if (_onGif) _buildGifOptions() else _buildPictureOptions(phone: phone),
      ],
    );
  }

  /// The link and the PGN: the same whichever picture is chosen.
  Widget _buildLinkAndPgn() {
    final url = _shareUrl;
    final copiesPgn = boardShareActions(
      allowPgnCopy: widget.allowPgnCopy,
      copyLevel: widget.copyLevel,
    ).contains(BoardShareAction.pgn);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (url != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: ColoredBox(
              color: context.chessColors.divider,
              child: const SizedBox(height: 1),
            ),
          ),
          _buildLink(url),
        ],
        if (copiesPgn) ...[
          const SizedBox(height: 8),
          DesktopDialogButton(
            label: 'Copy PGN',
            icon: Icons.notes_rounded,
            fillWidth: true,
            onPress: _copyPgn,
          ),
        ],
      ],
    );
  }

  Widget _buildTitle() => Row(
    children: [
      Expanded(
        child: Text(
          'Share game',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      DesktopDialogIconButton(
        icon: Icons.close_rounded,
        tooltip: 'Close',
        onPress: () => Navigator.of(context).pop(),
      ),
    ],
  );

  void _showToast(String message, {required bool isError}) {
    if (!mounted) return;
    showDesktopToast(context, message, error: isError);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final screen = MediaQuery.sizeOf(context);
    final wide = screen.width >= 800;
    final phone = isCompactWebLayout(context);
    final Widget body;
    if (wide) {
      final height = (screen.height - 80).clamp(320.0, 580.0);
      body = SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 412,
              padding: const EdgeInsets.all(20),
              alignment: Alignment.center,
              color: colors.background,
              child: _buildPreview(height: height - 40),
            ),
            Expanded(
              child: LayoutBuilder(
                // The link rests at the foot; a short window scrolls it all.
                builder:
                    (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 14, 20, 20),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 34,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              children: [
                                _buildTitle(),
                                const SizedBox(height: 14),
                                _buildControls(phone: phone),
                              ],
                            ),
                            _buildLinkAndPgn(),
                          ],
                        ),
                      ),
                    ),
              ),
            ),
          ],
        ),
      );
    } else {
      body = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTitle(),
            const SizedBox(height: 10),
            Center(
              child: _buildPreview(
                height: (screen.height * 0.42).clamp(220.0, 380.0),
              ),
            ),
            const SizedBox(height: 14),
            _buildControls(phone: phone),
            _buildLinkAndPgn(),
          ],
        ),
      );
    }
    return FTheme(
      data: colors.forui,
      child: Center(
        child: Container(
          width: wide ? 800 : math.min(440, screen.width - 24),
          constraints: BoxConstraints(maxHeight: screen.height - 32),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.panel,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.divider),
          ),
          child: body,
        ),
      ),
    );
  }
}

/// What the reader chose to put on the picture.
typedef _PictureChoice = ({bool gameEnd, bool result, bool evalBar});

/// Draws the picture once for a dialog: what is shown is what is copied and
/// what is saved.
@visibleForTesting
class BoardShareRaster {
  BoardShareRaster(this._capture);

  final Future<Uint8List> Function() _capture;
  Future<Uint8List>? _bytes;

  Future<Uint8List> bytes() async {
    final pending = _bytes ??= _capture();
    try {
      return await pending;
    } catch (_) {
      // A failed draw may be asked for again.
      if (identical(_bytes, pending)) _bytes = null;
      rethrow;
    }
  }
}

/// Whether the dialog offers a GIF. A GIF replays every move of the
/// game, so it is a copy: offered only where the PGN may be copied and the
/// game's copy level is not `none` (CONTRACT §8 and §10). The static image
/// (one position) stays available.
@visibleForTesting
bool boardShareOffersGif({
  required bool allowPgnCopy,
  required CollectionCopyLevel copyLevel,
}) => allowPgnCopy && copyLevel != CollectionCopyLevel.none;

enum BoardShareAction { image, gif, pgn }

/// What the window may send for this game. The still image is always there.
@visibleForTesting
Set<BoardShareAction> boardShareActions({
  required bool allowPgnCopy,
  required CollectionCopyLevel copyLevel,
}) => {
  BoardShareAction.image,
  if (boardShareOffersGif(allowPgnCopy: allowPgnCopy, copyLevel: copyLevel))
    BoardShareAction.gif,
  if (allowPgnCopy) BoardShareAction.pgn,
};

@visibleForTesting
String? boardShareVisibleUrl(String? shareUrl) {
  final url = shareUrl?.trim();
  return url == null || url.isEmpty ? null : url;
}

@visibleForTesting
String? cloudGifPhotoMimeType(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return null;
}

/// "Round 14" from a PGN's "14.3" or a broadcast's "round-14"; a round with a
/// name of its own keeps it, and an unknown one is left out.
@visibleForTesting
String? boardShareRoundLabel(String? round) {
  final value = round?.trim() ?? '';
  if (value.isEmpty || value == '?' || value == '-') return null;
  final number = RegExp(
    r'^(?:round[\s_-]*)?(\d{1,3})(?:\.\d+)*$',
    caseSensitive: false,
  ).firstMatch(value);
  if (number != null) return 'Round ${number.group(1)}';
  if (!RegExp(r'^[a-z0-9]+(?:[-_][a-z0-9]+)*$').hasMatch(value)) return value;
  final words = value.replaceAll(RegExp('[-_]+'), ' ');
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

String _sanitizeFilename(String input) {
  return input
      .replaceAll(RegExp(r'[^\w\s-]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
}

@visibleForTesting
String? boardShareDisplayEvent(Map<String, String> headers) {
  String? header(String key) {
    final value = headers[key]?.trim();
    if (value == null || value.isEmpty || value == '?') return null;
    return value;
  }

  return header('BroadcastName') ??
      header('Broadcast Name') ??
      header('GroupBroadcastName') ??
      header('Group Broadcast Name') ??
      // A Lichess pairing label is not the event (Trello #1540).
      savedGameEventName(headers);
}

/// User-visible GIF job progress label. Must stay product-neutral (no vendor names).
@visibleForTesting
String boardShareGifProgressText(CloudflareGifJob job) {
  final frames =
      job.totalFrames > 0
          ? ' ${job.completedFrames.clamp(0, job.totalFrames)}/${job.totalFrames}'
          : '';
  return switch (job.stage) {
    CloudflareGifJobStatus.queued => 'Queued…',
    CloudflareGifJobStatus.analyzing => 'Analyzing positions$frames…',
    CloudflareGifJobStatus.rendering => 'Rendering frames$frames…',
    CloudflareGifJobStatus.encoding => 'Encoding GIF…',
    CloudflareGifJobStatus.storing => 'Finalizing GIF…',
    CloudflareGifJobStatus.succeeded => 'GIF ready',
    CloudflareGifJobStatus.failed => 'GIF generation failed',
  };
}

/// Show the desktop share dialog.
Future<void> showBoardShareDialog(
  BuildContext context, {
  required ChessGame chessGame,
  required Map<String, String> headers,
  required Position position,
  required Move? lastMove,
  required List<int> pointer,
  required bool flipped,
  double? evaluation,
  int? mate,
  bool isEvaluating = false,
  bool showEvalBar = _defaultBoardShareShowEvalBar,
  Uint8List? liveBoardPngBytes,
  String? shareUrl,
  int? whiteFideId,
  int? blackFideId,
  String? whitePhotoUrl,
  String? blackPhotoUrl,
  bool allowPgnCopy = true,
  CollectionCopyLevel copyLevel = CollectionCopyLevel.full,
}) {
  return showDesktopDialog<void>(
    context,
    builder:
        (_) => BoardShareDialog(
          chessGame: chessGame,
          headers: headers,
          position: position,
          lastMove: lastMove,
          pointer: pointer,
          flipped: flipped,
          evaluation: evaluation,
          mate: mate,
          isEvaluating: isEvaluating,
          showEvalBar: showEvalBar,
          liveBoardPngBytes: liveBoardPngBytes,
          shareUrl: shareUrl,
          allowPgnCopy: allowPgnCopy,
          copyLevel: copyLevel,
          whiteFideId: whiteFideId,
          blackFideId: blackFideId,
          whitePhotoUrl: whitePhotoUrl,
          blackPhotoUrl: blackPhotoUrl,
        ),
  );
}
