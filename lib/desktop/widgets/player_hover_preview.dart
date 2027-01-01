import 'dart:async';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'official_player_result_row.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show watchEventRating;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/state/player_hover_rounds.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/utils/consultation_pairs.dart';
import 'package:chessever/utils/round_stage.dart';

const playerHoverIntentDelay = Duration(milliseconds: 260);
const playerHoverGraceDelay = Duration(milliseconds: 450);
const double playerHoverDismissDistance = 32;

@visibleForTesting
bool isPlayerHoverPointerNearby({
  required Offset pointer,
  required Rect triggerRect,
  required Rect cardRect,
  double distance = playerHoverDismissDistance,
}) {
  return triggerRect.inflate(distance).contains(pointer) ||
      cardRect.inflate(distance).contains(pointer);
}

@immutable
class PlayerHoverPreviewIdentity {
  const PlayerHoverPreviewIdentity({
    required this.name,
    this.federation = '',
    this.title = '',
    this.rating = 0,
    this.ratingChange,
    this.pointsText,
    this.fideId,
    this.photoUrl,
    this.consultationPair,
  });

  final String name;
  final String federation;
  final String title;
  final int rating;
  final int? ratingChange;
  final String? pointsText;
  final int? fideId;
  final String? photoUrl;

  /// Display only: the side is a consultation pair. [name] stays the side's
  /// identity for game matching; the card shows the members instead of it.
  final ConsultationPair? consultationPair;
}

/// Hover-intent preview anchored to a board player name.
///
/// The trigger and popover share a short dismissal grace period so crossing the
/// portal gap does not flicker. The popover owns a real vertical scroll view;
/// wheel events stay inside the card and do not dismiss it.
class PlayerHoverPreview extends ConsumerStatefulWidget {
  const PlayerHoverPreview({
    super.key,
    required this.player,
    required this.games,
    required this.onOpenOpponentInNewTab,
    this.rounds = const [],
    this.officialResults,
    this.eventTourIds = const [],
    this.inEvent = false,
    required this.onOpenGameInNewTab,
    this.onOpenPlayerInNewTab,
    this.onOpenScoreCard,
    this.onPreviewOpened,
    this.onPreviewClosed,
    this.triggerLabel,
    this.isLoading = false,
    this.openAbove = false,
    this.contextKey = '',
    this.textStyle,
    this.label,
  });

  final PlayerHoverPreviewIdentity player;
  final List<TournamentGameSummary> games;
  final ValueChanged<PlayerHoverPreviewIdentity>? onOpenPlayerInNewTab;
  final List<PlayerHoverRound> rounds;

  /// Optional detached snapshot; null watches the shared tour-level provider.
  final List<OfficialRoundResults>? officialResults;

  /// Explicit event scope for players with no games, never inferred from names.
  final List<String> eventTourIds;

  /// A game of an event being followed: see [watchEventRating].
  final bool inEvent;

  /// Event report activation stays separate from public-profile navigation.
  final VoidCallback? onOpenScoreCard;
  final ValueChanged<PlayerHoverPreviewIdentity> onOpenOpponentInNewTab;
  final ValueChanged<TournamentGameSummary> onOpenGameInNewTab;
  final VoidCallback? onPreviewOpened;
  final VoidCallback? onPreviewClosed;

  /// Optional presentation label. Matching games still uses the source name.
  final String? triggerLabel;

  final bool isLoading;
  final bool openAbove;
  final String contextKey;
  final TextStyle? textStyle;

  /// Shown in the trigger in place of the plain name (a consultation pair's
  /// members). Null draws [PlayerHoverPreviewIdentity.name] as always.
  final Widget? label;

  @override
  ConsumerState<PlayerHoverPreview> createState() => _PlayerHoverPreviewState();
}

