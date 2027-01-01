import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/head_to_head/shirt_color.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The small shared pieces of an event's picture on its About page.

const aboutFigures = [FontFeature.tabularFigures()];
const aboutRed = Color(0xFFF5232D);
const aboutMove = Duration(milliseconds: 520);
const aboutCurve = Cubic(.3, .8, .3, 1);

extension EventAboutColors on ChessColors {
  /// A win, a draw and a loss: white, grey and dark, as the pieces.
  (Color ground, Color ink) resultColors(double points) => switch (points) {
    1 => (
      isLight ? const Color(0xFF1F2024) : const Color(0xFFF1F1F3),
      isLight ? Colors.white : const Color(0xFF111111),
    ),
    0 => (
      isLight ? Colors.white : const Color(0xFF26272B),
      isLight ? const Color(0xFF55575F) : const Color(0xFFB7B9C2),
    ),
    _ => (
      isLight ? const Color(0xFFB9BAC2) : const Color(0xFF63656D),
      isLight ? const Color(0xFF111111) : Colors.white,
    ),
  };
}

TextStyle aboutText(
  BuildContext context, {
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.35,
  bool figures = false,
}) => TextStyle(
  fontSize: size,
  height: height,
  fontWeight: weight,
  letterSpacing: 0,
  color: color ?? context.chessColors.foreground,
  fontFeatures: figures ? aboutFigures : null,
);

/// Something to press, with the pointer, the keyboard and a screen reader.
/// [onPoint] is told when the pointer comes and goes.
class AboutTap extends StatefulWidget {
  const AboutTap({
    super.key,
    required this.onTap,
    required this.builder,
    this.label,
    this.selected,
    this.onPoint,
    this.radius = 6,
  });

  AboutTap.plain({
    super.key,
    required this.onTap,
    required Widget child,
    this.label,
    this.selected,
    this.onPoint,
    this.radius = 6,
  }) : builder = ((_, _) => child);

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool hot) builder;
  final String? label;
  final bool? selected;
  final ValueChanged<bool>? onPoint;
  final double radius;

  @override
  State<AboutTap> createState() => _AboutTapState();
}

class _AboutTapState extends State<AboutTap> {
  bool _over = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: onTap,
      child: FocusableActionDetector(
        enabled: onTap != null,
        mouseCursor:
            onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onTap?.call();
              return null;
            },
          ),
        },
        child: MouseRegion(
          onEnter: (_) {
            setState(() => _over = true);
            widget.onPoint?.call(true);
          },
          onExit: (_) {
            setState(() => _over = false);
            widget.onPoint?.call(false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onTap,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border:
                    _focused
                        ? Border.all(
                          color: context.chessColors.accent,
                          width: 2,
                        )
                        : null,
              ),
              child: widget.builder(context, _over && onTap != null),
            ),
          ),
        ),
      ),
    );
  }
}

/// Words that open something, in the page's own accent.
class AboutLink extends StatelessWidget {
  const AboutLink(this.text, {super.key, required this.onTap, this.size = 14});

  final String text;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => AboutTap(
    onTap: onTap,
    label: text,
    builder:
        (context, hot) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            text,
            style: aboutText(
              context,
              size: size,
              weight: FontWeight.w500,
              color: context.chessColors.accent,
            ).copyWith(
              decoration: hot ? TextDecoration.underline : null,
              decorationColor: context.chessColors.accent,
            ),
          ),
        ),
  );
}

