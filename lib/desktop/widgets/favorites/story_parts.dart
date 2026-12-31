import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_endgame_board_overlay.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// The ground of a player's card. The same player always has the same one,
/// here and on the phone (`story_face.dart` there); neighbours differ a
/// little, and the photos bring the color.
Color storyTone(BuildContext context, int? fideId) {
  const tones = [
    Color(0xFF1C2A33),
    Color(0xFF2B2620),
    Color(0xFF33201F),
    Color(0xFF182840),
    Color(0xFF2A3230),
    Color(0xFF2A3344),
    Color(0xFF262629),
  ];
  final tone = tones[(fideId ?? 0).abs() % tones.length];
  final colors = context.chessColors;
  return colors.isLight
      ? Color.alphaBlend(tone.withValues(alpha: .13), colors.panel)
      : Color.lerp(tone, const Color(0xFF1A1A1C), .5)!;
}

/// The ground of a player who is not followed yet.
Color storyMutedTone(BuildContext context) => context.chessColors.raised;

/// "Plays again at 5:02 AM", "Plays again on Friday", "Plays again January 4".
/// Null once that time has come.
String? storyNextRound(BuildContext context, DateTime? next, DateTime now) {
  if (next == null || !next.isAfter(now)) return null;
  if (next.difference(now).inHours < 20) {
    final clock =
        MediaQuery.alwaysUse24HourFormatOf(context) ? 'HH:mm' : 'h:mm\u00A0a';
    return 'Plays again at ${DateFormat(clock).format(next)}';
  }
  final days =
      DateTime.utc(
        next.year,
        next.month,
        next.day,
      ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return days < 7
      ? 'Plays again on ${DateFormat('EEEE').format(next)}'
      : 'Plays again ${storyDate(next, now)}';
}

/// The quiet line under a player's news.
String? storyDetail(BuildContext context, FavoriteStory story, DateTime now) =>
    story.line.saysNextRound
        ? storyNextRound(context, story.nextRound, now)
        : story.line.detail;

/// "Round 13", "Semifinals, game 4". Empty for a round whose slug says
/// nothing a reader would understand; a slug itself is never shown.
String storyRoundName(GamesTourModel game) {
  final slug = (game.roundSlug ?? '').toLowerCase();
  final match = RegExp(
    r'^(?:(round|game)-?(\d+)|'
    r'(quarter|semi|grand)?-?(finals?)|round-of-(\d+))'
    r'(?:-(game|tie-?break|leg)s?-?(\d+)?)?(?:-.*)?$',
  ).firstMatch(slug);
  if (match == null) return '';
  final stage =
      match[1] != null
          ? '${match[1] == 'game' ? 'Game' : 'Round'} ${match[2]}'
          : match[5] != null
          ? 'Round of ${match[5]}'
          : switch (match[3]) {
            'quarter' => 'Quarterfinal',
            'semi' => 'Semifinal',
            _ => 'Final',
          };
  final part = match[6];
  if (part == null) return stage;
  final name = part.startsWith('tie') ? 'tie-break' : part;
  return '$stage, $name${match[7] == null ? '' : ' ${match[7]}'}';
}

/// "World Blitz, semifinal, game 4".
String storyEventLine(StoryGame story) {
  final round = storyRoundName(story.game);
  if (story.eventName.isEmpty) return round;
  if (round.isEmpty) return story.eventName;
  return '${story.eventName}, ${round[0].toLowerCase()}${round.substring(1)}';
}

/// Text that is never cut inside its lines: it gets a little smaller when it
/// does not fit, no word is broken in two, and the lines come out about
/// equally long.
class BalancedText extends StatelessWidget {
  const BalancedText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 3,
    this.minScale = .7,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final double minScale;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );
        TextStyle sized(double scale) =>
            style.copyWith(fontSize: style.fontSize! * scale);
        double widestWord(TextStyle style) =>
            text.split(' ').fold(0, (widest, word) {
              painter
                ..text = TextSpan(text: word, style: style)
                ..layout();
              return math.max(widest, painter.width);
            });
        ({int lines, double height}) lay(TextStyle style, double width) {
          painter
            ..text = TextSpan(text: text, style: style)
            ..layout(maxWidth: width);
          return (
            lines: painter.computeLineMetrics().length,
            height: painter.height,
          );
        }

        var scale = 1.0;
        var chosen = style;
        var word = widestWord(chosen);
        var laid = lay(chosen, box.maxWidth);
        while ((scale > minScale &&
                (laid.lines > maxLines || laid.height > box.maxHeight)) ||
            (scale > .5 && word > box.maxWidth)) {
          scale -= .05;
          chosen = sized(scale);
          word = widestWord(chosen);
          laid = lay(chosen, box.maxWidth);
        }
        var width = box.maxWidth;
        if (laid.lines > 1) {
          var low = word;
          var high = box.maxWidth;
          while (high - low > 2) {
            final middle = (low + high) / 2;
            if (lay(chosen, middle).lines > laid.lines) {
              low = middle;
            } else {
              high = middle;
            }
          }
          width = math.min(box.maxWidth, high + 1);
        }
        painter.dispose();
        return SizedBox(
          width: width,
          child: Text(
            text,
            style: chosen,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }
}

bool _hasFlag(String? federation) {
  final value = federation?.trim() ?? '';
  return value.isNotEmpty && !CountryUtils.isWithoutCountry(value);
}

/// The flag, then "Magnus **Carlsen** 2804", the rating where it fits.
class StoryName extends StatelessWidget {
  const StoryName({
    super.key,
    required this.player,
    this.size = 14,
    this.muted = false,
  });

  final StoryPlayer player;
  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final quiet = muted ? colors.metadata : colors.secondary;
    final style = TextStyle(fontSize: size, height: 1.3, color: quiet);
    final last = TextSpan(
      text: player.last,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: muted ? quiet : colors.foreground,
      ),
    );
    final name = [
      if (player.first.isNotEmpty) TextSpan(text: '${player.first} '),
      last,
    ];
    return Row(
      children: [
        if (_hasFlag(player.federation)) ...[
          FederationFlag(
            federation: player.federation,
            width: 18,
            height: 13,
            borderRadius: BorderRadius.circular(2),
          ),
          SizedBox(width: size / 2),
        ],
        Flexible(
          child: _FittingName(
            whole: [
              if (player.rating > 0)
                TextSpan(
                  children: [
                    ...name,
                    TextSpan(
                      text: '  ${player.rating}',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              TextSpan(children: name),
            ],
            short: last,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// The first of [whole] that fits, or the surname alone.
class _FittingName extends StatelessWidget {
  const _FittingName({
    required this.whole,
    required this.short,
    required this.style,
  });

  final List<TextSpan> whole;
  final TextSpan short;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      final base = DefaultTextStyle.of(context).style.merge(style);
      TextSpan? fits;
      for (final span in whole) {
        painter
          ..text = TextSpan(style: base, children: [span])
          ..layout(maxWidth: box.maxWidth);
        if (painter.didExceedMaxLines) continue;
        fits = span;
        break;
      }
      painter.dispose();
      final cut = fits == null;
      final text = Text.rich(fits ?? short, style: style, maxLines: 1);
      return cut
          ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: text,
          )
          : text;
    },
  );
}

/// A player's portrait, filling its box from the top of the head; their first
/// name set as a name card when there is no photo.
class StoryPhoto extends ConsumerWidget {
  const StoryPhoto({super.key, required this.player, this.muted = false});

  final StoryPlayer player;

  /// Without color: a player who is not followed yet.
  final bool muted;

  /// The photo whole and at its own size. The shared link is a 300-pixel
  /// square, which a face this large would blur and crop at the forehead.
  static String _whole(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.contains('/render/image/')) return url;
    return uri
        .replace(
          queryParameters: {
            'width': '480',
            'height': '600',
            'resize': 'contain',
            'quality': '80',
          },
        )
        .toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plate = _NamePlate(player: player, muted: muted);
    final found = ref.watch(playerPhotoProvider(player.fideId));
    // The name stands in for a photo that is not there, not for one that is
    // still on its way.
    if (found.isLoading && !found.hasValue) return const SizedBox.expand();
    final url = found.valueOrNull;
    if (url == null || url.isEmpty) return plate;
    final photo = LayoutBuilder(
      builder: (context, box) {
        final pixels =
            (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil();
        return CachedNetworkImage(
          imageUrl:
              pixels <= 192 ? fidePhotoRendition(url, pixels)! : _whole(url),
          width: box.maxWidth,
          height: box.maxHeight,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
          // Unasked, the photo server sends a large face as a PNG of half a
          // megabyte; as WebP it is a fifteenth of that.
          httpHeaders: const {'Accept': 'image/webp,image/*;q=0.8'},
          fadeInDuration: const Duration(milliseconds: 160),
          fadeOutDuration: Duration.zero,
          placeholder: (_, _) => const SizedBox.expand(),
          errorWidget: (_, _, _) => plate,
          imageBuilder:
              (context, image) =>
                  _SharpPhoto(image: image, pixels: pixels, size: box.biggest),
        );
      },
    );
    if (!muted) return photo;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix([
        .2126, .7152, .0722, 0, 0, //
        .2126, .7152, .0722, 0, 0, //
        .2126, .7152, .0722, 0, 0, //
        0, 0, 0, .78, 0,
      ]),
      child: photo,
    );
  }
}

/// A photo as large as its own pixels allow: some players only have an old
/// thumbnail, which stays small and sharp on the card's ground.
class _SharpPhoto extends StatefulWidget {
  const _SharpPhoto({
    required this.image,
    required this.pixels,
    required this.size,
  });

  final ImageProvider image;

  /// How wide the card shows it, in the screen's own pixels.
  final int pixels;
  final Size size;

  @override
  State<_SharpPhoto> createState() => _SharpPhotoState();
}

class _SharpPhotoState extends State<_SharpPhoto> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final width = info.image.width;
    info.dispose();
    if (width == _width) return;
    // The image is loaded already, so this can come while the card builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _width = width);
    });
  }, onError: (_, _) {});
  int? _width;

  void _listen() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(_SharpPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _listen();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _width;
    final Size(width: across, height: tall) = widget.size;
    Widget photo(double width, double height) => Image(
      image: widget.image,
      width: width,
      height: height,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      excludeFromSemantics: true,
    );
    if (across < 100 || (width != null && width * 3.4 >= widget.pixels)) {
      return photo(across, tall);
    }
    if (width == null) return const SizedBox.expand();
    final side = math.min(across, tall) * .62;
    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: photo(side, side),
      ),
    );
  }
}