class _PlayerHoverPreviewState extends ConsumerState<PlayerHoverPreview>
    with
        SingleTickerProviderStateMixin,
        DeferredPointerStateMixin<PlayerHoverPreview> {
  late final FPopoverController _controller = FPopoverController(vsync: this);
  final GlobalKey _triggerRegionKey = GlobalKey(
    debugLabel: 'player-hover-trigger-region',
  );
  final GlobalKey _popoverRegionKey = GlobalKey(
    debugLabel: 'player-hover-popover-region',
  );
  final ScrollController _scrollController = DesktopScrollController();
  Timer? _openTimer;
  Timer? _dismissTimer;
  bool _hoveringTrigger = false;
  bool _hoveringPopover = false;
  bool _active = false;
  bool _reportedOpen = false;
  Offset? _lastPointerPosition;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncControllerState);
    GestureBinding.instance.pointerRouter.addGlobalRoute(
      _handleGlobalPointerEvent,
    );
  }

  @override
  void didUpdateWidget(covariant PlayerHoverPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final playerChanged =
        oldWidget.player.name != widget.player.name ||
        oldWidget.player.fideId != widget.player.fideId;
    if (!playerChanged && oldWidget.contextKey == widget.contextKey) return;

    if (_reportedOpen) {
      _reportedOpen = false;
      final onClosed = oldWidget.onPreviewClosed;
      if (onClosed != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onClosed());
      }
    }
    _openTimer?.cancel();
    _dismissTimer?.cancel();
    _hoveringTrigger = false;
    _hoveringPopover = false;
    _active = false;
    _lastPointerPosition = null;
    _controller.hide();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointerEvent,
    );
    _openTimer?.cancel();
    _dismissTimer?.cancel();
    _controller.removeListener(_syncControllerState);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _syncControllerState() {
    if (!mounted) return;
    final active = _controller.status != AnimationStatus.dismissed;
    if (_active != active) setState(() => _active = active);
    if (!active) {
      _reportClosed();
      _dismissTimer?.cancel();
      _lastPointerPosition = null;
    }
  }

  void _scheduleOpen() {
    _dismissTimer?.cancel();
    _openTimer?.cancel();
    if (_controller.status == AnimationStatus.completed ||
        _controller.status == AnimationStatus.forward) {
      if (!_active) setState(() => _active = true);
      return;
    }
    _openTimer = Timer(playerHoverIntentDelay, () {
      if (!mounted || !_hoveringTrigger) return;
      setState(() => _active = true);
      _reportedOpen = true;
      widget.onPreviewOpened?.call();
      _controller.show();
    });
  }

  void _reportClosed() {
    if (!_reportedOpen) return;
    _reportedOpen = false;
    widget.onPreviewClosed?.call();
  }

  void _scheduleDismiss() {
    _openTimer?.cancel();
    _dismissTimer?.cancel();
    _dismissTimer = Timer(playerHoverGraceDelay, () {
      if (!mounted || _hoveringTrigger || _hoveringPopover) return;
      final pointer = _lastPointerPosition;
      if (pointer != null && _isPointerNearby(pointer)) return;
      _controller.hide();
    });
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (!mounted || !_active) return;
    if (event is PointerDownEvent) {
      if (!_isPointerInsideInteractiveRegion(event.position)) {
        _dismissTimer?.cancel();
        _controller.hide();
      }
      return;
    }
    if (event is! PointerHoverEvent && event is! PointerMoveEvent) return;

    _lastPointerPosition = event.position;
    if (_hoveringTrigger ||
        _hoveringPopover ||
        _isPointerNearby(event.position)) {
      _dismissTimer?.cancel();
      return;
    }
    _scheduleDismiss();
  }

  bool _isPointerNearby(Offset pointer) {
    final triggerRect = _globalRect(_triggerRegionKey);
    final popoverRect = _globalRect(_popoverRegionKey);
    if (triggerRect == null || popoverRect == null) return false;
    return isPlayerHoverPointerNearby(
      pointer: pointer,
      triggerRect: triggerRect,
      cardRect: popoverRect,
    );
  }

  bool _isPointerInsideInteractiveRegion(Offset pointer) {
    final triggerRect = _globalRect(_triggerRegionKey);
    final popoverRect = _globalRect(_popoverRegionKey);
    return (triggerRect?.contains(pointer) ?? false) ||
        (popoverRect?.contains(pointer) ?? false);
  }

  Rect? _globalRect(GlobalKey key) {
    final renderObject = key.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  void _hideBeforeAction(VoidCallback action) {
    _openTimer?.cancel();
    _dismissTimer?.cancel();
    _hoveringTrigger = false;
    _hoveringPopover = false;
    _controller.hide();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final filteredGames = playerHoverPreviewGames(widget.player, widget.games);
    final tourIds =
        <String>{
            ...widget.eventTourIds,
            for (final game in widget.games)
              if (game.tourId.isNotEmpty) game.tourId,
          }.where((id) => id.isNotEmpty).toList()
          ..sort();
    final official =
        widget.officialResults ??
        [
          if (_active)
            for (final tourId in tourIds)
              ...?ref.watch(officialRoundResultsProvider(tourId)).asData?.value,
        ];
    final missing = playerHoverMissingOfficialResults(
      widget.player,
      widget.games,
      official,
      tourIds: tourIds,
    );
    // Consultation pairs of the ChessEver tours of the listed games, read
    // only while the card is open, for the opponent rows.
    final opponentPairs = <String, ConsultationPairs>{};
    if (_active) {
      for (final game in filteredGames) {
        final id = consultationPairsTourIdForSummary(game);
        if (id == null || opponentPairs.containsKey(id)) continue;
        opponentPairs[id] = watchConsultationPairs(ref, id);
      }
    }
    final triggerAnchor =
        widget.openAbove ? Alignment.topLeft : Alignment.bottomLeft;
    final popoverAnchor =
        widget.openAbove ? Alignment.bottomLeft : Alignment.topLeft;

    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        childAnchor: triggerAnchor,
        popoverAnchor: popoverAnchor,
        spacing: const FPortalSpacing(6),
        hideRegion: FPopoverHideRegion.anywhere,
        popoverBuilder:
            (context, _) => MouseRegion(
              key: _popoverRegionKey,
              onEnter:
                  (_) => runAfterPointerEvent(() {
                    if (!mounted) return;
                    _hoveringPopover = true;
                    _openTimer?.cancel();
                    _dismissTimer?.cancel();
                  }),
              onExit:
                  (event) => runAfterPointerEvent(() {
                    if (!mounted) return;
                    _lastPointerPosition = event.position;
                    _hoveringPopover = false;
                    _scheduleDismiss();
                  }),
              child: _PlayerPreviewCard(
                player: widget.player,
                onOpenScoreCard:
                    widget.onOpenScoreCard == null
                        ? null
                        : () => _hideBeforeAction(widget.onOpenScoreCard!),
                games: filteredGames,
                inEvent: widget.inEvent,
                opponentPairs: opponentPairs,
                rounds: widget.rounds,
                officialResults: missing,
                isLoading: widget.isLoading,
                scrollController: _scrollController,
                onOpenOpponent:
                    (opponent) => _hideBeforeAction(
                      () => widget.onOpenOpponentInNewTab(opponent),
                    ),
                onOpenGame:
                    (game) => _hideBeforeAction(
                      () => widget.onOpenGameInNewTab(game),
                    ),
              ),
            ),
        child: MouseRegion(
          key: _triggerRegionKey,
          onEnter: (_) {
            if (scrollHoverSuppressed) return;
            runAfterPointerEvent(() {
              if (!mounted || scrollHoverSuppressed) return;
              _hoveringTrigger = true;
              _scheduleOpen();
            });
          },
          onHover: (_) {
            if (_hoveringTrigger || scrollHoverSuppressed) return;
            runAfterPointerEvent(() {
              if (!mounted || _hoveringTrigger || scrollHoverSuppressed) return;
              _hoveringTrigger = true;
              _scheduleOpen();
            });
          },
          onExit: (event) {
            if (!_hoveringTrigger && !_active) return;
            runAfterPointerEvent(() {
              if (!mounted) return;
              _lastPointerPosition = event.position;
              _hoveringTrigger = false;
              _scheduleDismiss();
            });
          },
          child: AnimatedContainer(
            key: const ValueKey<String>('player-hover-preview-trigger'),
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color:
                  _active
                      ? context.chessColors.accent.withValues(alpha: 0.18)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color:
                    _active
                        ? context.chessColors.accent.withValues(alpha: 0.50)
                        : Colors.transparent,
              ),
            ),
            child:
                widget.label ??
                Text(
                  widget.triggerLabel ?? widget.player.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      widget.textStyle ??
                      TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                ),
          ),
        ),
      ),
    );
  }
}

