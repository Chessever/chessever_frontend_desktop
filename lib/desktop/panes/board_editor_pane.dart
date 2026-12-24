import 'dart:math' as math;
import 'package:chessground/chessground.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/web_pgn_access.dart';
import 'package:dartchess/dartchess.dart' hide Board;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/board_editor_pgn_import.dart';
import 'package:chessever/desktop/services/local_chess_drop_zone.dart';
import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/play/play_from_here.dart';
import 'package:chessever/desktop/services/web_file_intake.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/opening_explorer_seed.dart';
import 'package:chessever/desktop/widgets/board_editor_import_chooser_dialog.dart';
import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/widgets/desktop_play_from_here_button.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/pressable_scale.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/board_editor/board_editor_state.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/pgn_file_intake_service.dart';
import 'package:chessever/theme/app_theme.dart';

/// Desktop-native board editor pane.
///
/// Replaces the mobile-first [BoardEditorScreen] with a layout designed
/// for keyboard+mouse: a large board on the left and a compact control
/// rail on the right. All chrome uses forui (`docs/agents/desktop-ui.md`).
class BoardEditorPane extends ConsumerStatefulWidget {
  const BoardEditorPane({super.key});

  @override
  ConsumerState<BoardEditorPane> createState() => _BoardEditorPaneState();
}

Future<String?> showBoardPositionSetupDialog(
  BuildContext context, {
  required WidgetRef ref,
  required String initialFen,
}) {
  ref.read(boardEditorProvider.notifier).loadFen(initialFen);
  final compact = isCompactWebLayout(context);
  return showDesktopModal<String>(
    context,
    title: 'Position Setup',
    maxWidth: 1160,
    maxHeight:
        compact
            ? positionSetupCompactMaxHeight(MediaQuery.sizeOf(context).height)
            : 900,
    barrierDismissible: true,
    builder:
        (dialogContext) => BoardPositionSetupDialog(
          initialFen: initialFen,
          onApply: (fen) => Navigator.of(dialogContext).pop(fen),
          onCancel: () => Navigator.of(dialogContext).pop(),
        ),
  );
}

/// Phone height of the Position Setup dialog. The modal is centred, so
/// leaving [positionSetupCompactTopClearance] above and below keeps its close
/// button clear of the page's top bar (the promo banner's own close button
/// sits there on chessever.com).
const double positionSetupCompactTopClearance = 60;

double positionSetupCompactMaxHeight(double viewportHeight) =>
    (viewportHeight - positionSetupCompactTopClearance * 2)
        .clamp(320.0, 900.0)
        .toDouble();

class BoardPositionSetupDialog extends ConsumerStatefulWidget {
  const BoardPositionSetupDialog({
    super.key,
    required this.initialFen,
    required this.onApply,
    required this.onCancel,
  });

  final String initialFen;
  final ValueChanged<String> onApply;
  final VoidCallback onCancel;

  @override
  ConsumerState<BoardPositionSetupDialog> createState() =>
      _BoardPositionSetupDialogState();
}

class _BoardPositionSetupDialogState
    extends ConsumerState<BoardPositionSetupDialog> {
  String? _validationError(BoardEditorState editorState) {
    bool hasWhiteKing = false;
    bool hasBlackKing = false;
    for (final piece in editorState.pieces.values) {
      if (piece.role == Role.king) {
        if (piece.color == Side.white) hasWhiteKing = true;
        if (piece.color == Side.black) hasBlackKing = true;
      }
    }
    if (!hasWhiteKing || !hasBlackKing) {
      return 'Position must include both kings.';
    }
    try {
      final setup = Setup.parseFen(editorState.fullFen);
      Chess.fromSetup(setup);
    } catch (_) {
      return 'Illegal position. Check king safety, side to move, and castling rights.';
    }
    return null;
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    showDesktopToast(context, message, error: error);
  }

  Future<void> _pasteFen() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clipboard?.text;
    if (raw == null || raw.trim().isEmpty) {
      _showToast('Clipboard is empty');
      return;
    }
    final extracted = _extractFen(raw);
    if (extracted == null) {
      _showToast('Invalid FEN', error: true);
      return;
    }
    ref.read(boardEditorProvider.notifier).loadFen(extracted);
    _showToast('FEN pasted');
  }

  void _copyFen(String fen) {
    Clipboard.setData(ClipboardData(text: fen));
    _showToast('FEN copied to clipboard');
  }

  void _apply(BoardEditorState editorState) {
    final error = _validationError(editorState);
    if (error != null) {
      _showToast(error, error: true);
      return;
    }
    widget.onApply(editorState.fullFen);
  }

  @override
  Widget build(BuildContext context) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final validationError = _validationError(editorState);
    final notifier = ref.read(boardEditorProvider.notifier);

    Widget pieceRail({required bool horizontal}) => _PositionSetupPieceRail(
      boardSettings: boardSettings,
      selectedPiece: editorState.selectedPiece,
      isDeleteMode: editorState.isDeleteMode,
      horizontal: horizontal,
      onSelectPiece: notifier.selectPiece,
      onToggleDeleteMode: notifier.toggleDeleteMode,
    );

    Widget inspector({required bool scrollable}) =>
        _PositionSetupModalInspector(
          editorState: editorState,
          scrollable: scrollable,
          onLastPawnMove: notifier.setLastPawnMove,
          onMoveNumber: notifier.setFullmoves,
          onSideToMove: notifier.setSideToMove,
          onToggleCastling: ({
            bool? whiteKingside,
            bool? whiteQueenside,
            bool? blackKingside,
            bool? blackQueenside,
          }) {
            notifier.toggleCastling(
              whiteKingside: whiteKingside,
              whiteQueenside: whiteQueenside,
              blackKingside: blackKingside,
              blackQueenside: blackQueenside,
            );
          },
          onCopyFen: () => _copyFen(editorState.fullFen),
          onPasteFen: _pasteFen,
        );

    final board = _BoardWithEvalBar(
      editorState: editorState,
      boardSettings: boardSettings,
      showEvalBar: false,
    );

    if (isCompactWebLayout(context)) {
      return _buildCompact(
        board: board,
        pieceRail: pieceRail(horizontal: true),
        inspector: inspector(scrollable: false),
        validationError: validationError,
        editorState: editorState,
      );
    }

    return SizedBox(
      width: 1140,
      height: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: context.chessColors.hover,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                      child: Center(child: board),
                    ),
                  ),
                ),
                VerticalDivider(width: 1, color: context.chessColors.divider),
                SizedBox(width: 102, child: pieceRail(horizontal: false)),
                VerticalDivider(width: 1, color: context.chessColors.divider),
                SizedBox(width: 300, child: inspector(scrollable: true)),
              ],
            ),
          ),
          const FDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              children: [
                DesktopDialogButton(
                  label: 'Reset',
                  onPress: () => notifier.loadFen(widget.initialFen),
                ),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'Clear board',
                  onPress: notifier.clear,
                ),
                const SizedBox(width: 12),
                if (validationError != null)
                  Expanded(
                    child: Text(
                      validationError,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.error,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: 12),
                DesktopDialogButton(label: 'Cancel', onPress: widget.onCancel),
                const SizedBox(width: 8),
                DesktopDialogButton(
                  label: 'OK',
                  tone: DesktopDialogButtonTone.primary,
                  onPress:
                      validationError == null
                          ? () => _apply(editorState)
                          : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Phone layout. Portrait: the board fills the width on top, the pieces
  /// scroll sideways under it, and the position fields scroll below.
  /// Landscape: the board fills the height on the left and the pieces,
  /// fields and buttons sit beside it. The board stays put so dragging a
  /// piece on it never scrolls the dialog.
  Widget _buildCompact({
    required Widget board,
    required Widget pieceRail,
    required Widget inspector,
    required String? validationError,
    required BoardEditorState editorState,
  }) {
    final notifier = ref.read(boardEditorProvider.notifier);
    return LayoutBuilder(
      key: const ValueKey('position-setup-compact'),
      builder: (context, constraints) {
        const padding = 10.0;
        final width =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final height =
            constraints.hasBoundedHeight
                ? constraints.maxHeight
                : MediaQuery.sizeOf(context).height;
        final landscape = width > height;
        // Portrait keeps room under the board for the pieces, a slice of the
        // fields and the buttons; landscape gives the board the full height
        // and at most half the width.
        final boardSize =
            landscape
                ? (height - padding * 2).clamp(0.0, width / 2).toDouble()
                : (width - padding * 2)
                    .clamp(0.0, (height - 230).clamp(160.0, double.infinity))
                    .toDouble();

        final boardPanel = ColoredBox(
          color: context.chessColors.hover,
          child: Padding(
            padding: const EdgeInsets.all(padding),
            child: Center(
              child: SizedBox.square(
                key: const ValueKey('position-setup-compact-board'),
                dimension: boardSize,
                child: board,
              ),
            ),
          ),
        );
        final controls = <Widget>[
          SizedBox(height: 62, child: pieceRail),
          Divider(height: 1, thickness: 1, color: context.chessColors.divider),
          Expanded(
            child: DesktopScrollHost(
              child: SingleChildScrollView(
                key: const ValueKey('position-setup-compact-fields'),
                physics: const ClampingScrollPhysics(),
                child: inspector,
              ),
            ),
          ),
          const FDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (validationError != null) ...[
                  Text(
                    validationError,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    DesktopDialogButton(
                      label: 'Reset',
                      onPress: () => notifier.loadFen(widget.initialFen),
                    ),
                    const SizedBox(width: 6),
                    DesktopDialogButton(
                      label: 'Clear',
                      onPress: notifier.clear,
                    ),
                    const Spacer(),
                    DesktopDialogButton(
                      label: 'Cancel',
                      onPress: widget.onCancel,
                    ),
                    const SizedBox(width: 6),
                    DesktopDialogButton(
                      label: 'OK',
                      tone: DesktopDialogButtonTone.primary,
                      onPress:
                          validationError == null
                              ? () => _apply(editorState)
                              : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ];

        return SizedBox(
          width: width,
          height: height,
          child:
              landscape
                  ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      boardPanel,
                      VerticalDivider(
                        width: 1,
                        color: context.chessColors.divider,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: controls,
                        ),
                      ),
                    ],
                  )
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      boardPanel,
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: context.chessColors.divider,
                      ),
                      ...controls,
                    ],
                  ),
        );
      },
    );
  }
}