String aboutInitials(PlayerCard player) {
  final words =
      eventFullName(
        player.name,
      ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return '';
  return '${words.first[0]}${words.length > 1 ? words.last[0] : ''}'
      .toUpperCase();
}

/// The whole portrait instead of the square the site's avatars cut out of its
/// middle: hair and shoulders included, sharp when drawn large, and a fourth
/// of the bytes where it stands small.
String _wholePhoto(String url, {required bool small}) => url.replaceFirst(
  'width=300&height=300&resize=cover',
  small
      ? 'width=240&height=300&resize=contain'
      : 'width=480&height=600&resize=contain',
);

/// The color a player stands on: the one of their shirt, brighter on a light
/// page.
Color _onPage(BuildContext context, Color ground) =>
    context.chessColors.isLight
        ? Color.lerp(ground, Colors.white, .74)!
        : ground;

Color watchPlayerGround(
  BuildContext context,
  WidgetRef ref,
  PlayerCard player,
) {
  final fallback = groundFor(eventPlayerKey(player));
  final url = ref.watch(playerPhotoProvider(player.fideId)).valueOrNull;
  if (url == null || url.isEmpty) return _onPage(context, fallback);
  return _onPage(
    context,
    cachedShirtColor(url) ??
        ref.watch(shirtColorProvider(url)).valueOrNull ??
        fallback,
  );
}

/// A player's photo in whatever space it is given, their initials without
/// one.
class EventPhoto extends ConsumerWidget {
  const EventPhoto(
    this.player, {
    super.key,
    this.size,
    this.whole = true,
    this.crowd = false,
    this.gone = false,
    this.clear = false,
    this.alignment = const Alignment(0, -.76),
  });

  /// A square of one size with round corners, for lists. A list has a dozen
  /// of them or more, so they are loaded like a [crowd].
  const EventPhoto.face(
    this.player, {
    super.key,
    required double this.size,
    this.crowd = true,
    this.gone = false,
  }) : whole = false,
       clear = false,
       alignment = const Alignment(0, -.6);

  final PlayerCard player;
  final double? size;

  /// The portrait, not the square cut out of it.
  final bool whole;

  /// One of hundreds: the photo is loaded from where it would lie, without
  /// asking for each of them whether there is one.
  final bool crowd;

  /// Out of the event.
  final bool gone;

  /// Without a ground of its own.
  final bool clear;
  final Alignment alignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final id = player.fideId;
    final url =
        crowd
            ? id == null || id <= 0
                ? null
                : _stored(id)
            : ref.watch(playerPhotoProvider(id)).valueOrNull;
    final side = size;
    final ground = _onPage(context, groundFor(eventPlayerKey(player)));
    Widget initials = LayoutBuilder(
      builder: (context, box) {
        final room = math.min(box.maxWidth, box.maxHeight);
        return Center(
          child: Text(
            aboutInitials(player),
            textScaler: TextScaler.noScaling,
            style: aboutText(
              context,
              size: (room * .36).clamp(8, 34),
              weight: FontWeight.w700,
              height: 1,
              color: colors.foreground.withValues(alpha: .6),
            ),
          ),
        );
      },
    );
    Widget child;
    if (url == null || url.isEmpty) {
      child = initials;
    } else {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      Widget photo(String shown, int pixels) => CachedNetworkImage(
        imageUrl: shown,
        fit: BoxFit.cover,
        alignment: whole ? alignment : Alignment.topCenter,
        memCacheWidth: pixels,
        imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
        // Without this the server answers with a PNG of sixteen times the size.
        httpHeaders: const {'Accept': 'image/webp,image/*;q=0.8'},
        fadeInDuration: const Duration(milliseconds: 120),
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => initials,
        errorWidget: (_, _, _) => initials,
      );
      if (whole) {
        child = LayoutBuilder(
          builder: (context, box) {
            final small =
                math.max(box.maxWidth, box.maxHeight * .8) * ratio <= 260;
            return photo(_wholePhoto(url, small: small), small ? 240 : 480);
          },
        );
      } else {
        // The same face stands in two sizes on one page: one download does.
        final step = fidePhotoRenditionStep(
          math.max(((side ?? 240) * ratio).ceil(), ratio > 1 ? 96 : 0),
        );
        child = photo(fidePhotoRendition(url, step)!, step);
      }
    }
    child = ColoredBox(
      color: clear ? Colors.transparent : ground,
      child: SizedBox.expand(child: child),
    );
    if (gone) {
      child = Opacity(
        opacity: .38,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            .2126, .7152, .0722, 0, 0, //
            .2126, .7152, .0722, 0, 0,
            .2126, .7152, .0722, 0, 0,
            0, 0, 0, 1, 0,
          ]),
          child: child,
        ),
      );
    }
    if (side == null) return child;
    return SizedBox.square(
      dimension: side,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(math.min(6, side * .17)),
        child: child,
      ),
    );
  }

  static String? _stored(int id) {
    try {
      return FidePhotoService.storedPhotoUrl('$id');
    } catch (_) {
      return null;
    }
  }
}

class EventFlag extends StatelessWidget {
  const EventFlag(this.player, {super.key, this.height = 12});

  final PlayerCard player;
  final double height;

  @override
  Widget build(BuildContext context) {
    final federation =
        player.federation.trim().isEmpty
            ? player.countryCode
            : player.federation;
    return federation.trim().isEmpty
        ? const SizedBox.shrink()
        : FederationFlag(
          federation: federation,
          height: height,
          width: height * 1.42,
          borderRadius: BorderRadius.circular(2),
        );
  }
}

