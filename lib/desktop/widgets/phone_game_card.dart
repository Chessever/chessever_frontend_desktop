part of 'desktop_game_card.dart';

/// Shared phone geometry. Both the lazy round grid and Today's short strip
/// reserve the same space before games, clocks or evaluations arrive.
class PhoneCardMetrics {
  const PhoneCardMetrics._(this.width, this.height);

  static const gap = 12.0;
  static const rowGap = 1.0;
  static const pairingHeight = 74.0;
  final double width;
  final double height;

  static int columnsFor(GamesListViewMode mode, double available) =>
      mode == GamesListViewMode.chessBoardGrid && available >= 276 ? 2 : 1;

  static double playerHeight(bool grid) =>
      grid ? PhoneCardPlayerRow.gridHeight : PhoneCardPlayerRow.fullHeight;
  static double gaugeWidth(bool grid) =>
      grid
          ? PhoneCardPlayerRow.gridGaugeWidth
          : PhoneCardPlayerRow.fullGaugeWidth;

  factory PhoneCardMetrics.fit({
    required double available,
    required double screenHeight,
    required DesktopCardLayout layout,
    required int columns,
  }) {
    final grid = columns > 1;
    final slot = math.max(0.0, (available - gap * (columns - 1)) / columns);
    if (layout == DesktopCardLayout.compact) {
      return PhoneCardMetrics._(slot, pairingHeight);
    }
    final limit =
        screenHeight < 500 ? (screenHeight - 88).clamp(240.0, 400.0) : 480.0;
    // Single boards sit a little further inside the round than pairings.
    final width =
        grid
            ? math.min(slot, math.min(280.0, limit))
            : math.min(slot - math.min(42.0, slot * 0.12), limit);
    return PhoneCardMetrics._(
      width,
      width - gaugeWidth(grid) + 2 * (playerHeight(grid) + rowGap),
    );
  }
}

/// Only lists that opt into phone cards use their board and pairing layout.
/// Other consumers (including the in-game rail) keep desktop presentation.
class PhoneTournamentCards extends InheritedWidget {
  const PhoneTournamentCards({
    super.key,
    required super.child,
    this.pinnedIds = const [],
  });

  final List<String> pinnedIds;
  static PhoneTournamentCards? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneTournamentCards>();

  static bool of(BuildContext context) => maybeOf(context) != null;

  @override
  bool updateShouldNotify(PhoneTournamentCards oldWidget) =>
      pinnedIds != oldWidget.pinnedIds;
}

class _PhoneBoard extends StatelessWidget {
  const _PhoneBoard({
    required this.onOpen,
    required this.data,
    required this.grid,
    required this.selected,
    required this.allowStockfishFallback,
    required this.showEvaluationBar,
    this.lockedReason,
  });
  final VoidCallback? onOpen;
  final GameCardData data;
  final bool grid;
  final bool selected;
  final bool allowStockfishFallback;
  final bool showEvaluationBar;
  final String? lockedReason;