class _BoardEditorPaneState extends ConsumerState<BoardEditorPane> {
  String? _analysisPgnOverride;
  String? _analysisPgnStartFen;
  String _analysisWhiteName = 'White';
  String _analysisBlackName = 'Black';
  GamesTourModel? _analysisGameOverride;

  String _fenPositionKey(String fen) =>
      fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

  void _clearPgnOverride() {
    _analysisPgnOverride = null;
    _analysisPgnStartFen = null;
    _analysisWhiteName = 'White';
    _analysisBlackName = 'Black';
    _analysisGameOverride = null;
  }

  String? _analysisValidationError(BoardEditorState editorState) {
    bool hasWhiteKing = false;
    bool hasBlackKing = false;
    for (final piece in editorState.pieces.values) {
      if (piece.role == Role.king) {
        if (piece.color == Side.white) hasWhiteKing = true;
        if (piece.color == Side.black) hasBlackKing = true;
      }
    }
    if (!hasWhiteKing || !hasBlackKing) {
      return 'Position must include both kings before analysis.';
    }
    try {
      final setup = Setup.parseFen(editorState.fullFen);
      Chess.fromSetup(setup);
    } catch (_) {
      return 'Illegal position. Check king safety, side to move, and castling rights.';
    }
    return null;
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    showDesktopToast(context, message, error: error);
  }

  void _onAnalyze() {
    final editorState = ref.read(boardEditorProvider);
    final validationError = _analysisValidationError(editorState);
    if (validationError != null) {
      _showToast(validationError, error: true);
      return;
    }

    final fen = editorState.fullFen;
    final usePgnOverride =
        _analysisPgnOverride != null &&
        _analysisPgnStartFen != null &&
        _fenPositionKey(_analysisPgnStartFen!) == _fenPositionKey(fen);

    final whiteName = usePgnOverride ? _analysisWhiteName : 'White';
    final blackName = usePgnOverride ? _analysisBlackName : 'Black';

    final pgn =
        usePgnOverride
            ? _analysisPgnOverride!
            : '[Event "Board Editor"]\n'
                '[Site "ChessEver"]\n'
                '[Date "${DateTime.now().toIso8601String().split('T')[0]}"]\n'
                '[White "$whiteName"]\n'
                '[Black "$blackName"]\n'
                '[Result "*"]\n'
                '[FEN "$fen"]\n'
                '[SetUp "1"]\n'
                '\n*';

    final importedGame =
        usePgnOverride
            ? _analysisGameOverride?.copyWith(pgn: pgn, fen: fen)
            : null;
    openBoardGameTab(
      ref,
      _boardTabArgsForEditorPgn(
        pgn: pgn,
        whiteName: whiteName,
        blackName: blackName,
        fenSeed: fen,
        importedGame: importedGame,
      ),
      reuseExisting: false,
      focus: true,
    );
  }

  void _onSearchGames() {
    final editorState = ref.read(boardEditorProvider);
    final fen = editorState.fullFen;
    final validationError = _analysisValidationError(editorState);
    if (validationError != null) {
      _showToast(validationError, error: true);
      return;
    }
    ref.read(openingExplorerSeedProvider.notifier).state = OpeningExplorerSeed(
      fen: fen,
      exactFenSearch: true,
    );
    ref
        .read(desktopTabsProvider.notifier)
        .navigateActive(TabKind.openingExplorer);
  }

  void _onPlayFromHere() {
    final editorState = ref.read(boardEditorProvider);
    final validationError = _analysisValidationError(editorState);
    if (validationError != null) {
      _showToast(validationError, error: true);
      return;
    }
    showPlayFromHereDialog(
      context,
      ref,
      seed: PlayFromHereSeed(fen: editorState.fullFen),
    );
  }

  Future<void> _pasteFen() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clipboard?.text;
    if (raw == null || raw.trim().isEmpty) {
      _showToast('Clipboard is empty');
      return;
    }
    final extracted = _extractFen(raw);
    if (extracted == null) {
      _showToast('Invalid FEN', error: true);
      return;
    }
    if (!mounted) return;
    setState(_clearPgnOverride);
    ref.read(boardEditorProvider.notifier).loadFen(extracted);
    _showToast('FEN pasted');
  }

  Future<void> _pastePgn() async {
    if (!await ensureWebPgnAccess(context, importing: true) || !mounted) return;
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final pgn = clipboard?.text?.trim();
    if (pgn == null || pgn.isEmpty) {
      _showToast('Clipboard is empty');
      return;
    }

    await _handlePgnImport(
      parseBoardEditorPgnText(pgn, sourceLabel: 'clipboard'),
      emptyMessage: 'Failed to parse PGN',
    );
  }

  Future<void> _openLocalFiles() async {
    if (!await ensureWebPgnAccess(context, importing: true) || !mounted) return;
    if (kIsWeb) {
      try {
        final paths = await pickWebChessFilesIntoAppStorage(
          dialogTitle: 'Open chess files in Board Editor',
          allowedExtensions: localChessPickerExtensions,
        );
        if (paths == null || !mounted) return;
        await _openLocalChessPaths(
          paths,
          sourceLabel: paths.length == 1 ? null : 'Board Editor files',
        );
      } catch (error) {
        _showToast('Could not open chess files. $error', error: true);
      }
      return;
    }
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Open chess files in Board Editor',
      type: FileType.custom,
      allowedExtensions: localChessPickerExtensions,
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    if (files.isEmpty) return;
    final paths = files
        .map((file) => file.path)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toList(growable: false);
    if (paths.isEmpty) return;
    await _openLocalChessPaths(
      paths,
      sourceLabel: paths.length == 1 ? null : 'Board Editor files',
    );
  }

  Future<void> _openLocalFolder() async {
    if (!await ensureWebPgnAccess(context, importing: true) || !mounted) return;
    if (kIsWeb) {
      try {
        final picked = await pickWebChessFolderIntoAppStorage();
        if (picked != null && mounted) {
          await _openLocalChessPaths([picked.directory]);
        }
      } catch (error) {
        _showToast('Could not open the chess folder. $error', error: true);
      }
      return;
    }
    final directoryUri = await FilePicker.pickDirectory(
      dialogTitle: 'Open chess folder in Board Editor',
      windowsOptions: const WindowsOptions(lockParentWindow: true),
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    final directory = directoryUri?.toFilePath();
    if (directory == null || directory.isEmpty) return;
    await _openLocalChessPaths(<String>[directory]);
  }

  Future<void> _openLocalChessPaths(
    List<String> paths, {
    String? sourceLabel,
  }) async {
    if (!await ensureWebPgnAccess(context, importing: true) || !mounted) return;
    try {
      final result = await scanBoardEditorLocalChessPaths(
        paths,
        sourceLabel: sourceLabel,
      );
      await _handlePgnImport(
        result,
        emptyMessage:
            result.legacyDatabaseShellCount > 0
                ? localChessUnsupportedFormatMessage
                : 'No playable PGN entries were found.',
      );
    } catch (e) {
      _showToast('Could not open local chess files: $e', error: true);
    }
  }

  Future<void> _handlePgnImport(
    BoardEditorPgnImportResult result, {
    required String emptyMessage,
  }) async {
    if (!mounted) return;
    if (!result.hasEntries) {
      _showToast(emptyMessage, error: true);
      return;
    }

    if (result.entries.length > 1) {
      final selected = await showBoardEditorImportChooserDialog(
        context: context,
        result: result,
      );
      if (!mounted || selected == null) return;
      _loadSinglePgnEntry(selected);
      return;
    }

    _loadSinglePgnEntry(result.entries.single);
  }

  void _loadSinglePgnEntry(BoardEditorPgnImportEntry entry) {
    final rawPgn = entry.rawPgn;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final gameId =
        entry.game.gameId.isEmpty ? 'editor_$timestamp' : entry.game.gameId;
    // Scanner produces light entries with empty mainlines. Re-parse the
    // single chosen PGN here so position-vs-game routing stays accurate.
    ChessGame parsedGame;
    try {
      parsedGame = ChessGame.fromPgn(gameId, rawPgn);
    } catch (_) {
      parsedGame = entry.game.copyWith(gameId: gameId);
    }
    final finalFen =
        parsedGame.mainline.isNotEmpty
            ? parsedGame.mainline.last.fen
            : parsedGame.startingFen;
    final importedGame = chessGameToImportedGamesTourModel(
      parsedGame,
    ).copyWith(gameId: gameId, pgn: rawPgn, fen: finalFen);

    setState(() {
      _analysisPgnOverride = rawPgn;
      _analysisPgnStartFen = finalFen;
      _analysisWhiteName = importedGame.whitePlayer.name;
      _analysisBlackName = importedGame.blackPlayer.name;
      _analysisGameOverride = importedGame;
    });

    ref.read(boardEditorProvider.notifier).loadFen(finalFen);

    if (!mounted) return;
    if (parsedGame.mainline.isNotEmpty) {
      ref.read(chessboardViewFromProviderNew.notifier).state =
          ChessboardView.tour;
      openBoardGameTab(
        ref,
        _boardTabArgsForEditorPgn(
          pgn: rawPgn,
          whiteName: importedGame.whitePlayer.name,
          blackName: importedGame.blackPlayer.name,
          fenSeed: finalFen,
          importedGame: importedGame,
        ),
        reuseExisting: false,
        focus: true,
      );
    } else {
      _showToast('Loaded position from PGN');
    }
  }

  void _copyFen(String fen) {
    Clipboard.setData(ClipboardData(text: fen));
    _showToast('FEN copied to clipboard');
  }

  @override
  Widget build(BuildContext context) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();
    final validationError = _analysisValidationError(editorState);

    final workspace = _BoardWorkspace(
      editorState: editorState,
      boardSettings: boardSettings,
      validationError: validationError,
      onCopyFen: () => _copyFen(editorState.fullFen),
      onAnalyze: _onAnalyze,
      onOpenExplorer: _onSearchGames,
      onPlayFromHere: validationError == null ? _onPlayFromHere : null,
    );
    final inspector = _EditorInspector(
      editorState: editorState,
      boardSettings: boardSettings,
      validationError: validationError,
      onReset: () {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).reset();
      },
      onClear: () {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).clear();
      },
      onLastPawnMove: (move) {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).setLastPawnMove(move);
      },
      onMoveNumber: (moveNumber) {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).setFullmoves(moveNumber);
      },
      onSideToMove: (side) {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).setSideToMove(side);
      },
      onToggleCastling: ({
        bool? whiteKingside,
        bool? whiteQueenside,
        bool? blackKingside,
        bool? blackQueenside,
      }) {
        setState(_clearPgnOverride);
        ref
            .read(boardEditorProvider.notifier)
            .toggleCastling(
              whiteKingside: whiteKingside,
              whiteQueenside: whiteQueenside,
              blackKingside: blackKingside,
              blackQueenside: blackQueenside,
            );
      },
      onSelectPiece: (piece) {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).selectPiece(piece);
      },
      onToggleDeleteMode: () {
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).toggleDeleteMode();
      },
      onCopyFen: () => _copyFen(editorState.fullFen),
      onPasteFen: _pasteFen,
      onPastePgn: _pastePgn,
      onOpenLocalFiles: _openLocalFiles,
      onOpenLocalFolder: _openLocalFolder,
    );

    return LocalChessDropZone(
      onChessPathsDropped:
          (paths) => _openLocalChessPaths(
            paths,
            sourceLabel: 'Dropped Board Editor files',
          ),
      child: FTheme(
        data: context.chessColors.forui,
        child: ColoredBox(
          color: context.chessColors.background,
          child:
              isCompactWebLayout(context)
                  ? _CompactEditorLayout(
                    workspace: workspace,
                    inspector: inspector,
                  )
                  : ResizableSplitView(
                    axis: Axis.horizontal,
                    storageKey: 'board_editor.main',
                    children: [
                      SplitChild(
                        minSize: 380,
                        initialWeight: 0.46,
                        label: 'Board',
                        dismissible: false,
                        child: workspace,
                      ),
                      SplitChild(
                        minSize: 280,
                        initialWeight: 0.28,
                        label: 'Inspector',
                        child: inspector,
                      ),
                      SplitChild(
                        minSize: 260,
                        initialWeight: 0.26,
                        label: 'Games',
                        child: _PositionGamesRail(
                          fen: editorState.fullFen,
                          enabled: validationError == null,
                        ),
                      ),
                    ],
                  ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Board workspace
// ─────────────────────────────────────────────────────────────────────────────

/// The full-page editor on a phone (`/analysis?editor=1`), where three panes
/// side by side leave no board to use. The board stays put, so dragging a
/// piece never scrolls the page, and the setup scrolls under it (beside it in
/// landscape). The games of the position are one tap away in the Explorer.
class _CompactEditorLayout extends StatelessWidget {
  const _CompactEditorLayout({
    required this.workspace,
    required this.inspector,
  });

  final Widget workspace;
  final Widget inspector;

  /// The workspace's header above the board.
  static const double _header = 100;

  /// Room the setup keeps under the board.
  static const double _setup = 200;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    key: const ValueKey('board-editor-compact'),
    builder: (context, box) {
      if (box.maxWidth > box.maxHeight) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: workspace),
            VerticalDivider(width: 1, color: context.chessColors.divider),
            Expanded(child: inspector),
          ],
        );
      }
      final height = math.min(
        box.maxWidth + _header,
        math.max(box.maxHeight - _setup, box.maxHeight / 2),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: height, child: workspace),
          const FDivider(),
          Expanded(child: inspector),
        ],
      );
    },
  );
}

