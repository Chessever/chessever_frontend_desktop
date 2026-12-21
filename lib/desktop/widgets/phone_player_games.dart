part of 'default_games_table.dart';

/// Keep both names and the score in view even when a player appears in a
/// long run of games against the same opponent.
class _PhonePlayerGameRow extends StatelessWidget {
  const _PhonePlayerGameRow({
    super.key,
    required this.game,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    this.onContext,
  });

  final GamesTourModel game;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContext;

  static double extent(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    // Two player lines and one metadata line, plus card padding and gap.
    return 38 + 1.4 * (scale.scale(14) + 2 * scale.scale(12));
  }

  String get _score {
    if (game.isDoubleForfeit) return '0–0';
    final status = game.gameStatus;
    if (!status.isFinished) {
      return status.isOngoing && game.hasStarted ? LiveIndicator.text : 'VS';
    }
    String points(bool white) => desktopGamePointsLabel(
      status,
      isWhite: white,
      customPoints: (white ? game.whitePlayer : game.blackPlayer).customPoints,
    );
    return '${points(true)}–${points(false)}';
  }

  @override
  Widget build(BuildContext context) {
    final event = defaultGameEventLabel(game);
    final date = defaultGameDateLabel(game);
    final eco = defaultGameTableDisplayValue(game.eco);
    final caption =
        event.isEmpty ? defaultGameTableDisplayValue(game.openingName) : event;
    final score = _score;
    final contextAction = onContext;
    final details = [caption, eco, date].where((value) => value.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Semantics(
        button: !selectionMode,
        checked: selectionMode ? selected : null,
        label: [
          'White ${game.whitePlayer.displayName}',
          'Black ${game.blackPlayer.displayName}',
          score,
          ...details,
        ].join(', '),
        child: ClickCursor(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onLongPressStart:
                contextAction == null
                    ? null
                    : (details) => contextAction(details.globalPosition),
            onSecondaryTapUp:
                contextAction == null
                    ? null
                    : (details) => contextAction(details.globalPosition),
            child: ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color:
                      selected
                          ? context.chessColors.accent.withValues(alpha: 0.1)
                          : context.chessColors.panel,
                  border: Border.all(
                    color:
                        selected
                            ? context.chessColors.accent
                            : Colors.transparent,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _MatchupPlayer(
                            player: game.whitePlayer,
                            white: true,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Container(
                            width: 52,
                            padding: const EdgeInsets.symmetric(
                              vertical: 5,
                              horizontal: 4,
                            ),
                            decoration: BoxDecoration(
                              color: context.chessColors.hover,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child:
                                  score == LiveIndicator.text
                                      ? const LiveIndicator.label(fontSize: 13)
                                      : Text(
                                        score,
                                        style: TextStyle(
                                          fontSize: 14,
                                          height: 1.2,
                                          fontWeight: FontWeight.w800,
                                          color: context.chessColors.foreground,
                                        ),
                                      ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: _MatchupPlayer(
                            player: game.blackPlayer,
                            white: false,
                          ),
                        ),
                      ],
                    ),
                    if (selectionMode || details.isNotEmpty)
                      _MatchupMetadata(
                        caption: caption,
                        eco: eco,
                        date: date,
                        checked: selectionMode ? selected : null,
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

class _MatchupPlayer extends StatelessWidget {
  const _MatchupPlayer({required this.player, required this.white});

  final PlayerCard player;
  final bool white;

  @override
  Widget build(BuildContext context) {
    final flag = defaultGamePlayerFlagFederation(player);
    final title = defaultGameTableDisplayValue(player.title);
    return Column(
      crossAxisAlignment:
          white ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        DesktopCompactPlayerNameText(
          name: player.displayName,
          textAlign: white ? TextAlign.left : TextAlign.right,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 14,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (flag != null || title.isNotEmpty || player.rating > 0) ...[
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              textDirection: white ? TextDirection.ltr : TextDirection.rtl,
              children: [
                if (flag != null)
                  FederationFlag(
                    federation: flag,
                    width: 18,
                    height: 12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                if (title.isNotEmpty) DesktopPlainPlayerTitle(title: title),
                if (player.rating > 0)
                  Text(
                    player.rating.toString(),
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MatchupMetadata extends StatelessWidget {
  const _MatchupMetadata({
    required this.caption,
    required this.eco,
    required this.date,
    required this.checked,
  });
  final String caption;
  final String eco;
  final String date;
  final bool? checked;

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 12,
        height: 1.2,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: Row(
        spacing: 8,
        children: [
          if (checked != null)
            Icon(
              checked! ? Icons.check_circle : Icons.circle_outlined,
              color:
                  checked!
                      ? context.chessColors.accent
                      : context.chessColors.secondary,
              size: 17,
            ),
          Expanded(child: Text(caption)),
          if (eco.isNotEmpty || date.isNotEmpty)
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  [
                    if (eco.isNotEmpty) eco,
                    if (date.isNotEmpty) date,
                  ].join(' · '),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
