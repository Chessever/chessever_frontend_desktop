import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/desktop_like_actions.dart';
import 'package:chessever/desktop/services/likes/community_likes_models.dart'
    show compactLikeCount;
import 'package:chessever/desktop/state/game_like_count.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/phone_notation_footer.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/repository/liked_games/liked_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';

final _boardGameLikedProvider = Provider.autoDispose
    .family<bool, (String, String?)>((ref, ids) {
      final (likeId, legacyLikeId) = ids;
      return ref.watch(isGameLikedProvider(likeId)) ||
          (legacyLikeId != null &&
              ref.watch(isGameLikedProvider(legacyLikeId)));
    });

/// Like for the game on the board, the phone's notation Like button on
/// desktop and the web port.
///
/// The first action in desktop replay. The heart fills red on like.
/// Positive community counts below 100 sit inside the heart;
/// counts from 100 sit beside it. Unknown and zero counts show only the heart.
/// Guests are asked to sign in first on desktop and the web port alike
/// (see [toggleDesktopGameLike]).
class DesktopBoardLikeButton extends ConsumerStatefulWidget {
  const DesktopBoardLikeButton({
    super.key,
    required this.game,
    this.phoneFooter = false,
  });

  final GamesTourModel game;

  /// The phone game's labelled Like under the notation, as the phone app
  /// draws it beside Report. Same like, count and sign-in rules.
  final bool phoneFooter;

  @override
  ConsumerState<DesktopBoardLikeButton> createState() =>
      _DesktopBoardLikeButtonState();
}