bool watchIsFavorite(WidgetRef ref, PlayerCard player) => ref.watch(
  favoritePlayersProviderNew.select(
    (favorites) =>
        favorites.valueOrNull?.any(
          (entry) => favoritePlayerMatchesIdentity(
            entry,
            fideId: player.fideId == null ? null : '${player.fideId}',
            playerName: player.name,
          ),
        ) ??
        false,
  ),
);

/// The heart of a favorite beside their name; nothing for anybody else.
class EventLoved extends ConsumerWidget {
  const EventLoved(this.player, {super.key});

  final PlayerCard player;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      watchIsFavorite(ref, player)
          ? const Padding(
            padding: EdgeInsets.only(left: 5),
            child: Icon(
              Icons.favorite_rounded,
              size: 13,
              color: aboutRed,
              semanticLabel: 'Favorite',
            ),
          )
          : const SizedBox.shrink();
}

/// Adds the player on a photo to the reader's favorites, by the site's one
/// rule: a visitor signs in, a free account stops at its limit.
class EventHeart extends ConsumerWidget {
  const EventHeart(this.player, {super.key, this.size = 36});

  final PlayerCard player;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loved = watchIsFavorite(ref, player);
    final name = eventFullName(player.name);
    return AboutTap(
      label: loved ? 'Remove $name from favorites' : 'Add $name to favorites',
      selected: loved,
      onTap:
          () => unawaited(
            setDesktopPlayerFavorite(
              context,
              ref,
              favorite: !loved,
              playerName: player.name,
              fideId: player.fideId == null ? null : '${player.fideId}',
              countryCode:
                  player.federation.trim().isEmpty
                      ? player.countryCode
                      : player.federation,
              rating: player.rating > 0 ? player.rating : null,
              title: player.title,
            ),
          ),
      builder:
          (context, hot) => SizedBox.square(
            dimension: size,
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (!loved)
                    Icon(
                      Icons.favorite_rounded,
                      size: 20,
                      color: Colors.black.withValues(alpha: .34),
                    ),
                  Icon(
                    loved
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: hot ? 22 : 20,
                    color: loved ? aboutRed : Colors.white,
                  ),
                ],
              ),
            ),
          ),
    );
  }
}

/// A photo with the name on it, as the field and the last ones standing are
/// shown.
class EventTile extends StatelessWidget {
  const EventTile({
    super.key,
    required this.player,
    required this.name,
    this.line = '',
    this.gone = false,
    this.heart = true,
    this.crowd = false,
    this.nameSize = 15,
    this.onTap,
    this.onPoint,
    this.alignment = const Alignment(0, -.76),
  });

  final PlayerCard player;
  final String name;
  final String line;
  final bool gone;
  final bool heart;
  final bool crowd;
  final double nameSize;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onPoint;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      AboutTap(
        onTap: onTap,
        onPoint: onPoint,
        label: line.isEmpty ? name : '$name, $line',
        builder:
            (context, hot) => Stack(
              fit: StackFit.expand,
              children: [
                EventPhoto(
                  player,
                  gone: gone,
                  crowd: crowd,
                  whole: !crowd,
                  alignment: alignment,
                ),
                if (hot) ColoredBox(color: Colors.white.withValues(alpha: .07)),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0xCC000000)],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(9, 24, 9, 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (line.isNotEmpty)
                            Text(
                              line,
                              maxLines: 1,
                              style: aboutText(
                                context,
                                size: 13,
                                height: 1.25,
                                color: Colors.white.withValues(alpha: .85),
                                figures: true,
                              ),
                            ),
                          AboutSnug(
                            name,
                            style: aboutText(
                              context,
                              size: nameSize,
                              height: 1.25,
                              weight: FontWeight.w700,
                              color: Colors.white.withValues(
                                alpha: gone ? .6 : 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
      ),
      if (heart) Positioned(right: 0, top: 0, child: EventHeart(player)),
    ],
  );
}

/// One line that gets a little smaller before anything is cut.
class AboutSnug extends StatelessWidget {
  const AboutSnug(
    this.text, {
    super.key,
    required this.style,
    this.least = .76,
    this.align = TextAlign.start,
  });

  final String text;
  final TextStyle style;
  final double least;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      var shown = style;
      if (box.hasBoundedWidth) {
        final wide = aboutTextWidth(context, text, style);
        if (wide > box.maxWidth) {
          shown = style.copyWith(
            fontSize:
                (style.fontSize ?? 14) * math.max(least, box.maxWidth / wide),
          );
        }
      }
      return Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: shown,
      );
    },
  );
}

double aboutTextWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width + .5;
}

/// The time under a picture: a stop for every round, to press, to drag and to
/// play from the start.
class EventTimeline extends StatefulWidget {
  const EventTimeline({
    super.key,
    required this.stops,
    required this.at,
    required this.onChanged,
    this.pace = const Duration(milliseconds: 950),
  });

  /// What is written under a stop, and what a screen reader says for it.
  final List<(String short, String long)> stops;
  final int at;
  final ValueChanged<int> onChanged;
  final Duration pace;

  @override
  State<EventTimeline> createState() => _EventTimelineState();
}

class _EventTimelineState extends State<EventTimeline> {
  Timer? _timer;

  int get _last => widget.stops.length - 1;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _stop() {
    if (_timer == null) return;
    _timer?.cancel();
    setState(() => _timer = null);
  }

  void _play() {
    if (_timer != null) return _stop();
    if (widget.at >= _last) widget.onChanged(0);
    setState(() {
      _timer = Timer.periodic(widget.pace, (_) {
        if (!mounted || widget.at >= _last) return _stop();
        widget.onChanged(widget.at + 1);
        if (widget.at + 1 >= _last) _stop();
      });
    });
  }

  void _go(int to) {
    _stop();
    final next = to.clamp(0, _last);
    if (next != widget.at) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final playing = _timer != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AboutTap(
          onTap: _play,
          radius: 19,
          label: playing ? 'Pause' : 'Play from the start',
          builder:
              (context, hot) => Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      hot
                          ? Color.lerp(colors.accent, colors.foreground, .16)
                          : colors.accent,
                ),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 24,
                  color:
                      colors.isLight ? Colors.white : const Color(0xFF04161C),
                ),
              ),
        ),
        const SizedBox(width: 28),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth;
              double x(int i) => _last == 0 ? 0 : wide * i / _last;
              // Every stop keeps its dot; only the words thin out.
              final each = _last == 0 ? wide : wide / _last;
              final needed =
                  widget.stops
                      .map(
                        (stop) => aboutTextWidth(
                          context,
                          stop.$1,
                          aboutText(context, size: 13),
                        ),
                      )
                      .fold(0.0, math.max) +
                  8;
              final skip = math.max(1, (needed / each).ceil());
              void drag(double dx) => _go((dx / wide * _last).round());
              return Semantics(
                slider: true,
                label: 'Rounds',
                value: widget.stops[widget.at].$2,
                increasedValue: widget.stops[math.min(_last, widget.at + 1)].$2,
                decreasedValue: widget.stops[math.max(0, widget.at - 1)].$2,
                onIncrease: () => _go(widget.at + 1),
                onDecrease: () => _go(widget.at - 1),
                child: ExcludeSemantics(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => drag(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => drag(d.localPosition.dx),
                      child: SizedBox(
                        height: 44,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 12,
                              height: 3,
                              child: ColoredBox(color: colors.divider),
                            ),
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 260),
                              left: 0,
                              top: 12,
                              height: 3,
                              width: x(widget.at),
                              child: ColoredBox(color: colors.accent),
                            ),
                            for (final (i, stop) in widget.stops.indexed) ...[
                              Positioned(
                                left: x(i) - 8.5,
                                top: 5,
                                child: _Dot(
                                  on: i <= widget.at,
                                  here: i == widget.at,
                                ),
                              ),
                              if (i == widget.at ||
                                  i % skip == 0 &&
                                      (i - widget.at).abs() >= skip)
                                Positioned(
                                  left: x(i) - 40,
                                  width: 80,
                                  top: 24,
                                  child: Text(
                                    stop.$1,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.visible,
                                    textAlign: TextAlign.center,
                                    style: aboutText(
                                      context,
                                      size: 13,
                                      weight:
                                          i == widget.at
                                              ? FontWeight.w700
                                              : FontWeight.w400,
                                      color:
                                          i == widget.at
                                              ? colors.foreground
                                              : colors.metadata,
                                      figures: true,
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
              );
            },
          ),
        ),
        const SizedBox(width: 26),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.on, required this.here});

  final bool on;
  final bool here;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Container(
      width: 17,
      height: 17,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: here ? colors.accent.withValues(alpha: .4) : null,
      ),
      child: Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color:
              on
                  ? colors.accent
                  : colors.isLight
                  ? const Color(0xFFA9ABB4)
                  : const Color(0xFF55565D),
        ),
      ),
    );
  }
}