class _BoardWorkspace extends StatelessWidget {
  const _BoardWorkspace({
    required this.editorState,
    required this.boardSettings,
    required this.validationError,
    required this.onCopyFen,
    required this.onAnalyze,
    required this.onOpenExplorer,
    required this.onPlayFromHere,
  });

  final BoardEditorState editorState;
  final BoardSettingsNew boardSettings;
  final String? validationError;
  final VoidCallback onCopyFen;
  final VoidCallback onAnalyze;
  final VoidCallback onOpenExplorer;
  final VoidCallback? onPlayFromHere;

  @override
  Widget build(BuildContext context) {
    final sideLabel =
        editorState.sideToMove == Side.white
            ? 'White to move'
            : 'Black to move';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WorkspaceHeader(
          sideLabel: sideLabel,
          isValid: validationError == null,
          onCopyFen: onCopyFen,
          onAnalyze: onAnalyze,
          onOpenExplorer: onOpenExplorer,
          onPlayFromHere: onPlayFromHere,
        ),
        const FDivider(),
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(isCompactWebLayout(context) ? 10 : 20),
            child: Center(
              child: _BoardWithEvalBar(
                editorState: editorState,
                boardSettings: boardSettings,
              ),
            ),
          ),
        ),
        if (validationError != null) ...[
          const FDivider(),
          _InlineIssue(message: validationError!),
        ],
      ],
    );
  }
}

class _WorkspaceHeader extends StatelessWidget {
  const _WorkspaceHeader({
    required this.sideLabel,
    required this.isValid,
    required this.onCopyFen,
    required this.onAnalyze,
    required this.onOpenExplorer,
    required this.onPlayFromHere,
  });

  final String sideLabel;
  final bool isValid;
  final VoidCallback onCopyFen;
  final VoidCallback onAnalyze;
  final VoidCallback onOpenExplorer;
  final VoidCallback? onPlayFromHere;