class _DesktopBoardLikeButtonState extends ConsumerState<DesktopBoardLikeButton>
    with DeferredPointerStateMixin<DesktopBoardLikeButton> {
  bool _hovered = false;
  bool _busy = false;

  /// Bumped whenever the liked state flips, here or anywhere else (a card's
  /// context menu, My Likes). Each bump replays the heart's spring.
  int _pops = 0;
  double _popFrom = 1;

  String? get _legacyLikeId {
    final game = widget.game;
    return game.source == GameSource.gamebase && game.gameId != game.likeId
        ? game.gameId
        : null;
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final game = widget.game;
    final legacyLikeId = _legacyLikeId;
    setState(() => _busy = true);
    try {
      final result = await toggleDesktopGameLike(
        context: context,
        ref: ref,
        game: game,
        legacyLikeId: legacyLikeId,
      );
      // The count is the server's; re-read it once the write has landed.
      if (result != null && mounted) {
        ref.invalidate(desktopGameLikeCountProvider(game.likeId));
        if (legacyLikeId != null) {
          ref.invalidate(desktopGameLikeCountProvider(legacyLikeId));
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final likeId = widget.game.likeId;
    final legacyLikeId = _legacyLikeId;
    final likedProvider = _boardGameLikedProvider((likeId, legacyLikeId));
    ref.listen<bool>(likedProvider, (previous, next) {
      if (previous == null || previous == next) return;
      setState(() {
        _pops++;
        // A like springs the heart in from small; an unlike only gives way.
        _popFrom = next ? 0.45 : 0.8;
      });
    });
    final liked = ref.watch(likedProvider);
    final count = ref.watch(desktopGameLikeCountProvider(likeId)).valueOrNull;
    final likes =
        count == 0 && legacyLikeId != null
            ? ref.watch(desktopGameLikeCountProvider(legacyLikeId)).valueOrNull
            : count;
    final showCount = likes != null && likes > 0;
    final countLabel = showCount ? compactLikeCount(likes) : null;
    final countInside = showCount && likes < 100;
    final countAdjacent = showCount && !countInside;

    if (widget.phoneFooter) {
      return _phoneFooterButton(liked: liked, likes: showCount ? likes : null);
    }

    final tooltip = [
      liked ? 'Liked. Click to remove from My Likes' : 'Like this game',
      if (showCount) likes == 1 ? '1 like' : '$likes likes',
    ].join('  •  ');

    return FTheme(
      data: context.chessColors.forui,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: 'Like this game',
        toggled: liked,
        enabled: !_busy,
        onTap: _busy ? null : _toggle,
        value: showCount ? (likes == 1 ? '1 like' : '$likes likes') : null,
        child: ClickCursor(
          child: FTappable.static(
            behavior: HitTestBehavior.opaque,
            onHoverChange:
                (hovered) =>
                    setStateAfterPointerEvent(() => _hovered = hovered),
            onPress: _busy ? null : _toggle,
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            child: ExcludeFocus(
              child: DesktopTooltip(
                message: tooltip,
                child: AnimatedContainer(
                  key: const ValueKey('board-like-button'),
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOut,
                  height: 40,
                  constraints: const BoxConstraints(minWidth: 46),
                  padding: EdgeInsets.symmetric(
                    horizontal: countAdjacent ? 8 : 0,
                  ),
                  decoration: BoxDecoration(
                    color:
                        liked
                            ? context.chessColors.error.withValues(alpha: .10)
                            : _hovered
                            ? (context.chessColors.isLight
                                ? context.chessColors.hover
                                : const Color(0xFF30343A))
                            : (context.chessColors.isLight
                                ? context.chessColors.panel
                                : const Color(0xFF24262A)),
                    border: Border.all(
                      color:
                          liked || _hovered
                              ? context.chessColors.error.withValues(alpha: .55)
                              : (context.chessColors.isLight
                                  ? context.chessColors.divider
                                  : const Color(0xFF35373E)),
                    ),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SingleMotionBuilder(
                        key: ValueKey(_pops),
                        motion: DesktopMotion.select,
                        from: _pops == 0 ? 1 : _popFrom,
                        value: 1,
                        // Filtered while the pop runs so the settle's sub-pixel
                        // tail glides (flutter#149652); crisp vectors at rest.
                        builder:
                            (context, scale, child) => Transform.scale(
                              scale: scale,
                              filterQuality:
                                  (scale - 1).abs() < 0.0005
                                      ? null
                                      : FilterQuality.medium,
                              child: child,
                            ),
                        child: SizedBox.square(
                          dimension: 32,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Icon(
                                liked
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: countInside ? 30 : 19,
                                color:
                                    liked || _hovered
                                        ? context.chessColors.error
                                        : (context.chessColors.isLight
                                            ? context.chessColors.secondary
                                            : const Color(0xFFD8DCE2)),
                              ),
                              if (countInside)
                                ExcludeSemantics(
                                  child: Transform.translate(
                                    offset: const Offset(0, 1),
                                    child: Text(
                                      countLabel!,
                                      style: TextStyle(
                                        color:
                                            liked
                                                ? context.chessColors.background
                                                : context
                                                    .chessColors
                                                    .foreground,
                                        fontSize: 10,
                                        height: 1,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (countAdjacent) ...[
                        const SizedBox(width: 4),
                        TweenAnimationBuilder<Color?>(
                          tween: ColorTween(
                            end:
                                liked || _hovered
                                    ? context.chessColors.foreground
                                    : context.chessColors.secondary,
                          ),
                          duration: const Duration(milliseconds: 140),
                          curve: Curves.easeOut,
                          builder:
                              (context, color, _) => Text(
                                countLabel!,
                                style: TextStyle(
                                  color: color,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _phoneFooterButton({required bool liked, required int? likes}) {
    final countLabel = likes == null ? null : compactLikeCount(likes);
    return PhoneNotationFooterButton(
      key: const ValueKey('board-like-button'),
      // Null while the like is being saved, so a second tap cannot undo it
      // before the first lands.
      onTap: _busy ? null : _toggle,
      label: liked ? 'Liked' : 'Like',
      toggled: liked,
      semanticsLabel: [
        liked ? 'Liked. Tap to unlike' : 'Like this game',
        if (likes != null) likes == 1 ? '1 like' : '$likes likes',
      ].join('. '),
      borderColor:
          liked ? context.chessColors.error.withValues(alpha: 0.55) : null,
      icon: AnimatedOpacity(
        opacity: _busy ? .55 : 1,
        duration: const Duration(milliseconds: 120),
        child: SingleMotionBuilder(
          key: ValueKey(_pops),
          motion: DesktopMotion.select,
          from: _pops == 0 ? 1 : _popFrom,
          value: 1,
          builder:
              (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
          child:
              countLabel != null
                  ? PhoneLikeCountHeart(
                    label: countLabel,
                    fill: liked ? context.chessColors.error : null,
                  )
                  : Icon(
                    liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 19,
                    color: context.chessColors.error,
                  ),
        ),
      ),
    );
  }
}