class _NamePlate extends StatelessWidget {
  const _NamePlate({required this.player, required this.muted});

  final StoryPlayer player;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    unawaited(loadPremiumSerif());
    final ink = context.chessColors.foreground;
    final said = player.first.isEmpty ? player.last : player.first;
    final word = said
        .split(RegExp(r'\s+'))
        .firstWhere(
          (w) => w.replaceAll('.', '').length > 1,
          orElse: () => said,
        );
    return ExcludeSemantics(
      child: ColoredBox(
        color:
            muted
                ? Colors.transparent
                : // The card's own ground, a step apart from the words.
                Color.alphaBlend(
                  ink.withValues(alpha: .05),
                  storyTone(context, player.fideId),
                ),
        child: LayoutBuilder(
          builder:
              (context, box) => Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: box.maxWidth * .09),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      word,
                      maxLines: 1,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamily: 'InstrumentSerif',
                        fontSize: math.min(box.maxWidth, box.maxHeight) * .4,
                        height: 1,
                        letterSpacing: -.5,
                        color:
                            muted
                                ? context.chessColors.metadata
                                : ink.withValues(alpha: .7),
                      ),
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
  }
}

/// One game in the performance card's circle: white or black for the pieces,
/// the score inside; a dot while it is being played.
class StoryScore extends StatelessWidget {
  const StoryScore({super.key, required this.game, required this.size});