  @override
  Widget build(BuildContext context) {
    final topIsWhite = _gridTopIsWhite(data);
    final pinned =
        PhoneTournamentCards.maybeOf(context)?.pinnedIds.contains(data.id) ??
        false;
    final showRail =
        showEvaluationBar && (data.hasStarted || data.status.isFinished);
    final rail = showRail ? PhoneCardMetrics.gaugeWidth(grid) : 0.0;
    Widget player(bool top) {
      final white = top ? topIsWhite : !topIsWhite;
      return PhoneCardPlayerRow(
        data: data,
        grid: grid,
        isWhite: white,
        showEvaluationBar: showRail,
        locked: lockedReason != null,
        pinned: top && pinned,
        labelBuilder:
            (label) => GameCardPlayerActions.link(
              context,
              isWhite: white,
              name: white ? data.whiteName : data.blackName,
              child: label,
            ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(
          constraints.maxWidth - rail,
          constraints.maxHeight -
              2 *
                  (PhoneCardMetrics.playerHeight(grid) +
                      PhoneCardMetrics.rowGap),
        );
        if (!side.isFinite || side <= 0) return const SizedBox.shrink();
        return Center(
          child: SizedBox(
            width: side + rail,
            child: DesktopDesaturated(
              enabled: lockedReason != null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  player(true),
                  const SizedBox(height: PhoneCardMetrics.rowGap),
                  SizedBox(
                    height: side,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showRail)
                          SizedBox(
                            width: rail,
                            child: _EvalRail(
                              fen: data.fen,
                              width: rail,
                              height: side,
                              view:
                                  grid
                                      ? PlayerView.gridView
                                      : PlayerView.listView,
                              flipped: topIsWhite,
                              allowStockfishFallback: allowStockfishFallback,
                            ),
                          ),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              boxShadow: [
                                BoxShadow(
                                  color: kBoardLightGrey.withValues(alpha: 0.5),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            foregroundDecoration:
                                selected
                                    ? BoxDecoration(
                                      border: Border.all(
                                        color: context.chessColors.accent,
                                        width: 2,
                                      ),
                                    )
                                    : null,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _BoardPreview(
                                  onOpen: onOpen,
                                  data: data,
                                  size: side,
                                  flipped: topIsWhite,
                                ),
                                if (lockedReason != null)
                                  Center(
                                    child: DesktopLockGlyph(
                                      reason: lockedReason!,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: PhoneCardMetrics.rowGap),
                  player(false),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Today's miniature boards and tournament grid share half-phone identities.
class PhonePreviewGrid extends InheritedWidget {
  const PhonePreviewGrid({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhonePreviewGrid>() != null;

  @override
  bool updateShouldNotify(PhonePreviewGrid oldWidget) => false;
}

/// Archive lists can name a finished game in the pairing's existing strip.
/// Board previews and live pairings always keep their usual clocks.
class PhonePairingFooter extends InheritedWidget {
  const PhonePairingFooter({
    super.key,
    required this.footer,
    required super.child,
  });

  final Widget footer;

  @override
  bool updateShouldNotify(PhonePairingFooter oldWidget) =>
      oldWidget.footer != footer;
}

/// Both the desktop list and the phone pairing honour the same match order,
/// custom scores and live eval policy. Only the presentation differs.
class _PhonePairing extends StatelessWidget {
  const _PhonePairing({
    required this.data,
    required this.selected,
    required this.showEvaluationBar,
    required this.allowStockfishFallback,
    this.lockedReason,
  });

  final GameCardData data;
  final bool selected;
  final bool showEvaluationBar;
  final bool allowStockfishFallback;
  final String? lockedReason;

  Widget _player(BuildContext context, bool white) {
    final name = desktopTablePlayerValue(
      white ? data.whiteName : data.blackName,
    );
    final title = desktopTableDisplayValue(
      white ? data.whiteTitle : data.blackTitle,
    );
    final rating = _ratingFor(context, data, isWhite: white);
    final federation = white ? data.whiteFederation : data.blackFederation;
    final fideId = white ? data.whiteFideId : data.blackFideId;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GameCardPlayerActions.link(
            context,
            isWhite: white,
            name: name,
            child: Text(
              name.isEmpty ? 'Unknown' : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color:
                    context.chessColors.isLight
                        ? context.chessColors.foreground
                        : kBlackColor,
                fontSize: 11,
                height: 1.16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                if (data.matchPlayAnchorIsWhite != null)
                  MatchPlayColorMark(isWhite: white),
                if (desktopTableDisplayValue(federation).isNotEmpty ||
                    (fideId ?? 0) > 0)
                  BackfilledFederationFlag(
                    federation: federation,
                    fideId: fideId,
                    width: 16,
                    height: 11,
                    borderRadius: BorderRadius.circular(2),
                  ),
                Text(
                  [
                    if (title.isNotEmpty) title,
                    if (rating > 0) '$rating',
                  ].join(' '),
                  style: TextStyle(
                    color:
                        context.chessColors.isLight
                            ? context.chessColors.secondary
                            : context.chessColors.panel,
                    fontSize: 11,
                    height: 1.16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _score(BuildContext context, bool left) {
    if (lockedReason != null) {
      return ColoredBox(
        color: context.chessColors.panel,
        child: DesktopLockGlyph(reason: lockedReason!),
      );
    }
    if (data.status.isOngoing && data.hasStarted && showEvaluationBar) {
      final bar = _HorizontalEvalBar(
        showMidpoint: false,
        fen: data.fen,
        height: 11,
        allowStockfishFallback: allowStockfishFallback,
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 48,
          child: left ? bar : Transform.flip(flipX: true, child: bar),
        ),
      );
    }
    if (!data.status.isFinished && data.hasStarted) {
      // Solid: a tinted chip would vanish on the light score plate.
      return const LiveIndicator.solid(fontSize: 12);
    }
    return Text(
      data.status.isFinished
          ? '${_resultFor(data, isWhite: left)}–${_resultFor(data, isWhite: !left)}'
          : 'VS',
      style: TextStyle(
        color:
            context.chessColors.isLight
                ? context.chessColors.foreground
                : kBlackColor,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _firstSideIsWhite(data);
    final move = phoneCardMoveLabel(data.lastMove, data.fen);
    final opening = desktopTableDisplayValue(data.openingName);
    final footer =
        move.isNotEmpty
            ? move
            : opening.isNotEmpty
            ? opening
            : data.status.isFinished
            ? 'Finished'
            : data.hasStarted
            ? LiveIndicator.text
            : 'Upcoming';
    final footerIsLive =
        move.isEmpty &&
        opening.isEmpty &&
        !data.status.isFinished &&
        data.hasStarted;
    final archiveFooter =
        data.status.isFinished && lockedReason == null
            ? context
                .dependOnInheritedWidgetOfExactType<PhonePairingFooter>()
                ?.footer
            : null;
    Widget clock(bool white) => Expanded(
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: PhoneCardClock(
            data: data,
            isWhite: white,
            compactPairing: true,
          ),
        ),
      ),
    );
    const radius = Radius.circular(11);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Container(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.all(radius),
        ),
        foregroundDecoration:
            selected
                ? BoxDecoration(
                  borderRadius: const BorderRadius.all(radius),
                  border: Border.all(
                    color: context.chessColors.accent,
                    width: 2,
                  ),
                )
                : null,
        child: DesktopDesaturated(
          enabled: lockedReason != null,
          child: Column(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color:
                        context.chessColors.isLight
                            ? context.chessColors.hover
                            : context.chessColors.secondary,
                    borderRadius: const BorderRadius.vertical(top: radius),
                  ),
                  child: Row(
                    children: [
                      _player(context, left),
                      SizedBox(
                        width: 110,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _score(context, left),
                          ),
                        ),
                      ),
                      _player(context, !left),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 22,
                child:
                    archiveFooter ??
                    Row(
                      children: [
                        clock(left),
                        Expanded(
                          flex: 2,
                          child:
                              footerIsLive
                                  ? const Center(
                                    child: LiveIndicator.label(fontSize: 11),
                                  )
                                  : Text(
                                    footer,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: context.chessColors.foreground,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                        ),
                        clock(!left),
                      ],
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight last-move caption for feeds that ship a resulting position
/// and UCI, without the earlier positions needed for full SAN disambiguation.
String phoneCardMoveLabel(String? lastMove, String? fen) {
  final raw = lastMove?.trim() ?? '';
  if (raw.isEmpty || fen == null || fen.isEmpty) return raw;
  final uci = raw.toLowerCase();
  if (!_phoneUci.hasMatch(uci)) return raw;
  try {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    final playedByWhite = pos.turn == Side.black;
    final number = pos.fullmoves - (playedByWhite ? 0 : 1);
    final move = Move.parse(uci);
    if (move == null || number < 1) return raw;
    final piece = pos.board.pieceAt(move.to);
    final rank = playedByWhite ? '1' : '8';
    final to = uci.substring(2, 4);
    // Some feeds use the rook's starting square for castling.
    final castleFile = switch (to[0]) {
      'g' || 'h' => 'g',
      'c' || 'a' => 'c',
      _ => null,
    };
    final castling =
        castleFile != null &&
        uci.startsWith('e$rank') &&
        to[1] == rank &&
        pos.board.pieceAt(Square.fromName('$castleFile$rank'))?.role ==
            Role.king &&
        (piece?.role == Role.king || piece == null);
    final String label;
    if (castling) {
      label = castleFile == 'g' ? 'O-O' : 'O-O-O';
    } else {
      if (piece == null || piece.color == pos.turn) return raw;
      // For a quiet piece move the previous board can be recovered exactly.
      // Let dartchess distinguish e.g. Nbd7 from Nfd7, including pins.
      if (pos.halfmoves > 0 &&
          move is NormalMove &&
          piece.role != Role.pawn &&
          pos.board.piecesOf(piece.color, piece.role).size > 1 &&
          pos.board.pieceAt(move.from) == null) {
        final before = pos.copyWith(
          board: pos.board.removePieceAt(move.to).setPieceAt(move.from, piece),
          turn: piece.color,
          fullmoves: number,
          halfmoves: pos.halfmoves - 1,
          epSquare: null,
        );
        if (before.isLegal(move)) {
          return '$number${playedByWhite ? '.' : '...'}${before.makeSan(move).$2}';
        }
      }
      final pawn = piece.role == Role.pawn || uci.length == 5;
      final symbol =
          pawn
              ? (uci[0] == to[0] ? '' : '${uci[0]}x')
              : '${piece.role.uppercaseLetter}${pos.halfmoves == 0 ? 'x' : ''}';
      final promotion = uci.length == 5 ? '=${uci[4].toUpperCase()}' : '';
      label = '$symbol$to$promotion';
    }
    final check =
        pos.isCheckmate
            ? '#'
            : pos.isCheck
            ? '+'
            : '';
    return '$number${playedByWhite ? '.' : '...'}$label$check';
  } on Exception {
    return raw;
  }
}

final _phoneUci = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