  @override
  Widget build(BuildContext context) {
    // Rebuilds the header only when the compact breakpoint flips.
    return BucketedLayoutBuilder<bool>(
      bucket: (constraints) => constraints.maxWidth < 560,
      builder: (context, compact) {
        final title = Text(
          'Board Editor',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
          child: Row(
            children: [
              _StatusDot(isValid: isValid),
              const SizedBox(width: 10),
              if (compact) Expanded(child: title) else title,
              if (!compact) ...[
                const SizedBox(width: 12),
                Text(
                  sideLabel,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
              ],
              DesktopPlayFromHereButton(
                onPress: onPlayFromHere,
                label: compact ? 'Play' : 'Play from here',
              ),
              const SizedBox(width: 8),
              _EditorIconButton(
                message: 'Copy FEN',
                icon: Icons.copy_rounded,
                tone: _EditorButtonTone.ghost,
                onPress: onCopyFen,
              ),
              const SizedBox(width: 6),
              if (compact) ...[
                _EditorIconButton(
                  message: 'Open in Explorer',
                  icon: Icons.travel_explore_rounded,
                  tone: _EditorButtonTone.secondary,
                  onPress: onOpenExplorer,
                ),
                const SizedBox(width: 6),
                _EditorIconButton(
                  message: 'Analyze',
                  icon: Icons.play_arrow_rounded,
                  tone: _EditorButtonTone.primary,
                  onPress: onAnalyze,
                ),
              ] else ...[
                _EditorActionButton(
                  icon: Icons.travel_explore_rounded,
                  label: 'Explorer',
                  tone: _EditorButtonTone.secondary,
                  onPress: onOpenExplorer,
                ),
                const SizedBox(width: 8),
                _EditorActionButton(
                  icon: Icons.play_arrow_rounded,
                  label: 'Analyze',
                  tone: _EditorButtonTone.primary,
                  onPress: onAnalyze,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Board + Eval Bar
// ─────────────────────────────────────────────────────────────────────────────

class _BoardWithEvalBar extends ConsumerWidget {
  const _BoardWithEvalBar({
    required this.editorState,
    required this.boardSettings,
    this.showEvalBar = true,
  });

  final BoardEditorState editorState;
  final BoardSettingsNew boardSettings;
  final bool showEvalBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    double? evaluation;
    int? mate;
    bool isEvaluating = false;
    final fen = editorState.fullFen;

    if (showEvalBar && editorState.isEvaluatable) {
      final evalAsync = ref.watch(
        gameCardEvalWithStockfishFallbackProvider(fen),
      );
      evalAsync.when(
        data: (cloud) {
          final pv = cloud.pvs.firstOrNull;
          if (pv != null) {
            final normalized = _normalizePvToWhitePerspective(pv);
            evaluation = normalized.eval;
            if (normalized.isMate && normalized.mate != 0) {
              mate = normalized.mate;
            }
          }
        },
        loading: () => isEvaluating = true,
        error: (_, __) {},
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSize =
            constraints.maxWidth < constraints.maxHeight
                ? constraints.maxWidth
                : constraints.maxHeight;
        final evalBarWidth = showEvalBar ? 24.0 : 0.0;
        final boardSize = maxSize - evalBarWidth;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showEvalBar) ...[
              if (editorState.isEvaluatable)
                SizedBox(
                  width: evalBarWidth,
                  height: boardSize,
                  child: DesktopEvalBar(
                    width: evalBarWidth,
                    height: boardSize,
                    evaluation: evaluation,
                    mate: mate,
                    isEvaluating: isEvaluating,
                    isFlipped: editorState.orientation == Side.black,
                    positionKey: fen,
                  ),
                )
              else
                SizedBox(width: evalBarWidth, height: boardSize),
            ],
            _EditorTapWrapper(
              boardSize: boardSize,
              orientation: editorState.orientation,
              pointerMode: editorState.pointerMode,
              pieces: editorState.pieces,
              onTapSquare: (square) {
                ref.read(boardEditorProvider.notifier).onTapSquare(square);
              },
              onSecondaryTapSquare: (square) {
                ref
                    .read(boardEditorProvider.notifier)
                    .onEditedSquareWithOppositeColor(square);
              },
              child: ChessboardEditor(
                size: boardSize,
                orientation: editorState.orientation,
                pieces: editorState.pieces,
                pointerMode: editorState.pointerMode,
                squareHighlights:
                    editorState.selectedDragSquare != null
                        ? {
                          editorState.selectedDragSquare!: SquareHighlight(
                            details: boardSettings.colorScheme.selected,
                          ),
                        }
                        : const <Square, SquareHighlight>{},
                settings: ChessboardSettings(
                  colorScheme: boardSettings.colorScheme,
                  pieceAssets: boardSettings.pieceAssets,
                  enableCoordinates: true,
                  dragFeedbackScale: 2.0,
                  dragFeedbackOffset: const Offset(0.0, -1.0),
                  enablePickupMagnet: true,
                ),
                onEditedSquare: (square) {
                  ref.read(boardEditorProvider.notifier).onEditedSquare(square);
                },
                onDroppedPiece: (origin, dest, piece) {
                  ref
                      .read(boardEditorProvider.notifier)
                      .onDroppedPiece(origin, dest, piece);
                },
                onDiscardedPiece: (square) {
                  ref
                      .read(boardEditorProvider.notifier)
                      .onDiscardedPiece(square);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EditorTapWrapper extends StatefulWidget {
  const _EditorTapWrapper({
    required this.boardSize,
    required this.orientation,
    required this.pointerMode,
    required this.pieces,
    required this.onTapSquare,
    required this.onSecondaryTapSquare,
    required this.child,
  });

  final double boardSize;
  final Side orientation;
  final EditorPointerMode pointerMode;
  final Pieces pieces;
  final void Function(Square square) onTapSquare;
  final void Function(Square square) onSecondaryTapSquare;
  final Widget child;

  @override
  State<_EditorTapWrapper> createState() => _EditorTapWrapperState();
}

class _EditorTapWrapperState extends State<_EditorTapWrapper> {
  Offset? _pointerDownPos;
  Offset? _secondaryPointerDownPos;

  Square? _offsetToSquare(Offset offset) {
    final squareSize = widget.boardSize / 8;
    final x = (offset.dx / squareSize).floor();
    final y = (offset.dy / squareSize).floor();
    final orientX = widget.orientation == Side.black ? 7 - x : x;
    final orientY = widget.orientation == Side.black ? y : 7 - y;
    if (orientX >= 0 && orientX <= 7 && orientY >= 0 && orientY <= 7) {
      return Square.fromCoords(File(orientX), Rank(orientY));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return DesktopBoardHoverAffordance(
      size: widget.boardSize,
      pieces: widget.pieces,
      orientation: widget.orientation,
      enabled: widget.pointerMode == EditorPointerMode.drag,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.buttons == kPrimaryButton &&
              widget.pointerMode == EditorPointerMode.drag) {
            _pointerDownPos = event.localPosition;
          } else if (event.buttons == kSecondaryButton &&
              widget.pointerMode == EditorPointerMode.edit) {
            _secondaryPointerDownPos = event.localPosition;
          }
        },
        onPointerUp: (event) {
          final primaryDownPos = _pointerDownPos;
          final secondaryDownPos = _secondaryPointerDownPos;
          _pointerDownPos = null;
          _secondaryPointerDownPos = null;
          final downPos = primaryDownPos ?? secondaryDownPos;
          if (downPos == null) return;
          if (primaryDownPos != null &&
              widget.pointerMode != EditorPointerMode.drag) {
            return;
          }
          if (secondaryDownPos != null &&
              widget.pointerMode != EditorPointerMode.edit) {
            return;
          }
          final delta = (event.localPosition - downPos).distance;
          if (delta > widget.boardSize / 8 * 0.5) return;
          final square = _offsetToSquare(event.localPosition);
          if (square == null) return;
          if (secondaryDownPos != null) {
            widget.onSecondaryTapSquare(square);
          } else {
            widget.onTapSquare(square);
          }
        },
        onPointerCancel: (_) {
          _pointerDownPos = null;
          _secondaryPointerDownPos = null;
        },
        child: widget.child,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Inspector + position games rail
// ─────────────────────────────────────────────────────────────────────────────

class _PositionSetupModalInspector extends StatelessWidget {
  const _PositionSetupModalInspector({
    required this.editorState,
    required this.onLastPawnMove,
    required this.onMoveNumber,
    required this.onSideToMove,
    required this.onToggleCastling,
    required this.onCopyFen,
    required this.onPasteFen,
    this.scrollable = true,
  });

  final BoardEditorState editorState;

  /// False when the caller already scrolls the fields (the phone layout).
  final bool scrollable;
  final ValueChanged<String> onLastPawnMove;
  final ValueChanged<int> onMoveNumber;
  final void Function(Side side) onSideToMove;
  final void Function({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  })
  onToggleCastling;
  final VoidCallback onCopyFen;
  final VoidCallback onPasteFen;

  @override
  Widget build(BuildContext context) {
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CompactInspectorSection(
          title: 'Castling',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const _SideGlyph(side: Side.white),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _CastlingSymbolButton(
                      side: 'White',
                      label: 'O-O',
                      value: editorState.whiteKingsideCastle,
                      available: editorState.canCastle(
                        Side.white,
                        kingside: true,
                      ),
                      onChanged: (v) => onToggleCastling(whiteKingside: v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CastlingSymbolButton(
                      side: 'White',
                      label: 'O-O-O',
                      value: editorState.whiteQueensideCastle,
                      available: editorState.canCastle(
                        Side.white,
                        kingside: false,
                      ),
                      onChanged: (v) => onToggleCastling(whiteQueenside: v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const _SideGlyph(side: Side.black),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _CastlingSymbolButton(
                      side: 'Black',
                      label: 'O-O',
                      value: editorState.blackKingsideCastle,
                      available: editorState.canCastle(
                        Side.black,
                        kingside: true,
                      ),
                      onChanged: (v) => onToggleCastling(blackKingside: v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CastlingSymbolButton(
                      side: 'Black',
                      label: 'O-O-O',
                      value: editorState.blackQueensideCastle,
                      available: editorState.canCastle(
                        Side.black,
                        kingside: false,
                      ),
                      onChanged: (v) => onToggleCastling(blackQueenside: v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _CompactInspectorSection(
          title: 'Side to move',
          child: _SideToMoveToggle(
            sideToMove: editorState.sideToMove,
            onChanged: onSideToMove,
          ),
        ),
        const SizedBox(height: 8),
        _CompactInspectorSection(
          title: 'En passant',
          child: _PositionMetadataFields(
            editorState: editorState,
            onLastPawnMove: onLastPawnMove,
            onMoveNumber: onMoveNumber,
            showMoveNumber: false,
          ),
        ),
        const SizedBox(height: 8),
        _CompactInspectorSection(
          title: 'FEN',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FenBlock(fen: editorState.fullFen, onCopyFen: onCopyFen),
              const SizedBox(height: 7),
              _EditorActionButton(
                icon: Icons.content_paste_go_rounded,
                label: 'Paste FEN',
                tone: _EditorButtonTone.secondary,
                fillWidth: true,
                onPress: onPasteFen,
              ),
            ],
          ),
        ),
      ],
    );
    return ColoredBox(
      color: context.chessColors.panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child:
            scrollable
                ? DesktopScrollHost(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: fields,
                  ),
                )
                : fields,
      ),
    );
  }
}

class _CompactInspectorSection extends StatelessWidget {
  const _CompactInspectorSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.chessColors.divider.withValues(alpha: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title.toUpperCase(),
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.55,
              ),
            ),
            const SizedBox(height: 6),
            child,
          ],
        ),
      ),
    );
  }
}

class _SideGlyph extends StatelessWidget {
  const _SideGlyph({required this.side});

  final Side side;

  @override
  Widget build(BuildContext context) {
    final isWhite = side == Side.white;
    return Semantics(
      label: isWhite ? 'White' : 'Black',
      child: SizedBox(
        width: 24,
        height: 30,
        child: Center(
          child: Container(
            width: 17,
            height: 17,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isWhite ? kWhiteColor : kBackgroundColor,
              border: Border.all(
                color:
                    isWhite
                        ? context.chessColors.panel.withValues(alpha: 0.65)
                        : context.chessColors.foreground.withValues(
                          alpha: 0.36,
                        ),
                width: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CastlingSymbolButton extends StatelessWidget {
  const _CastlingSymbolButton({
    required this.side,
    required this.label,
    required this.value,
    required this.available,
    required this.onChanged,
  });

  final String side;
  final String label;
  final bool value;

  /// Whether king and rook stand on their castling squares. A right that is
  /// already on (a loaded Chess960 position) can still be turned off.
  final bool available;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = available || value;
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: value,
      label: '$side castling $label',
      child: PressableScale(
        enabled: enabled,
        pressedScale: 0.97,
        hoveredScale: 1.01,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => onChanged(!value) : null,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              opacity: enabled ? 1 : 0.4,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color:
                      value
                          ? context.chessColors.accent.withValues(alpha: 0.15)
                          : context.chessColors.background.withValues(
                            alpha: 0.45,
                          ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        value
                            ? context.chessColors.accent.withValues(alpha: 0.72)
                            : context.chessColors.divider,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Label fades on the fill's clock instead of snapping.
                    TweenAnimationBuilder<Color?>(
                      tween: ColorTween(
                        end:
                            value
                                ? context.chessColors.accent
                                : context.chessColors.secondary,
                      ),
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOutCubic,
                      builder:
                          (context, color, _) => Text(
                            label,
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              height: 1,
                            ),
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorInspector extends StatelessWidget {
  const _EditorInspector({
    required this.editorState,
    required this.boardSettings,
    required this.validationError,
    required this.onReset,
    required this.onClear,
    required this.onLastPawnMove,
    required this.onMoveNumber,
    required this.onSideToMove,
    required this.onToggleCastling,
    required this.onSelectPiece,
    required this.onToggleDeleteMode,
    required this.onCopyFen,
    required this.onPasteFen,
    required this.onPastePgn,
    required this.onOpenLocalFiles,
    required this.onOpenLocalFolder,
  });

  final BoardEditorState editorState;
  final BoardSettingsNew boardSettings;
  final String? validationError;
  final VoidCallback onReset;
  final VoidCallback onClear;
  final ValueChanged<String> onLastPawnMove;
  final ValueChanged<int> onMoveNumber;
  final void Function(Side) onSideToMove;
  final void Function({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  })
  onToggleCastling;
  final void Function(Piece?) onSelectPiece;
  final VoidCallback onToggleDeleteMode;
  final VoidCallback onCopyFen;
  final VoidCallback onPasteFen;
  final VoidCallback onPastePgn;
  final VoidCallback onOpenLocalFiles;
  final VoidCallback onOpenLocalFolder;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.chessColors.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RailHeader(
            icon: Icons.tune_rounded,
            title: 'Setup',
            trailing:
                validationError == null
                    ? _HeaderBadge(
                      label: 'Ready',
                      accent: context.chessColors.accent,
                    )
                    : _HeaderBadge(
                      label: 'Check',
                      accent: context.chessColors.error,
                    ),
          ),
          const FDivider(),
          Expanded(
            child: DesktopScrollHost(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _InspectorSection(
                      title: 'Position',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _ToolbarButton(
                                  icon: Icons.refresh_rounded,
                                  label: 'Reset',
                                  onPress: onReset,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _ToolbarButton(
                                  icon: Icons.delete_sweep_outlined,
                                  label: 'Clear',
                                  tone: _EditorButtonTone.danger,
                                  onPress: onClear,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _SideToMoveToggle(
                            sideToMove: editorState.sideToMove,
                            onChanged: onSideToMove,
                          ),
                          const SizedBox(height: 12),
                          _PositionMetadataFields(
                            editorState: editorState,
                            onLastPawnMove: onLastPawnMove,
                            onMoveNumber: onMoveNumber,
                          ),
                        ],
                      ),
                    ),
                    const FDivider(),
                    _InspectorSection(
                      title: 'Castling',
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _CastlingSwitch(
                                  side: 'White',
                                  flank: 'Kingside',
                                  badge: 'K',
                                  notation: 'O-O',
                                  value: editorState.whiteKingsideCastle,
                                  available: editorState.canCastle(
                                    Side.white,
                                    kingside: true,
                                  ),
                                  onChanged:
                                      (v) => onToggleCastling(whiteKingside: v),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _CastlingSwitch(
                                  side: 'White',
                                  flank: 'Queenside',
                                  badge: 'Q',
                                  notation: 'O-O-O',
                                  value: editorState.whiteQueensideCastle,
                                  available: editorState.canCastle(
                                    Side.white,
                                    kingside: false,
                                  ),
                                  onChanged:
                                      (v) =>
                                          onToggleCastling(whiteQueenside: v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _CastlingSwitch(
                                  side: 'Black',
                                  flank: 'Kingside',
                                  badge: 'K',
                                  notation: 'O-O',
                                  value: editorState.blackKingsideCastle,
                                  available: editorState.canCastle(
                                    Side.black,
                                    kingside: true,
                                  ),
                                  onChanged:
                                      (v) => onToggleCastling(blackKingside: v),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _CastlingSwitch(
                                  side: 'Black',
                                  flank: 'Queenside',
                                  badge: 'Q',
                                  notation: 'O-O-O',
                                  value: editorState.blackQueensideCastle,
                                  available: editorState.canCastle(
                                    Side.black,
                                    kingside: false,
                                  ),
                                  onChanged:
                                      (v) =>
                                          onToggleCastling(blackQueenside: v),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const FDivider(),
                    _InspectorSection(
                      title: 'Pieces',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _PieceRow(
                            color: Side.white,
                            pieceAssets: boardSettings.pieceAssets,
                            selectedPiece: editorState.selectedPiece,
                            isDeleteMode: editorState.isDeleteMode,
                            onSelectPiece: onSelectPiece,
                          ),
                          const SizedBox(height: 8),
                          _PieceRow(
                            color: Side.black,
                            pieceAssets: boardSettings.pieceAssets,
                            selectedPiece: editorState.selectedPiece,
                            isDeleteMode: editorState.isDeleteMode,
                            onSelectPiece: onSelectPiece,
                          ),
                          const SizedBox(height: 12),
                          _EditorActionButton(
                            icon: Icons.delete_outline_rounded,
                            label:
                                editorState.isDeleteMode
                                    ? 'Done deleting'
                                    : 'Delete mode',
                            tone: _EditorButtonTone.danger,
                            selected: editorState.isDeleteMode,
                            fillWidth: true,
                            onPress: onToggleDeleteMode,
                          ),
                        ],
                      ),
                    ),
                    const FDivider(),
                    _InspectorSection(
                      title: 'FEN',
                      child: _FenBlock(
                        fen: editorState.fullFen,
                        onCopyFen: onCopyFen,
                      ),
                    ),
                    const FDivider(),
                    _InspectorSection(
                      title: 'Import',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _EditorActionButton(
                                  icon: Icons.content_paste_go_rounded,
                                  label: 'Paste FEN',
                                  tone: _EditorButtonTone.secondary,
                                  fillWidth: true,
                                  onPress: onPasteFen,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _EditorActionButton(
                                  icon: Icons.upload_file_rounded,
                                  label: 'Paste PGN',
                                  tone: _EditorButtonTone.secondary,
                                  fillWidth: true,
                                  onPress: onPastePgn,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _EditorActionButton(
                                  icon: Icons.file_open_outlined,
                                  label: 'Open files',
                                  tone: _EditorButtonTone.secondary,
                                  fillWidth: true,
                                  onPress: onOpenLocalFiles,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _EditorActionButton(
                                  icon: Icons.folder_open_outlined,
                                  label: 'Open folder',
                                  tone: _EditorButtonTone.secondary,
                                  fillWidth: true,
                                  onPress: onOpenLocalFolder,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PositionGamesRail extends StatelessWidget {
  const _PositionGamesRail({required this.fen, required this.enabled});

  final String fen;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.chessColors.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RailHeader(
            icon: Icons.table_rows_rounded,
            title: 'Position games',
            trailing: _HeaderBadge(
              label: 'FEN',
              accent: context.chessColors.accent,
            ),
          ),
          const FDivider(),
          Expanded(
            child:
                enabled
                    ? DesktopPositionGamesTable(fen: fen, exactFenSearch: true)
                    : const _RailEmptyState(
                      icon: Icons.rule_rounded,
                      title: 'Position not searchable',
                      message: 'Add both kings and resolve the illegal setup.',
                    ),
          ),
        ],
      ),
    );
  }
}

class _RailHeader extends StatelessWidget {
  const _RailHeader({required this.icon, required this.title, this.trailing});

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
      child: Row(
        children: [
          Icon(icon, size: 14, color: context.chessColors.accent),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _InspectorSection extends StatelessWidget {
  const _InspectorSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: context.chessColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.65,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.onPress,
    this.tone = _EditorButtonTone.secondary,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;
  final _EditorButtonTone tone;

  @override
  Widget build(BuildContext context) {
    return _EditorActionButton(
      icon: icon,
      label: label,
      tone: tone,
      fillWidth: true,
      onPress: onPress,
    );
  }
}

class _SideToMoveToggle extends StatelessWidget {
  const _SideToMoveToggle({required this.sideToMove, required this.onChanged});

  final Side sideToMove;
  final void Function(Side) onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _EditorActionButton(
            icon: Icons.circle_outlined,
            label: 'W',
            selected: sideToMove == Side.white,
            fillWidth: true,
            onPress: () => onChanged(Side.white),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _EditorActionButton(
            icon: Icons.circle,
            label: 'B',
            selected: sideToMove == Side.black,
            fillWidth: true,
            onPress: () => onChanged(Side.black),
          ),
        ),
      ],
    );
  }
}

class _PositionMetadataFields extends StatefulWidget {
  const _PositionMetadataFields({
    required this.editorState,
    required this.onLastPawnMove,
    required this.onMoveNumber,
    this.showMoveNumber = true,
  });

  final BoardEditorState editorState;
  final ValueChanged<String> onLastPawnMove;
  final ValueChanged<int> onMoveNumber;
  final bool showMoveNumber;

  @override
  State<_PositionMetadataFields> createState() =>
      _PositionMetadataFieldsState();
}

class _PositionMetadataFieldsState extends State<_PositionMetadataFields> {
  late final TextEditingController _lastPawnMoveController;
  late final TextEditingController _moveNumberController;
  String? _lastPawnMoveError;

  @override
  void initState() {
    super.initState();
    _lastPawnMoveController = TextEditingController(
      text: _lastPawnMoveText(widget.editorState),
    );
    _moveNumberController = TextEditingController(
      text: widget.editorState.fullmoves.toString(),
    );
  }

  @override
  void didUpdateWidget(covariant _PositionMetadataFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editorState.epSquare != widget.editorState.epSquare ||
        oldWidget.editorState.sideToMove != widget.editorState.sideToMove) {
      final nextLastPawnMove = _lastPawnMoveText(widget.editorState);
      if (nextLastPawnMove != _lastPawnMoveController.text) {
        _lastPawnMoveController.text = nextLastPawnMove;
      }
    }
    if (oldWidget.editorState.fullmoves != widget.editorState.fullmoves) {
      final nextMoveNumber = widget.editorState.fullmoves.toString();
      if (nextMoveNumber != _moveNumberController.text) {
        _moveNumberController.text = nextMoveNumber;
      }
    }
  }

  @override
  void dispose() {
    _lastPawnMoveController.dispose();
    _moveNumberController.dispose();
    super.dispose();
  }

  String _lastPawnMoveText(BoardEditorState state) {
    final ep = state.epSquare;
    if (ep == null) return '';
    final name = ep.name;
    if (name.length != 2) return '';
    final rank = int.tryParse(name[1]);
    final destinationRank = switch (rank) {
      3 => 4,
      6 => 5,
      _ => null,
    };
    if (destinationRank == null) return '';
    return '${name[0]}$destinationRank';
  }

  String? _validateLastPawnMove(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return null;
    if (!RegExp(r'^[a-h][1-8]$').hasMatch(trimmed) &&
        !RegExp(r'^[a-h][a-h]$').hasMatch(trimmed)) {
      return 'Use en passant shorthand like ed, or a pawn square like e5.';
    }
    final lastMover =
        widget.editorState.sideToMove == Side.white ? Side.black : Side.white;
    if (RegExp(r'^[a-h][a-h]$').hasMatch(trimmed)) {
      final fromFile = trimmed.codeUnitAt(0);
      final capturedFile = trimmed.codeUnitAt(1);
      if ((fromFile - capturedFile).abs() != 1) {
        return 'Use adjacent files, e.g. ed.';
      }
      return null;
    }
    final rank = int.parse(trimmed[1]);
    final valid =
        (lastMover == Side.white && rank == 4) ||
        (lastMover == Side.black && rank == 5);
    if (!valid) {
      return widget.editorState.sideToMove == Side.white
          ? 'Black last pawn move must end on rank 5, e.g. e5.'
          : 'White last pawn move must end on rank 4, e.g. e4.';
    }
    return null;
  }

  void _submitLastPawnMove(String raw) {
    final error = _validateLastPawnMove(raw);
    setState(() => _lastPawnMoveError = error);
    if (error == null) widget.onLastPawnMove(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FTextField(
                controller: _lastPawnMoveController,
                label: const Text('Last pawn move'),
                hint: 'e.g. e5',
                onChange: (raw) {
                  final error = _validateLastPawnMove(raw);
                  setState(() => _lastPawnMoveError = error);
                  if (error == null) widget.onLastPawnMove(raw);
                },
                onSubmit: _submitLastPawnMove,
              ),
            ),
            if (widget.showMoveNumber) ...[
              const SizedBox(width: 10),
              SizedBox(
                width: 96,
                child: FTextField(
                  controller: _moveNumberController,
                  label: const Text('Move no.'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChange: (raw) {
                    final n = int.tryParse(raw);
                    if (n != null && n > 0) widget.onMoveNumber(n);
                  },
                  onSubmit: (raw) {
                    final n = int.tryParse(raw);
                    if (n != null && n > 0) widget.onMoveNumber(n);
                  },
                ),
              ),
            ],
          ],
        ),
        if (_lastPawnMoveError != null) ...[
          const SizedBox(height: 6),
          Text(
            _lastPawnMoveError!,
            style: TextStyle(
              color: context.chessColors.error,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _CastlingSwitch extends StatelessWidget {
  const _CastlingSwitch({
    required this.side,
    required this.flank,
    required this.badge,
    required this.notation,
    required this.value,
    required this.available,
    required this.onChanged,
  });

  final String side;
  final String flank;
  final String badge;
  final String notation;
  final bool value;

  /// Whether king and rook stand on their castling squares. A right that is
  /// already on (a loaded Chess960 position) can still be turned off.
  final bool available;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = available || value;
    final accent =
        value ? context.chessColors.accent : context.chessColors.muted;
    final sideIsWhite = side == 'White';
    final badgeFg = sideIsWhite ? kBackgroundColor : kWhiteColor;
    final badgeBg = sideIsWhite ? kWhiteColor : kBlack2Color;

    return Semantics(
      button: true,
      enabled: enabled,
      toggled: value,
      label: '$side $flank castling $notation',
      child: PressableScale(
        enabled: enabled,
        pressedScale: 0.96,
        hoveredScale: 1.01,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => onChanged(!value) : null,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              opacity: enabled ? 1 : 0.4,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                height: 44,
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                decoration: BoxDecoration(
                  color:
                      value
                          ? context.chessColors.accent.withValues(alpha: 0.12)
                          : context.chessColors.hover.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        value
                            ? context.chessColors.accent.withValues(alpha: 0.62)
                            : context.chessColors.divider,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color:
                              sideIsWhite
                                  ? context.chessColors.foreground.withValues(
                                    alpha: 0.2,
                                  )
                                  : context.chessColors.foreground.withValues(
                                    alpha: 0.12,
                                  ),
                        ),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: badgeFg,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          height: 1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Both lines fade on the card's 120 ms clock
                          // instead of snapping while the fill eases.
                          TweenAnimationBuilder<Color?>(
                            tween: ColorTween(
                              end:
                                  value
                                      ? context.chessColors.foreground
                                      : context.chessColors.secondary,
                            ),
                            duration: const Duration(milliseconds: 120),
                            curve: Curves.easeOutCubic,
                            builder:
                                (context, color, _) => Text(
                                  side,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    height: 1,
                                  ),
                                ),
                          ),
                          const SizedBox(height: 4),
                          TweenAnimationBuilder<Color?>(
                            tween: ColorTween(
                              end:
                                  value
                                      ? context.chessColors.foreground
                                          .withValues(alpha: 0.78)
                                      : context.chessColors.muted,
                            ),
                            duration: const Duration(milliseconds: 120),
                            curve: Curves.easeOutCubic,
                            builder:
                                (context, color, _) => Text(
                                  flank,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    height: 1,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOutCubic,
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            value
                                ? accent
                                : context.chessColors.background.withValues(
                                  alpha: 0.7,
                                ),
                        border: Border.all(
                          color:
                              value
                                  ? context.chessColors.accent.withValues(
                                    alpha: 0.9,
                                  )
                                  : context.chessColors.muted.withValues(
                                    alpha: 0.38,
                                  ),
                        ),
                      ),
                      child:
                          value
                              ? Icon(
                                Icons.check_rounded,
                                size: 12,
                                color: context.chessColors.background,
                              )
                              : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FenBlock extends StatelessWidget {
  const _FenBlock({required this.fen, required this.onCopyFen});

  final String fen;
  final VoidCallback onCopyFen;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SelectableText(
                fen,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                  fontFamily: 'monospace',
                  height: 1.35,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _EditorIconButton(
              message: 'Copy FEN',
              icon: Icons.copy_rounded,
              tone: _EditorButtonTone.ghost,
              dense: true,
              onPress: onCopyFen,
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineIssue extends StatelessWidget {
  const _InlineIssue({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 15,
            color: context.chessColors.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailEmptyState extends StatelessWidget {
  const _RailEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24, color: context.chessColors.muted),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.chessColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: accent,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.55,
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.isValid});

  final bool isValid;

  @override
  Widget build(BuildContext context) {
    final color =
        isValid ? context.chessColors.accent : context.chessColors.error;
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.34),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

enum _EditorButtonTone { primary, secondary, ghost, danger }

class _EditorActionButton extends StatelessWidget {
  const _EditorActionButton({
    required this.icon,
    required this.label,
    required this.onPress,
    this.tone = _EditorButtonTone.secondary,
    this.selected = false,
    this.fillWidth = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPress;
  final _EditorButtonTone tone;
  final bool selected;
  final bool fillWidth;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      enabled: onPress != null,
      pressedScale: 0.96,
      hoveredScale: tone == _EditorButtonTone.primary ? 1.014 : 1.01,
      child: _EditorHoverSpring(
        builder:
            (context, hover, onHoverChange) => FButton(
              style: _editorButtonStyle(
                context,
                tone: tone,
                selected: selected,
                hover: hover,
              ),
              onPress: onPress,
              onHoverChange: onHoverChange,
              mainAxisSize: fillWidth ? MainAxisSize.max : MainAxisSize.min,
              prefix: Icon(icon),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
      ),
    );
  }
}

class _EditorIconButton extends StatelessWidget {
  const _EditorIconButton({
    required this.message,
    required this.icon,
    required this.onPress,
    this.tone = _EditorButtonTone.secondary,
    this.dense = false,
  });

  final String message;
  final IconData icon;
  final VoidCallback? onPress;
  final _EditorButtonTone tone;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: message,
      child: PressableScale(
        enabled: onPress != null,
        pressedScale: 0.96,
        hoveredScale: 1.018,
        child: _EditorHoverSpring(
          builder:
              (context, hover, onHoverChange) => FButton.icon(
                style: _editorIconButtonStyle(
                  context,
                  tone: tone,
                  selected: false,
                  dense: dense,
                  hover: hover,
                ),
                onPress: onPress,
                onHoverChange: onHoverChange,
                child: Icon(icon),
              ),
        ),
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _editorButtonStyle(
  BuildContext context, {
  required _EditorButtonTone tone,
  required bool selected,
  required double hover,
}) {
  final base = switch (tone) {
    _EditorButtonTone.primary => FButtonStyle.primary,
    _EditorButtonTone.secondary => FButtonStyle.outline,
    _EditorButtonTone.ghost => FButtonStyle.ghost,
    _EditorButtonTone.danger => FButtonStyle.outline,
  };

  return base(
    (style) => style.copyWith(
      decoration: _hoverBlendDecoration(
        _editorButtonDecoration(context, tone: tone, selected: selected),
        hover,
      ),
      tappableStyle: _noTappableBounce,
      contentStyle:
          (content) => content.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            spacing: 7,
            textStyle: _hoverBlend(
              _editorButtonTextStyle(context, tone: tone, selected: selected),
              hover,
              (a, b, t) => TextStyle.lerp(a, b, t)!,
            ),
            iconStyle: _hoverBlend(
              _editorButtonIconStyle(context, tone: tone, selected: selected),
              hover,
              IconThemeData.lerp,
            ),
          ),
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle style) _editorIconButtonStyle(
  BuildContext context, {
  required _EditorButtonTone tone,
  required bool selected,
  required bool dense,
  required double hover,
}) {
  final base = switch (tone) {
    _EditorButtonTone.primary => FButtonStyle.primary,
    _EditorButtonTone.secondary => FButtonStyle.outline,
    _EditorButtonTone.ghost => FButtonStyle.ghost,
    _EditorButtonTone.danger => FButtonStyle.outline,
  };

  return base(
    (style) => style.copyWith(
      decoration: _hoverBlendDecoration(
        _editorButtonDecoration(context, tone: tone, selected: selected),
        hover,
      ),
      tappableStyle: _noTappableBounce,
      iconContentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.all(dense ? 7 : 9),
            iconStyle: _hoverBlend(
              _editorButtonIconStyle(context, tone: tone, selected: selected),
              hover,
              IconThemeData.lerp,
            ),
          ),
    ),
  );
}

FWidgetStateMap<BoxDecoration> _editorButtonDecoration(
  BuildContext context, {
  required _EditorButtonTone tone,
  required bool selected,
}) {
  final primary = tone == _EditorButtonTone.primary;
  final danger = tone == _EditorButtonTone.danger;
  final ghost = tone == _EditorButtonTone.ghost;
  final accent =
      danger ? context.chessColors.error : context.chessColors.accent;
  final active = selected || primary;

  return FWidgetStateMap({
    WidgetState.disabled: BoxDecoration(
      color:
          active
              ? accent.withValues(alpha: 0.22)
              : context.chessColors.panel.withValues(alpha: 0.40),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color:
            active
                ? accent.withValues(alpha: 0.18)
                : context.chessColors.divider.withValues(alpha: 0.50),
      ),
    ),
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color:
          primary
              ? context.chessColors.accentHover
              : danger
              ? context.chessColors.error.withValues(
                alpha: selected ? 0.24 : 0.18,
              )
              : ghost
              ? context.chessColors.hover.withValues(alpha: 0.74)
              : (selected
                  ? context.chessColors.accent.withValues(alpha: 0.18)
                  : context.chessColors.hover),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color:
            primary
                ? context.chessColors.highlight.withValues(alpha: 0.60)
                : danger
                ? context.chessColors.error.withValues(alpha: 0.58)
                : (selected
                    ? context.chessColors.accent.withValues(alpha: 0.48)
                    : context.chessColors.foreground.withValues(
                      alpha: ghost ? 0.10 : 0.16,
                    )),
      ),
      boxShadow: [
        BoxShadow(
          color:
              primary
                  ? context.chessColors.accent.withValues(alpha: 0.20)
                  : danger
                  ? context.chessColors.error.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: ghost ? 0.10 : 0.24),
          blurRadius: primary ? 18 : 14,
          offset: const Offset(0, 5),
        ),
      ],
    ),
    WidgetState.any: BoxDecoration(
      color:
          primary
              ? context.chessColors.accent
              : danger
              ? context.chessColors.error.withValues(
                alpha: selected ? 0.18 : 0.09,
              )
              : selected
              ? context.chessColors.accent.withValues(alpha: 0.13)
              : ghost
              ? Colors.transparent
              : context.chessColors.hover.withValues(alpha: 0.58),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color:
            primary
                ? context.chessColors.accent.withValues(alpha: 0.62)
                : danger
                ? context.chessColors.error.withValues(
                  alpha: selected ? 0.50 : 0.26,
                )
                : selected
                ? context.chessColors.accent.withValues(alpha: 0.38)
                : ghost
                ? context.chessColors.foreground.withValues(alpha: 0.06)
                : context.chessColors.divider.withValues(alpha: 0.88),
      ),
      boxShadow: [
        BoxShadow(
          color:
              primary
                  ? context.chessColors.accent.withValues(alpha: 0.11)
                  : Colors.black.withValues(alpha: ghost ? 0 : 0.12),
          blurRadius: primary ? 12 : 9,
          offset: const Offset(0, 3),
        ),
      ],
    ),
  });
}

FWidgetStateMap<TextStyle> _editorButtonTextStyle(
  BuildContext context, {
  required _EditorButtonTone tone,
  required bool selected,
}) {
  final primary = tone == _EditorButtonTone.primary;
  final danger = tone == _EditorButtonTone.danger;
  final ghost = tone == _EditorButtonTone.ghost;

  return FWidgetStateMap({
    WidgetState.disabled: TextStyle(
      color:
          primary
              ? context.chessColors.background.withValues(alpha: 0.48)
              : context.chessColors.foreground.withValues(alpha: 0.34),
      fontSize: 12,
      fontWeight: FontWeight.w800,
      height: 1,
      letterSpacing: 0,
    ),
    // Same weight as rest: a hover-only bolder label would widen the button
    // and shove its neighbours by a pixel or two on every hover.
    WidgetState.hovered | WidgetState.pressed: TextStyle(
      color:
          primary
              ? context.chessColors.background
              : context.chessColors.foreground,
      fontSize: 12,
      fontWeight: selected || primary ? FontWeight.w800 : FontWeight.w700,
      height: 1,
      letterSpacing: 0,
    ),
    WidgetState.any: TextStyle(
      color:
          primary
              ? context.chessColors.background
              : danger
              ? (selected
                  ? context.chessColors.foreground
                  : context.chessColors.secondary)
              : selected
              ? context.chessColors.accent
              : (ghost
                  ? context.chessColors.secondary
                  : context.chessColors.foreground),
      fontSize: 12,
      fontWeight: selected || primary ? FontWeight.w800 : FontWeight.w700,
      height: 1,
      letterSpacing: 0,
    ),
  });
}

FWidgetStateMap<IconThemeData> _editorButtonIconStyle(
  BuildContext context, {
  required _EditorButtonTone tone,
  required bool selected,
}) {
  final primary = tone == _EditorButtonTone.primary;
  final danger = tone == _EditorButtonTone.danger;

  return FWidgetStateMap({
    WidgetState.disabled: IconThemeData(
      color:
          primary
              ? context.chessColors.background.withValues(alpha: 0.48)
              : context.chessColors.foreground.withValues(alpha: 0.34),
      size: 15,
    ),
    WidgetState.hovered | WidgetState.pressed: IconThemeData(
      color:
          primary
              ? context.chessColors.background
              : danger
              ? context.chessColors.error
              : context.chessColors.accent,
      size: 15,
    ),
    WidgetState.any: IconThemeData(
      color:
          primary
              ? context.chessColors.background
              : danger
              ? context.chessColors.error
              : selected
              ? context.chessColors.accent
              : context.chessColors.muted,
      size: 15,
    ),
  });
}

FBaseButtonStyle Function(FButtonStyle style) _pieceButtonStyle(
  BuildContext context, {
  required bool selected,
  required double hover,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _hoverBlendDecoration(
        _editorButtonDecoration(
          context,
          tone: _EditorButtonTone.ghost,
          selected: selected,
        ),
        hover,
      ),
      tappableStyle: _noTappableBounce,
      contentStyle:
          (content) => content.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            spacing: 0,
          ),
    ),
  );
}

/// PressableScale's filtered spring is the editor buttons' only press motion:
/// forui's own unfiltered 0.97 tap bounce would stack on it and re-shape the
/// label glyphs every frame.
FTappableStyle _noTappableBounce(FTappableStyle tappable) =>
    tappable.copyWith(motion: (_) => FTappableMotion.none);

/// Tracks pointer hover for a forui button (via its `onHoverChange`) and
/// feeds a 0..1 [DesktopMotion.hover] spring to [builder], so the button's
/// fill, edge, shadow and label colour ease in step with the surrounding
/// [PressableScale] instead of forui swapping them in one frame.
class _EditorHoverSpring extends StatefulWidget {
  const _EditorHoverSpring({required this.builder});

  final Widget Function(
    BuildContext context,
    double hover,
    ValueChanged<bool> onHoverChange,
  )
  builder;

  @override
  State<_EditorHoverSpring> createState() => _EditorHoverSpringState();
}

class _EditorHoverSpringState extends State<_EditorHoverSpring>
    with DeferredPointerStateMixin<_EditorHoverSpring> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered == hovered) return;
    setStateAfterPointerEvent(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    return SingleMotionBuilder(
      value: _hovered ? 1.0 : 0.0,
      motion: DesktopMotion.hover,
      builder:
          (context, hover, _) =>
              widget.builder(context, hover.clamp(0.0, 1.0), _setHovered),
    );
  }
}

/// Re-keys an editor state map so the resting/hovered pair is blended by
/// [hover] (the [_EditorHoverSpring] value) instead of switched by forui.
/// Disabled and pressed keep their own entries; a keyboard press with no
/// pointer hover still shows the full hovered look.
FWidgetStateMap<T> _hoverBlend<T>(
  FWidgetStateMap<T> map,
  double hover,
  T? Function(T? a, T? b, double t) lerp,
) {
  final rest = map.resolve(const {});
  final hovered = map.resolve(const {WidgetState.hovered});
  return FWidgetStateMap<T>({
    WidgetState.disabled: map.resolve(const {WidgetState.disabled}),
    WidgetState.pressed: map.resolve(const {WidgetState.pressed}),
    WidgetState.any: lerp(rest, hovered, hover) ?? rest,
  });
}

FWidgetStateMap<BoxDecoration> _hoverBlendDecoration(
  FWidgetStateMap<BoxDecoration> map,
  double hover,
) => _hoverBlend(map, hover, (a, b, t) => BoxDecoration.lerp(a, b, t));

// ─────────────────────────────────────────────────────────────────────────────
// Piece Palette
// ─────────────────────────────────────────────────────────────────────────────

class _PositionSetupPieceRail extends StatelessWidget {
  const _PositionSetupPieceRail({
    required this.boardSettings,
    required this.selectedPiece,
    required this.isDeleteMode,
    required this.onSelectPiece,
    required this.onToggleDeleteMode,
    this.horizontal = false,
  });

  final BoardSettingsNew boardSettings;
  final Piece? selectedPiece;
  final bool isDeleteMode;
  final ValueChanged<Piece?> onSelectPiece;
  final VoidCallback onToggleDeleteMode;

  /// One sideways-scrolling row under the board (the phone layout) instead
  /// of the column beside it.
  final bool horizontal;

  static const _roles = [
    Role.pawn,
    Role.knight,
    Role.bishop,
    Role.rook,
    Role.queen,
    Role.king,
  ];

  Widget _buildHorizontal(BuildContext context) {
    const pieceExtent = 42.0;
    const pieceSize = 36.0;
    const gap = 4.0;
    Widget piece(Side color, Role role) => Padding(
      padding: const EdgeInsets.only(right: gap),
      child: _RailPalettePiece(
        piece: Piece(color: color, role: role),
        pieceAssets: boardSettings.pieceAssets,
        isSelected:
            !isDeleteMode &&
            selectedPiece?.color == color &&
            selectedPiece?.role == role,
        extent: pieceExtent,
        pieceSize: pieceSize,
        // Only a vertical drag lifts a piece, so a sideways swipe scrolls
        // the row; a tap still selects the piece for tap-to-place.
        dragAffinity: Axis.vertical,
        onTap: () => onSelectPiece(Piece(color: color, role: role)),
      ),
    );
    return ColoredBox(
      color: context.chessColors.panel,
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          key: const ValueKey('position-setup-piece-strip'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final role in _roles.reversed) piece(Side.white, role),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _PaletteDeleteButton(
                  selected: isDeleteMode,
                  onPress: onToggleDeleteMode,
                ),
              ),
              for (final role in _roles.reversed) piece(Side.black, role),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (horizontal) return _buildHorizontal(context);
    return ColoredBox(
      color: context.chessColors.panel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 3.0;
            const deleteExtent = 42.0;
            const deleteMargins = 28.0;
            final pieceExtent =
                ((constraints.maxHeight -
                            deleteExtent -
                            deleteMargins -
                            (gap * 10)) /
                        12)
                    .clamp(34.0, 46.0)
                    .toDouble();
            final pieceSize = (pieceExtent - 6).clamp(30.0, 40.0).toDouble();

            return Column(
              children: [
                _RailPieceGroup(
                  color: Side.black,
                  roles: _roles,
                  pieceAssets: boardSettings.pieceAssets,
                  selectedPiece: selectedPiece,
                  isDeleteMode: isDeleteMode,
                  pieceExtent: pieceExtent,
                  pieceSize: pieceSize,
                  gap: gap,
                  onSelectPiece: onSelectPiece,
                ),
                const Spacer(),
                _PaletteDeleteButton(
                  selected: isDeleteMode,
                  onPress: onToggleDeleteMode,
                ),
                const Spacer(),
                _RailPieceGroup(
                  color: Side.white,
                  roles: _roles.reversed,
                  pieceAssets: boardSettings.pieceAssets,
                  selectedPiece: selectedPiece,
                  isDeleteMode: isDeleteMode,
                  pieceExtent: pieceExtent,
                  pieceSize: pieceSize,
                  gap: gap,
                  onSelectPiece: onSelectPiece,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RailPieceGroup extends StatelessWidget {
  const _RailPieceGroup({
    required this.color,
    required this.roles,
    required this.pieceAssets,
    required this.selectedPiece,
    required this.isDeleteMode,
    required this.pieceExtent,
    required this.pieceSize,
    required this.gap,
    required this.onSelectPiece,
  });

  final Side color;
  final Iterable<Role> roles;
  final PieceAssets pieceAssets;
  final Piece? selectedPiece;
  final bool isDeleteMode;
  final double pieceExtent;
  final double pieceSize;
  final double gap;
  final ValueChanged<Piece?> onSelectPiece;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final role in roles)
          Padding(
            padding: EdgeInsets.only(bottom: role == roles.last ? 0 : gap),
            child: _RailPalettePiece(
              piece: Piece(color: color, role: role),
              pieceAssets: pieceAssets,
              isSelected:
                  !isDeleteMode &&
                  selectedPiece?.color == color &&
                  selectedPiece?.role == role,
              extent: pieceExtent,
              pieceSize: pieceSize,
              onTap: () => onSelectPiece(Piece(color: color, role: role)),
            ),
          ),
      ],
    );
  }
}

class _RailPalettePiece extends StatelessWidget {
  const _RailPalettePiece({
    required this.piece,
    required this.pieceAssets,
    required this.isSelected,
    required this.extent,
    required this.pieceSize,
    required this.onTap,
    this.dragAffinity,
  });

  final Piece piece;
  final PieceAssets pieceAssets;
  final bool isSelected;
  final double extent;
  final double pieceSize;
  final VoidCallback onTap;
  final Axis? dragAffinity;

  @override
  Widget build(BuildContext context) {
    final pieceWidget = PieceWidget(
      piece: piece,
      size: pieceSize,
      pieceAssets: pieceAssets,
    );

    return _PaletteTile(
      piece: piece,
      pieceAssets: pieceAssets,
      feedbackSquareSize: 50,
      dragAffinity: dragAffinity,
      isSelected: isSelected,
      onTap: onTap,
      // A light square behind every piece, as on the board: black pieces
      // drawn straight on the dark tile were near invisible.
      child: Container(
        width: extent,
        height: extent,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: kBoardLightGrey,
          borderRadius: BorderRadius.circular(4),
        ),
        child: pieceWidget,
      ),
    );
  }
}

/// A palette piece: tap to select it, drag it onto the board.
///
/// The tile keeps one size and one hit area in every state, so hover, press
/// and drag only change its colours and opacity. It also stays mounted while
/// its piece is dragged: swapping in a bare piece shrank the tile and shifted
/// the whole palette under the pointer.
class _PaletteTile extends StatefulWidget {
  const _PaletteTile({
    required this.piece,
    required this.pieceAssets,
    required this.feedbackSquareSize,
    required this.isSelected,
    required this.onTap,
    required this.child,
    this.dragAffinity,
    this.fillWidth = false,
  });

  final Piece piece;
  final PieceAssets pieceAssets;
  final double feedbackSquareSize;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget child;
  final Axis? dragAffinity;
  final bool fillWidth;

  @override
  State<_PaletteTile> createState() => _PaletteTileState();
}

class _PaletteTileState extends State<_PaletteTile> {
  bool _dragging = false;

  void _setDragging(bool dragging) {
    if (!mounted || _dragging == dragging) return;
    setState(() => _dragging = dragging);
  }

  @override
  Widget build(BuildContext context) {
    return Draggable<Piece>(
      data: widget.piece,
      affinity: widget.dragAffinity,
      // PieceDragFeedback places itself relative to the pointer, as it does
      // for pieces dragged on the board.
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: PieceDragFeedback(
        piece: widget.piece,
        squareSize: widget.feedbackSquareSize,
        pieceAssets: widget.pieceAssets,
      ),
      onDragStarted: () => _setDragging(true),
      onDragEnd: (_) => _setDragging(false),
      child: Opacity(
        opacity: _dragging ? 0.32 : 1,
        child: _EditorHoverSpring(
          builder:
              (context, hover, onHoverChange) => FButton(
                style: _pieceButtonStyle(
                  context,
                  selected: widget.isSelected,
                  hover: hover,
                ),
                onPress: widget.onTap,
                onHoverChange: onHoverChange,
                mainAxisSize:
                    widget.fillWidth ? MainAxisSize.max : MainAxisSize.min,
                child: widget.child,
              ),
        ),
      ),
    );
  }
}

class _PaletteDeleteButton extends StatelessWidget {
  const _PaletteDeleteButton({required this.selected, required this.onPress});

  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: selected ? 'Done deleting' : 'Delete pieces',
      // No press or hover scale, like the piece tiles: the hit area stays put.
      child: _EditorHoverSpring(
        builder:
            (context, hover, onHoverChange) => FButton.icon(
              style: _editorIconButtonStyle(
                context,
                tone: _EditorButtonTone.danger,
                selected: selected,
                dense: true,
                hover: hover,
              ),
              onPress: onPress,
              onHoverChange: onHoverChange,
              child: const Icon(Icons.close_rounded, size: 26),
            ),
      ),
    );
  }
}

class _PieceRow extends StatelessWidget {
  const _PieceRow({
    required this.color,
    required this.pieceAssets,
    required this.selectedPiece,
    required this.isDeleteMode,
    required this.onSelectPiece,
  });

  final Side color;
  final PieceAssets pieceAssets;
  final Piece? selectedPiece;
  final bool isDeleteMode;
  final void Function(Piece?) onSelectPiece;

  static const _roles = [
    Role.king,
    Role.queen,
    Role.rook,
    Role.bishop,
    Role.knight,
    Role.pawn,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final role in _roles) ...[
          if (role != _roles.first) const SizedBox(width: 6),
          Expanded(
            child: _PalettePiece(
              piece: Piece(color: color, role: role),
              pieceAssets: pieceAssets,
              isSelected:
                  !isDeleteMode &&
                  selectedPiece?.color == color &&
                  selectedPiece?.role == role,
              onTap: () => onSelectPiece(Piece(color: color, role: role)),
            ),
          ),
        ],
      ],
    );
  }
}

class _PalettePiece extends StatelessWidget {
  const _PalettePiece({
    required this.piece,
    required this.pieceAssets,
    required this.isSelected,
    required this.onTap,
  });

  final Piece piece;
  final PieceAssets pieceAssets;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pieceWidget = PieceWidget(
      piece: piece,
      size: 34,
      pieceAssets: pieceAssets,
    );

    return _PaletteTile(
      piece: piece,
      pieceAssets: pieceAssets,
      feedbackSquareSize: 44,
      isSelected: isSelected,
      onTap: onTap,
      fillWidth: true,
      child: SizedBox(height: 38, child: Center(child: pieceWidget)),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Utilities
// ─────────────────────────────────────────────────────────────────────────────

({double eval, bool isMate, int mate}) _normalizePvToWhitePerspective(Pv pv) {
  final sign = pv.whitePerspective ? 1 : -1;
  final isMate = pv.isMate && pv.mate != null;
  final normalizedMate = (pv.mate ?? 0) * sign;
  final normalizedEval = (pv.cp * sign) / 100.0;
  return (eval: normalizedEval, isMate: isMate, mate: normalizedMate);
}

BoardTabGameArgs _boardTabArgsForEditorPgn({
  required String pgn,
  required String whiteName,
  required String blackName,
  required String fenSeed,
  GamesTourModel? importedGame,
}) {
  final white = importedGame?.whitePlayer;
  final black = importedGame?.blackPlayer;
  final effectiveWhite =
      white?.name.trim().isNotEmpty == true ? white!.name : whiteName;
  final effectiveBlack =
      black?.name.trim().isNotEmpty == true ? black!.name : blackName;

  return BoardTabGameArgs(
    pgn: pgn,
    label: '$effectiveWhite — $effectiveBlack',
    whiteName: effectiveWhite,
    blackName: effectiveBlack,
    whiteFederation: _playerFederation(white),
    blackFederation: _playerFederation(black),
    whiteTitle: white?.title ?? '',
    blackTitle: black?.title ?? '',
    whiteRating: white?.rating ?? 0,
    blackRating: black?.rating ?? 0,
    whiteFideId: white?.fideId,
    blackFideId: black?.fideId,
    fenSeed: fenSeed,
  );
}

String _playerFederation(PlayerCard? player) {
  if (player == null) return '';
  final country = player.countryCode.trim();
  if (country.isNotEmpty) return country;
  return player.federation.trim();
}

String? _extractFen(String input) {
  final trimmed = input.trim();
  if (_isValidFen(trimmed)) return trimmed;

  final pgnMatch = RegExp(r'\[\s*FEN\s+"([^"]+)"\s*\]').firstMatch(input);
  if (pgnMatch != null) {
    final inside = pgnMatch.group(1)!.trim();
    if (_isValidFen(inside)) return inside;
  }

  final unwrapped = _stripFenWrappers(trimmed);
  if (unwrapped != trimmed && _isValidFen(unwrapped)) return unwrapped;

  final boardPattern = RegExp(
    r'[rnbqkpRNBQKP1-8]+(?:/[rnbqkpRNBQKP1-8]+){7}'
    r'(?:\[[^\]]*\])?'
    r'(?:[\s_]+[^\s_]+){0,7}',
  );
  for (final match in boardPattern.allMatches(input)) {
    final candidate = match.group(0)!.trim();
    if (_isValidFen(candidate)) return candidate;
    final tokens = candidate.split(RegExp(r'[\s_]+'));
    for (var i = tokens.length - 1; i > 0; i--) {
      final reduced = tokens.take(i).join(' ');
      if (_isValidFen(reduced)) return reduced;
    }
  }
  return null;
}

bool _isValidFen(String text) {
  if (text.isEmpty) return false;
  try {
    Setup.parseFen(text);
    return true;
  } catch (_) {
    return false;
  }
}

String _stripFenWrappers(String s) {
  var current = s.trim();
  current = current.replaceFirst(
    RegExp(r'^\s*(?:FEN|Position|fen)\s*[:=]\s*', caseSensitive: false),
    '',
  );
  while (current.length >= 2) {
    final first = current[0];
    final last = current[current.length - 1];
    final isMatchingPair =
        (first == '"' && last == '"') ||
        (first == "'" && last == "'") ||
        (first == '`' && last == '`');
    if (!isMatchingPair) break;
    current = current.substring(1, current.length - 1).trim();
  }
  return current;
}