  final StoryGame game;
  final double size;

  @override
  Widget build(BuildContext context) {
    final score = game.score;
    final ink = game.isWhite ? Colors.black : Colors.white;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: game.isWhite ? Colors.white : Colors.black,
        border: Border.all(
          color: ink.withValues(alpha: game.isWhite ? .16 : .36),
        ),
      ),
      child:
          score.isEmpty
              ? DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: kPrimaryColor,
                ),
                child: SizedBox.square(dimension: size * .38),
              )
              : Text(
                score,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * .5,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
    );
  }
}

/// A player's games, oldest first, on one line where they fit. Pointing at one shows it
/// ([onPeek], null when the pointer leaves), a click opens it.
class StoryScores extends StatelessWidget {
  const StoryScores({
    super.key,
    required this.games,
    required this.onPeek,
    required this.onOpen,
    this.peeked,
    this.maxSize = 27,
  });

  final List<StoryGame> games;
  final int? peeked;
  final ValueChanged<int?> onPeek;
  final ValueChanged<StoryGame> onOpen;
  final double maxSize;

  static const _gap = 3.0;

  /// Below this they go on two lines.
  static const _smallest = 17.0;

  static String label(StoryGame game) {
    final verb = switch (game.result) {
      StoryResult.win => 'Won against',
      StoryResult.draw => 'Drew against',
      StoryResult.loss => 'Lost against',
      null => 'Playing',
    };
    return '$verb ${storySurname(game.opponent.name)}';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      double sizeFor(int count) =>
          math.min(maxSize, (box.maxWidth - _gap * (count - 1)) / count);
      var row = math.max(games.length, 8);
      // Two lines about equally long, never one game alone.
      if (sizeFor(row) < _smallest) row = (games.length + 1) ~/ 2;
      final size = sizeFor(math.max(row, 8));
      return MouseRegion(
        onExit: (_) => onPeek(null),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var from = 0; from < games.length; from += row)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (
                    var i = from;
                    i < math.min(from + row, games.length);
                    i++
                  )
                    _score(i, size, last: i == from + row - 1),
                ],
              ),
          ],
        ),
      );
    },
  );

  Widget _score(int index, double size, {required bool last}) {
    final game = games[index];
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onPeek(index),
      child: Semantics(
        button: true,
        label: label(game),
        excludeSemantics: true,
        onTap: () => onOpen(game),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(game),
          child: Padding(
            padding: EdgeInsets.only(
              top: 6,
              bottom: 6,
              right: last || index == games.length - 1 ? 0 : _gap,
            ),
            child: AnimatedScale(
              scale: peeked == index ? 1.22 : 1,
              duration: const Duration(milliseconds: 110),
              child: StoryScore(game: game, size: size),
            ),
          ),
        ),
      ),
    );
  }
}