/// Verified missing outcomes only. Ambiguous rounds fail closed, and genuine
/// player games retain precedence even when they have no notation yet.
@visibleForTesting
List<OfficialRoundResult> playerHoverMissingOfficialResults(
  PlayerHoverPreviewIdentity player,
  List<TournamentGameSummary> games,
  List<OfficialRoundResults> rounds, {
  required List<String> tourIds,
}) {
  final scope = tourIds.toSet();
  final existing = playerHoverPreviewGames(player, games);
  final groups = <(String, String), List<OfficialRoundResults>>{};
  for (final round in rounds) {
    final tour = round.tourId;
    if (tour == null || !scope.contains(tour) || round.roundId.isEmpty) {
      continue;
    }
    groups.putIfAbsent((tour, round.roundId), () => []).add(round);
  }
  final output = <OfficialRoundResult>[];
  for (final entry in groups.entries) {
    if (entry.value.length != 1) continue;
    final round = entry.value.single;
    if (existing.any(
      (g) =>
          g.roundId == round.roundId &&
          (g.tourId.isEmpty || g.tourId == round.tourId),
    )) {
      continue;
    }
    final matches =
        round.results
            .where(
              (r) => officialResultMatchesPlayer(
                r,
                playerName: player.name,
                playerFideId: player.fideId,
              ),
            )
            .toList();
    if (matches.length != 1) continue;
    final result = matches.single;
    if (result.roundId != round.roundId ||
        result.tourId != round.tourId ||
        result.roundNumber != round.roundNumber) {
      continue;
    }
    output.add(result);
  }
  output.sort((a, b) => b.roundNumber.compareTo(a.roundNumber));
  return output;
}