/// One side of a game beside its board: flag, title, name, rating, and what
/// belongs at the end of the line.
class StoryPlayerLine extends StatelessWidget {
  const StoryPlayerLine({
    super.key,
    required this.player,
    this.size = 14,
    this.trailing,
  });

  final PlayerCard player;
  final double size;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final federation = player.federation;
    final name = StoryPlayer(
      name: player.name,
      fideId: player.fideId,
      federation: federation,
    );
    return Row(
      children: [
        if (_hasFlag(federation)) ...[
          FederationFlag(
            federation: federation,
            width: 18,
            height: 13,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(width: 8),
        ],
        if (player.title.isNotEmpty) ...[
          DesktopPlainPlayerTitle(title: player.title, color: colors.accent),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: _FittingName(
                  whole: [TextSpan(text: name.fullName)],
                  short: TextSpan(text: name.last),
                  style: TextStyle(
                    fontSize: size,
                    fontWeight: FontWeight.w600,
                    color: colors.foreground,
                  ),
                ),
              ),
              if (player.rating > 0) ...[
                const SizedBox(width: 7),
                Text(
                  '${player.rating}',
                  style: TextStyle(
                    fontSize: size,
                    color: colors.secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// A position from the followed player's side, in the reader's own board.
class StoryBoard extends ConsumerWidget {
  const StoryBoard({
    super.key,
    required this.game,
    required this.size,
    this.fen,
    this.lastMove,
    this.isEnd = true,
  });

  final StoryGame game;
  final double size;

  /// Another position of the game than its last one.
  final String? fen;
  final Move? lastMove;
  final bool isEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = game.game;
    return DesktopEndgameBoard(
      size: size,
      fen: fen ?? g.fen ?? kInitialFEN,
      orientation: game.isWhite ? Side.white : Side.black,
      status: isEnd ? g.effectiveGameStatus : GameStatus.ongoing,
      settings:
          ref.watch(boardSettingsProviderNew).valueOrNull ??
          const BoardSettingsNew(),
      lastMove: fen == null ? _moveOf(g.lastMove) : lastMove,
    );
  }
}

/// Null for a game before its first move, which has none ([Move.parse] throws
/// on an empty text).
Move? _moveOf(String? uci) =>
    uci == null || uci.length < 4 ? null : Move.parse(uci);

/// One side's clock, running while it is that side's move.
class StoryClock extends StatelessWidget {
  const StoryClock({super.key, required this.game, required this.isWhite});

  final StoryGame game;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final g = game.game;
    final onMove =
        game.result == null &&
        g.activePlayer == (isWhite ? Side.white : Side.black);
    final colors = context.chessColors;
    return AtomicCountdownText(
      clockSeconds: isWhite ? g.whiteClockSeconds : g.blackClockSeconds,
      clockCentiseconds:
          isWhite ? g.whiteClockCentiseconds : g.blackClockCentiseconds,
      lastMoveTime: g.lastMoveTime,
      isActive: onMove,
      style: TextStyle(
        fontSize: 16,
        fontWeight: onMove ? FontWeight.w700 : FontWeight.w500,
        color: onMove ? colors.foreground : colors.secondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The way into a game being played.
class StoryWatchButton extends StatelessWidget {
  const StoryWatchButton({super.key, required this.onPress, this.height = 42});

  final VoidCallback onPress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DesktopKeyboardAction(
      label: 'Watch the game',
      focusRingRadius: 8,
      onPress: onPress,
      child: ClickCursor(
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.accent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Watch',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.isLight ? Colors.white : const Color(0xFF04161D),
            ),
          ),
        ),
      ),
    );
  }
}

/// Follows a followed player's game while it is played: the moves, and how
/// the position reads for them in words.
///
/// The words come from what is already known about the position; no engine
/// starts for them.
class LiveStory extends ConsumerStatefulWidget {
  const LiveStory({
    super.key,
    required this.game,
    required this.batch,
    required this.active,
    required this.builder,
  });

  final StoryGame game;
  final LiveGamesBatchKey batch;

  /// Whether the page is on screen; otherwise nothing is followed.
  final bool active;
  final Widget Function(BuildContext context, StoryGame game, String text)
  builder;

  @override
  ConsumerState<LiveStory> createState() => _LiveStoryState();
}

class _LiveStoryState extends ConsumerState<LiveStory> {
  /// Kept while the next position's is on its way, so the words do not blink.
  double? _pawns;

  @override
  void didUpdateWidget(LiveStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.game.gameId != widget.game.game.gameId) _pawns = null;
  }

  @override
  Widget build(BuildContext context) {
    final game = StoryGame(
      game: watchLiveGame(
        ref,
        widget.game.game,
        batchKey: widget.batch,
        streamEnabled: widget.active,
      ),
      isWhite: widget.game.isWhite,
    );
    final result = game.result;
    return widget.builder(
      context,
      game,
      result != null
          ? '${storyVerb(result)} ${storySurname(game.opponent.name)}'
          : liveStoryText(game, _evaluation(game.game)),
    );
  }

  double? _evaluation(GamesTourModel game) {
    final fen = game.fen ?? '';
    if (fen.isEmpty) return _pawns = null;
    rememberGameCardPgnEval(fen: fen, pgn: game.pgn);
    final line =
        ref
            .watch(gameCardEvalCacheOnlyProvider(fen))
            .valueOrNull
            ?.pvs
            .firstOrNull;
    if (line == null) return _pawns;
    return _pawns = line.cp / (line.whitePerspective ? 100 : -100);
  }
}