/// Shared identity-safe, newest-round-first card and Board ordering.
List<TournamentGameSummary> playerHoverPreviewGames(
  PlayerHoverPreviewIdentity player,
  List<TournamentGameSummary> games,
) {
  final seen = <String>{};
  final filtered = [
    for (final game in games)
      if (_playerSide(player, game) != null && seen.add(game.id)) game,
  ];
  final indexed = filtered.indexed.toList(growable: false);
  final byRound = _byRound(filtered);
  indexed.sort((left, right) {
    final roundOrder = byRound(right.$2, left.$2);
    return roundOrder != 0 ? roundOrder : left.$1.compareTo(right.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

/// Numbered rounds by their number, then the stages of a knockout in the order
/// they were played: the "1" of "Semifinals | Game 1" is no round.
Comparator<Object> _byRound(Iterable<TournamentGameSummary> games) {
  final stages = roundStages(
    games,
    slug: (game) => game.roundSlug.trim(),
    playedAt:
        (game) =>
            timeNotDay(
              game.lastMoveTime,
              gameDay: game.gameDay,
              dateStart: game.startsAt,
            ) ??
            game.roundStartsAt ??
            game.lastMoveTime,
  );
  RoundStage? stageOf(Object row) {
    if (row is! TournamentGameSummary || row.roundSlug.trim().isEmpty) {
      return null;
    }
    final stage = stages[row.roundSlug.trim()]!;
    return stage.number == null ? stage : null;
  }

  List<int> parts(Object row) =>
      row is OfficialRoundResult
          ? [row.roundNumber]
          : _roundSortParts(row as TournamentGameSummary);
  return (left, right) {
    final stage = stageOf(left), otherStage = stageOf(right);
    if (stage != null && otherStage != null) return stage.compareTo(otherStage);
    if (stage != null || otherStage != null) return stage != null ? 1 : -1;
    return _compareRoundParts(parts(left), parts(right));
  };
}

List<int> _roundSortParts(TournamentGameSummary game) => [
  for (final match in RegExp(r'\d+').allMatches(_roundLabel(game)))
    int.parse(match.group(0)!),
];

int _compareRoundParts(List<int> left, List<int> right) {
  if (left.isEmpty || right.isEmpty) {
    if (left.isEmpty == right.isEmpty) return 0;
    return left.isEmpty ? -1 : 1;
  }
  final sharedLength = left.length < right.length ? left.length : right.length;
  for (var index = 0; index < sharedLength; index++) {
    final compared = left[index].compareTo(right[index]);
    if (compared != 0) return compared;
  }
  return left.length.compareTo(right.length);
}

class _PlayerPreviewCard extends StatelessWidget {
  const _PlayerPreviewCard({
    required this.player,
    required this.games,
    required this.rounds,
    required this.isLoading,
    required this.scrollController,
    required this.officialResults,
    this.onOpenScoreCard,
    required this.onOpenOpponent,
    required this.onOpenGame,
    this.opponentPairs = const <String, ConsultationPairs>{},
    this.inEvent = false,
  });

  final PlayerHoverPreviewIdentity player;
  final List<TournamentGameSummary> games;
  final bool inEvent;

  /// Consultation pairs by ChessEver tour id, for the opponent rows.
  final Map<String, ConsultationPairs> opponentPairs;
  final bool isLoading;
  final List<PlayerHoverRound> rounds;
  final ScrollController scrollController;
  final List<OfficialRoundResult> officialResults;
  final VoidCallback? onOpenScoreCard;
  final ValueChanged<PlayerHoverPreviewIdentity> onOpenOpponent;
  final ValueChanged<TournamentGameSummary> onOpenGame;

  @override
  Widget build(BuildContext context) {
    final roundLabels = playerHoverRoundLabels(rounds);
    final rows = <Object>[...games, ...officialResults];
    if (officialResults.isNotEmpty) {
      final byRound = _byRound(games);
      final indexed = rows.indexed.toList();
      indexed.sort((a, b) {
        final cmp = byRound(b.$2, a.$2);
        return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
      });
      rows
        ..clear()
        ..addAll(indexed.map((e) => e.$2));
    }
    final roundNames = {for (final round in rounds) round.id: round.name};
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const ValueKey<String>('player-hover-preview-card'),
        width: 420,
        decoration: BoxDecoration(
          color: context.chessColors.popup,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.chessColors.divider),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.48),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PlayerPreviewHeader(player: player, onOpenPlayer: onOpenScoreCard),
            Divider(
              height: 1,
              thickness: 1,
              color: context.chessColors.divider,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Row(
                children: [
                  Text(
                    'Games',
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  const Spacer(),
                  Text(
                    'Opponent · result',
                    style: TextStyle(
                      color: context.chessColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            if (isLoading && rows.isEmpty)
              const SizedBox(
                height: 92,
                child: Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: DesktopSpinner(strokeWidth: 2),
                  ),
                ),
              )
            else if (rows.isEmpty)
              SizedBox(
                height: 82,
                child: Center(
                  child: Text(
                    'No games available in this context.',
                    style: TextStyle(
                      color: context.chessColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: Scrollbar(
                  controller: scrollController,
                  thumbVisibility: rows.length > 4,
                  interactive: true,
                  thickness: 10,
                  radius: const Radius.circular(5),
                  child: ListView.separated(
                    key: const ValueKey<String>('player-hover-preview-scroll'),
                    controller: scrollController,
                    primary: false,
                    shrinkWrap: true,
                    physics: const DesktopScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: rows.length,
                    separatorBuilder:
                        (_, __) => Divider(
                          height: 1,
                          thickness: 1,
                          color: context.chessColors.divider,
                        ),
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      if (row is OfficialRoundResult) {
                        return OfficialPlayerResultRow(
                          key: ValueKey(('official', row.tourId, row.roundId)),
                          result: row,
                          compact: true,
                          roundLabel: roundLabels[row.roundId],
                          onOpenOpponent:
                              row.color == null
                                  ? null
                                  : () => onOpenOpponent(
                                    PlayerHoverPreviewIdentity(
                                      name: row.opponentName,
                                      fideId: int.tryParse(
                                        row.opponentFideId ?? '',
                                      ),
                                      federation: row.opponentFed ?? '',
                                      title: row.opponentTitle ?? '',
                                      rating: row.opponentRating?.round() ?? 0,
                                    ),
                                  ),
                        );
                      }
                      final game = row as TournamentGameSummary;
                      final side = _playerSide(player, game)!;
                      final opponent = _opponentFor(game, side);
                      final pairsTourId = consultationPairsTourIdForSummary(
                        game,
                      );
                      return _PreviewGameRow(
                        game: game,
                        opponentPair:
                            pairsTourId == null
                                ? null
                                : opponentPairs[pairsTourId]?.lookup(
                                  opponent.name,
                                ),
                        roundLabel: roundLabels[game.roundId],
                        roundName: roundNames[game.roundId],
                        opponent: opponent,
                        inEvent: inEvent,
                        playerIsWhite: side,
                        onOpenOpponent: () => onOpenOpponent(opponent),
                        onOpenGame: () => onOpenGame(game),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlayerHeaderAction extends StatelessWidget {
  const _PlayerHeaderAction({
    super.key,
    required this.onActivate,
    required this.child,
  });
  final VoidCallback? onActivate;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    enabled: onActivate != null,
    shortcuts: const <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
    },
    actions: <Type, Action<Intent>>{
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          onActivate?.call();
          return null;
        },
      ),
    },
    child: Semantics(
      button: true,
      enabled: onActivate != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onActivate,
        child: child,
      ),
    ),
  );
}

class _PlayerPreviewHeader extends StatelessWidget {
  const _PlayerPreviewHeader({
    required this.player,
    required this.onOpenPlayer,
  });

  final PlayerHoverPreviewIdentity player;
  final VoidCallback? onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final photoUrl = player.photoUrl?.trim();
    final ratingChange = player.ratingChange;
    final score = _scoreValue(player.pointsText);
    final pair = player.consultationPair;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ClickCursor(
            child: _PlayerHeaderAction(
              key: const ValueKey('player-hover-header-avatar'),
              onActivate: onOpenPlayer,
              child: PlayerInitialsAvatarCompact(
                photoUrl: photoUrl?.isEmpty == true ? null : photoUrl,
                initials:
                    pair != null
                        ? pair.members.first.initials
                        : _initials(player.name),
                size: 48,
                borderRadius: 8,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pair != null)
                  // A consultation pair: one member a line, each with their
                  // own flag and title; either name opens the pair's card.
                  DesktopConsultationPairLines(
                    key: const ValueKey<String>('player-hover-header-pair'),
                    pair: pair,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                    titleStyle: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                    flag: const ConsultationPairFlagSize(width: 20, height: 14),
                    onTapMember:
                        onOpenPlayer == null ? null : (_) => onOpenPlayer!(),
                  )
                else
                  Row(
                    children: [
                      BackfilledFederationFlag(
                        federation: player.federation,
                        fideId: player.fideId,
                        playerName: player.name,
                        width: 20,
                        height: 14,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(width: 7),
                      if (player.title.trim().isNotEmpty) ...[
                        Text(
                          player.title.trim(),
                          style: TextStyle(
                            color: context.chessColors.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ClickCursor(
                            child: _PlayerHeaderAction(
                              key: const ValueKey<String>(
                                'player-hover-header-name',
                              ),
                              onActivate: onOpenPlayer,
                              child: Text(
                                player.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (player.rating > 0 || ratingChange != null) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      if (player.rating > 0)
                        Text(
                          '${player.rating}',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      if (ratingChange != null && ratingChange != 0) ...[
                        const SizedBox(width: 7),
                        Icon(
                          ratingChange > 0
                              ? Icons.trending_up_rounded
                              : Icons.trending_down_rounded,
                          size: 14,
                          color:
                              ratingChange > 0
                                  ? context.chessColors.statusGreen
                                  : context.chessColors.error,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          ratingChange > 0 ? '+$ratingChange' : '$ratingChange',
                          style: TextStyle(
                            color:
                                ratingChange > 0
                                    ? context.chessColors.statusGreen
                                    : context.chessColors.error,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (score != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Score $score',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewGameRow extends ConsumerWidget {
  const _PreviewGameRow({
    required this.game,
    this.roundLabel,
    this.roundName,
    required this.opponent,
    required this.playerIsWhite,
    required this.onOpenOpponent,
    required this.onOpenGame,
    this.opponentPair,
    this.inEvent = false,
  });

  final TournamentGameSummary game;
  final bool inEvent;
  final PlayerHoverPreviewIdentity opponent;

  /// The opponent side is a consultation pair: its members, each with their
  /// own flag and title, replace the one name. Either member opens the
  /// opponent as the name does.
  final ConsultationPair? opponentPair;
  final String? roundLabel;
  final String? roundName;
  final bool playerIsWhite;
  final VoidCallback onOpenOpponent;
  final VoidCallback onOpenGame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = _resultFor(game.status, playerIsWhite);
    // Shown only: the opponent opened from here keeps the FIDE rating.
    final opponentRating =
        inEvent
            ? watchEventRating(
              ref,
              tourId: game.tourId,
              roundId: game.roundId,
              gameId: game.id,
              fideId: opponent.fideId,
              name: opponent.name,
              fide: opponent.rating,
            )
            : opponent.rating;
    final fullName =
        roundName ??
        (game.roundName.isNotEmpty ? game.roundName : game.roundLabel);
    final explicit = explicitPlayerHoverRoundNumber(fullName);
    final numeric = RegExp(
      r'^(?:round\s*|r\s*)?\d+(?:\.\d+)*$',
      caseSensitive: false,
    );
    final hasNumericSource = numeric.hasMatch(fullName.trim());
    // Without the complete event schedule, named rounds remain unknown.
    // Never infer a number from a match's digits, round ID or player subset.
    final round =
        hasNumericSource && numeric.hasMatch(game.roundLabel.trim())
            ? game.roundLabel
            : hasNumericSource && explicit == null
            ? fullName
            : roundLabel ?? (explicit == null ? 'R?' : 'R$explicit');
    final description = fullName.isEmpty ? 'Round unavailable' : fullName;
    final tooltip =
        !hasNumericSource && roundLabel != null
            ? '$description\n$round is inferred event order, not an official round number.'
            : description;
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: DesktopTooltip(
                key: ValueKey<String>('game-round-tooltip-${game.id}'),
                message: tooltip,
                child: Semantics(
                  label: '$round: $tooltip',
                  excludeSemantics: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      key: ValueKey<String>('game-round-${game.id}'),
                      round,
                      maxLines: 1,
                      softWrap: false,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            ClickCursor(
              child: GestureDetector(
                key: ValueKey<String>('game-result-${game.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: onOpenGame,
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: result.background,
                    border: Border.all(color: result.border),
                  ),
                  child: Text(
                    result.glyph,
                    style: TextStyle(
                      color: result.foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (opponentPair != null)
              Flexible(
                fit: FlexFit.loose,
                child: DesktopConsultationPairName(
                  key: ValueKey<String>('opponent-pair-${game.id}'),
                  pair: opponentPair!,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  titleStyle: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                  flag: const ConsultationPairFlagSize(width: 20, height: 14),
                  onTapMember: (_) => onOpenOpponent(),
                ),
              )
            else ...[
              BackfilledFederationFlag(
                federation: opponent.federation,
                fideId: opponent.fideId,
                playerName: opponent.name,
                width: 20,
                height: 14,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(width: 7),
              if (opponent.title.trim().isNotEmpty) ...[
                Text(
                  opponent.title,
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                fit: FlexFit.loose,
                child: ClickCursor(
                  child: GestureDetector(
                    key: ValueKey<String>('opponent-name-${game.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpenOpponent,
                    child: Text(
                      opponent.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (opponentRating > 0) ...[
              const SizedBox(width: 6),
              Text(
                key: ValueKey<String>('opponent-rating-${game.id}'),
                '$opponentRating',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 11,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

bool? _playerSide(
  PlayerHoverPreviewIdentity player,
  TournamentGameSummary game,
) {
  final fideId = player.fideId;
  final name = _normalizedName(player.name);
  if (name.isEmpty) return null;

  if (fideId != null) {
    if (game.whiteFideId == fideId) return true;
    if (game.blackFideId == fideId) return false;
    if (game.whiteFideId == null && _normalizedName(game.whitePlayer) == name) {
      return true;
    }
    if (game.blackFideId == null && _normalizedName(game.blackPlayer) == name) {
      return false;
    }
    return null;
  }

  if (_normalizedName(game.whitePlayer) == name) return true;
  if (_normalizedName(game.blackPlayer) == name) return false;
  return null;
}

PlayerHoverPreviewIdentity _opponentFor(
  TournamentGameSummary game,
  bool playerIsWhite,
) {
  return playerIsWhite
      ? PlayerHoverPreviewIdentity(
        name: game.blackPlayer,
        federation: game.blackFederation,
        title: game.blackTitle,
        rating: game.blackRating,
        fideId: game.blackFideId,
      )
      : PlayerHoverPreviewIdentity(
        name: game.whitePlayer,
        federation: game.whiteFederation,
        title: game.whiteTitle,
        rating: game.whiteRating,
        fideId: game.whiteFideId,
      );
}

String _normalizedName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String? _scoreValue(String? pointsText) {
  final value = pointsText?.trim() ?? '';
  if (value.isEmpty) return null;
  final score = value.split('/').first.trim();
  return score.isEmpty ? null : score;
}

String _roundLabel(TournamentGameSummary game) {
  final explicit = game.roundLabel.trim();
  if (explicit.isNotEmpty) return explicit;
  final source =
      game.roundSlug.trim().isNotEmpty ? game.roundSlug : game.roundId;
  final match = RegExp(r'(\d+)').firstMatch(source);
  return match?.group(1) ?? '–';
}

({String glyph, Color background, Color border, Color foreground}) _resultFor(
  GameStatus status,
  bool playerIsWhite,
) {
  final score = switch (status) {
    GameStatus.whiteWins => playerIsWhite ? '1' : '0',
    GameStatus.blackWins => playerIsWhite ? '0' : '1',
    GameStatus.draw => '½',
    GameStatus.bothLost => '0',
    GameStatus.ongoing => '•',
    GameStatus.unknown => '–',
  };
  if (playerIsWhite) {
    return (
      glyph: score,
      background: kWhiteColor,
      border: kWhiteColor,
      foreground: kBlackColor,
    );
  }
  return (
    glyph: score,
    background: kBlackColor,
    border: kWhiteColor.withValues(alpha: 0.28),
    foreground: kWhiteColor,
  );
}

String _initials(String name) {
  final parts =
      name
          .trim()
          .split(RegExp(r'[\s,]+'))
          .where((part) => part.isNotEmpty)
          .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final value = parts.first;
    final end = value.length > 2 ? 2 : value.length;
    return value.substring(0, end).toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}
