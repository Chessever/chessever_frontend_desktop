import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/shell/board_split_workspace.dart';
import 'package:chessever/desktop/shell/side_stream_pull.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/state/broadcast_video_visibility_provider.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/drag_escape.dart';
import 'package:chessever/desktop/widgets/multi_board_strip.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart'
    show pgnHasMoves;
import 'package:chessever/repository/gamebase/collections/collection_copy_rules.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart'
    show LiveGamesBatchKey;
import 'package:chessever/theme/app_theme.dart';

const double _gap = 8;

/// The left panel beside the active board while boards share the screen.
const double multiBoardRailWidth = 248;
const double multiBoardClosedRailWidth = 48;

/// The bar over the stream: its source and the close button.
const double sideVideoBarHeight = 36;

/// The widest stream that fits [room] and [height] with its bar, or 0 when
/// that is less than the provider's smallest player [least].
double _videoWidth(double room, double height, Size least) {
  final picture = height - sideVideoBarHeight;
  if (picture < least.height || room < least.width) return 0;
  return math.min(room, picture * 16 / 9);
}

double _videoHeight(double width, Size least) =>
    math.max(least.height, width * 9 / 16) + sideVideoBarHeight;

/// How wide the active board's own part of the screen is: its left panel and
/// the board with its lines. The other boards get the rest, half of what the
/// two share or more.
double multiBoardPaneWidth(
  Size size, {
  required bool hasRail,
  required bool railOpen,
}) {
  final rail =
      !hasRail
          ? 0.0
          : railOpen
          ? multiBoardRailWidth
          : multiBoardClosedRailWidth;
  // Wider than this the board could not grow any more: its height is used up.
  final useful = math.max(320.0, size.height - MultiBoardStrip.height - 26);
  final shared = math.max(0.0, size.width - rail);
  // On a narrow window the active board takes the larger share: it must not
  // end up smaller than the boards beside it.
  final main = math.max(shared * .5, math.min(480.0, shared * .6));
  return rail + math.min(main, useful);
}

/// No card gets narrower than this; the cards scroll instead.
const double _minCard = 200;

/// Unless the viewer made the stream larger: then they get smaller still, as
/// long as that keeps all of them in sight.
const double _minCardBeside = 160;

/// Where the cards and the stream stand. [boards] lie in [cards], the part of
/// the area that scrolls when they are taller than it.
/// [video] is null as well when there is no room for a wanted stream.
typedef SideBoardsTiles = ({List<Rect> boards, Rect cards, Rect? video});

/// Places [boards] cards, and the stream after them, in [size]: every number
/// of columns and every width of the cards is tried, and the arrangement
/// whose smallest picture is the largest wins. [video] is the smallest size
/// the stream's provider allows, or null without a stream.
///
/// [share] is the size the viewer pulled the stream to, as a share of the
/// largest stream this area could hold, and [place] the corner it was moved
/// to. The boards then get the largest size the room around it allows.
SideBoardsTiles packSideBoards(
  Size size,
  int boards, {
  Size? video,
  double? share,
  Alignment? place,
}) {
  final tiles = _packSideBoards(size, boards, video: video);
  if (share == null && place == null || video == null) return tiles;
  final stream = SideStream.of(size, boards, tiles, video, place: place);
  if (stream == null) return tiles;
  final width = share == null ? tiles.video!.width : stream.widthOf(share);
  return _boardsAround(size, boards, stream.rectAt(width)) ?? tiles;
}

/// Which sizes the stream beside [packSideBoards]' boards can be pulled to,
/// and where it stands at each. It stays in one corner of the area, so it
/// never jumps while it is pulled.
class SideStream {
  SideStream._(
    this._area,
    this._start,
    this._least,
    this.narrowest,
    this.widest, {
    required bool right,
    required bool beside,
    required this.place,
    ({bool x, bool y})? held,
  }) : _right = right,
       _beside = beside,
       _held = held;

  /// The corner of the area the viewer moved it to, null for its own place.
  /// Another corner is the same arrangement in a mirror. Its own place may be
  /// anywhere, and move past the middle as it grows, so which of the two is
  /// the left one, or the upper one, is only known at a width.
  final Alignment? place;
  final ({bool x, bool y})? _held;

  bool get canGrow => widest - narrowest >= 1;

  final Size _area;
  final Rect _start;
  final Size _least;
  final double narrowest;
  final double widest;
  final bool _right;

  /// All boards stand next to it, none over it.
  final bool _beside;

  /// Null when there is no stream, or when the area is too low for one whole
  /// card: it keeps the arrangement it gets by itself then.
  static SideStream? of(
    Size area,
    int boards,
    SideBoardsTiles tiles,
    Size least, {
    Alignment? place,
  }) {
    final start = tiles.video;
    if (start == null ||
        boards == 0 ||
        area.height < desktopBoardCardHeight(_minCard)) {
      return null;
    }
    // One whole row of the smallest cards stays in sight: beside the stream
    // where all boards stand there, else over it.
    final beside =
        tiles.cards.right <= start.left ||
        tiles.boards.every((board) => board.right <= start.left);
    final widest = math.max(
      start.width,
      beside
          ? _videoWidth(area.width - _minCard - _gap, area.height, least)
          : _videoWidth(
            area.width,
            area.height - desktopBoardCardHeight(_minCard) - _gap,
            least,
          ),
    );
    final narrowest = math.min(
      start.width,
      math.max(least.width, least.height * 16 / 9),
    );
    final right =
        beside ||
        tiles.boards.any(
          (board) => board.right <= start.left && board.bottom > start.top,
        );
    return SideStream._(
      area,
      start,
      least,
      narrowest,
      widest,
      beside: beside,
      right: right,
      place: place,
    );
  }

  /// This stream for one pull from [width]: it stays on the side of the mirror
  /// it is on, so the corner under the pointer is the same one all the way.
  SideStream heldAt(double width) => SideStream._(
    _area,
    _start,
    _least,
    narrowest,
    widest,
    right: _right,
    beside: _beside,
    place: place,
    held: _mirrored(width, place),
  );

  ({bool x, bool y}) _mirrored(double width, Alignment? place) {
    if (_held case final held?) return held;
    if (place == null) return (x: false, y: false);
    final own = _ownRectAt(width);
    return (
      x: (_area.width - own.right - own.left) * place.x > .01,
      y: (_area.height - own.bottom - own.top) * place.y > .01,
    );
  }

  /// The place to keep for where it stands at [width].
  Alignment? placeAt(double width) {
    final place = this.place;
    if (place == null) return null;
    final rect = rectAt(width);
    double side(double before, double after, double now) =>
        (before - after).abs() < .01 ? now : (before - after).sign;
    return Alignment(
      side(rect.left, _area.width - rect.right, place.x),
      side(rect.top, _area.height - rect.bottom, place.y),
    );
  }

  /// The place nearest to a stream of [width] let go at [topLeft]. Two corners
  /// that come to the same spot are one: it keeps the place it has then.
  Alignment? placeNear(Offset topLeft, double width) {
    double away(Alignment? place) =>
        (_rectAt(width, place).topLeft - topLeft).distance;
    var best = place;
    final now = _rectAt(width, place);
    final side = place?.x ?? (now.left < _area.width - now.right ? -1.0 : 1.0);
    for (final corner in [
      for (final x in [side, -side]) ...[Alignment(x, -1), Alignment(x, 1)],
    ]) {
      if (away(corner) < away(best) - .5) best = corner;
    }
    if (best == place) return place;
    // Back at its own place it is free to follow the arrangement again.
    final own = _ownRectAt(width).topLeft;
    return (_rectAt(width, best).topLeft - own).distance < .01 ? null : best;
  }

  double get _whole => _videoWidth(_area.width, _area.height, _least);
  double shareOf(double width) => width / _whole;
  double widthOf(double share) => (share * _whole).clamp(narrowest, widest);

  /// The corner the viewer pulls: the one towards the boards.
  Alignment cornerAt(double width) {
    final (:x, :y) = _mirrored(width, place);
    return Alignment(_right == x ? 1 : -1, _beside == y ? -1 : 1);
  }

  Rect rectAt(double width) => _rectAt(width, place);

  Rect _rectAt(double width, Alignment? place) {
    final own = _ownRectAt(width);
    final (:x, :y) = _mirrored(width, place);
    return Offset(
          x ? _area.width - own.right : own.left,
          y ? _area.height - own.bottom : own.top,
        ) &
        own.size;
  }

  Rect _ownRectAt(double width) {
    final height = _videoHeight(width, _least);
    // The empty strips around the arrangement are used up on the way: half of
    // what the stream grows goes there, or more where the boards need it.
    double end(double start, double grown, double least, double limit) =>
        math.min(limit, math.max(start + math.max(0, grown) / 2, least));
    final right =
        _right
            ? end(
              _start.right,
              width - _start.width,
              width + (_beside ? _minCard + _gap : 0),
              _area.width,
            )
            : math.min(_start.left + width, _area.width);
    final bottom =
        _beside
            ? math.min(_start.top + height, _area.height)
            : end(
              _start.bottom,
              height - _start.height,
              height + desktopBoardCardHeight(_minCard) + _gap,
              _area.height,
            );
    return Rect.fromLTWH(right - width, bottom - height, width, height);
  }

  /// The width whose corner is nearest to [pointer].
  double widthAt(Offset pointer) {
    var best = narrowest;
    var nearest = double.infinity;
    for (var width = narrowest; ; width = math.min(width + 1, widest)) {
      final distance =
          (cornerAt(width).withinRect(rectAt(width)) - pointer).distanceSquared;
      if (distance < nearest) (nearest, best) = (distance, width);
      if (width >= widest) return best;
    }
  }
}

/// The largest cards that find room around [stream]: over or under it, beside
/// it, or both. Null where no whole card finds room.
SideBoardsTiles? _boardsAround(Size size, int boards, Rect stream) {
  // Worked out with the stream below, whichever end it stands at.
  final above = stream.top < size.height - stream.bottom;
  final low =
      above
          ? stream.translate(0, size.height - stream.bottom - stream.top)
          : stream;
  final left = stream.left - _gap;
  final right = size.width - stream.right - _gap;
  final beside =
      left >= right
          ? (from: 0.0, room: left)
          : (from: stream.right + _gap, room: right);
  final widest = math.min(size.width, _cardWidth(size.height));
  for (var width = widest.floorToDouble(); width >= _minCardBeside; width--) {
    final card = desktopBoardCardHeight(width);
    int fits(double room) => ((room + _gap) / (width + _gap)).floor();
    final rows = <({bool beside, int fits})>[];
    var places = 0;
    for (
      var y = 0.0;
      places < boards && y + card <= size.height;
      y += card + _gap
    ) {
      final meets = y + card + _gap > low.top && y < low.bottom + _gap;
      rows.add((beside: meets, fits: fits(meets ? beside.room : size.width)));
      places += math.max(0, rows.last.fits);
    }
    if (places < boards) continue;
    // As few columns as these rows need, so four boards are two and two.
    var columns = 1;
    while (rows.fold(0, (sum, row) => sum + math.min(columns, row.fits)) <
        boards) {
      columns++;
    }
    double wide(int cards) => cards * (width + _gap) - _gap;
    double high(int rows) => rows * (card + _gap) - _gap;
    final inBeside = rows.where((row) => row.beside).length;
    final free = rows.length - inBeside;
    final spare = size.height - high(rows.length);
    // Next to the stream, not at the far end of the free room.
    final down =
        free == 0 ? spare / 2 : math.min(spare, low.top - _gap - high(free));
    // All rows share one set of columns: those beside the stream use the ones
    // that find room there, and the others stand over them.
    final narrow = math.min(columns, fits(beside.room));
    final onRight = beside.from > 0;
    final step = width + _gap;
    var least = 0.0;
    var most = size.width - wide(columns);
    if (inBeside > 0 && narrow > 0) {
      if (onRight) {
        least = beside.from - (columns - narrow) * step;
      } else {
        most = beside.room - wide(narrow);
      }
    }
    final start =
        free == 0
            ? (least + most) / 2
            : math.max(least, math.min(most, (size.width - wide(columns)) / 2));
    final tiles = <Rect>[];
    for (final (index, row) in (above ? rows.reversed : rows).indexed) {
      final cards = math.min(columns, row.fits);
      final from =
          start + (row.beside && onRight ? columns - narrow : 0) * step;
      for (var i = 0; i < cards && tiles.length < boards; i++) {
        tiles.add(
          Offset(
                from + i * (width + _gap),
                (above ? size.height - down - high(rows.length) : down) +
                    index * (card + _gap),
              ) &
              Size(width, card),
        );
      }
    }
    return (boards: tiles, cards: Offset.zero & size, video: stream);
  }

  // Not all of them fit: they scroll in the better part of the free room.
  final rooms = [
    Rect.fromLTRB(0, 0, size.width, stream.top - _gap),
    Rect.fromLTRB(0, stream.bottom + _gap, size.width, size.height),
    Rect.fromLTWH(beside.from, 0, beside.room, size.height),
  ];
  ({Rect room, int columns, double width})? best;
  for (final room in rooms) {
    // At the largest stream the room is exactly one row, give or take rounding.
    if (room.width < _minCard - .01 ||
        room.height < desktopBoardCardHeight(_minCard) - .01) {
      continue;
    }
    final columns = math.min(
      boards,
      ((room.width + _gap + .01) / (_minCard + _gap)).floor(),
    );
    final width = math.min(
      (room.width - (columns - 1) * _gap) / columns,
      math.max(_minCard, _cardWidth(room.height)),
    );
    if (best == null || width * columns > best.width * best.columns) {
      best = (room: room, columns: columns, width: width);
    }
  }
  if (best == null) return null;
  final (:room, :columns, :width) = best;
  final places = _grid(
    Offset((room.width - columns * (width + _gap) + _gap) / 2, 0),
    columns,
    Size(width, desktopBoardCardHeight(width)),
  );
  return (
    boards: [for (var index = 0; index < boards; index++) places(index)],
    cards: room,
    video: stream,
  );
}

SideBoardsTiles _packSideBoards(Size size, int boards, {Size? video}) {
  if (boards == 0 && video == null || size.isEmpty) {
    return (boards: const [], cards: Rect.zero, video: null);
  }
  var best = -1.0;
  (int, double, double, bool)? chosen;
  final most = math.max(1, boards);
  for (var columns = 1; columns <= most; columns++) {
    final cell = (size.width - (columns - 1) * _gap) / columns;
    if (cell < _minCard) break;
    final rows = (boards / columns).ceil();
    final free = rows * columns - boards;
    for (var width = cell; width >= _minCard; width -= 2) {
      final card = desktopBoardCardHeight(width);
      final used = rows * card + math.max(0, rows - 1) * _gap;
      if (used > size.height) continue;
      if (video == null) {
        // Nothing larger follows for these columns.
        if (width > best) (best, chosen) = (width, (columns, width, 0, false));
        break;
      }
      void consider(double stream, {required bool inGrid}) {
        if (stream <= 0) return;
        // On a row of its own it should stand clearly larger than a card.
        final score = math.min(width, stream * (inGrid ? .8 : .6));
        if (score > best) {
          (best, chosen) = (score, (columns, width, stream, inGrid));
        }
      }

      // In the places the last row leaves free.
      if (free > 0) {
        consider(
          _videoWidth(free * width + (free - 1) * _gap, card, video),
          inGrid: true,
        );
      }
      // On a row of its own, no wider than the cards above it.
      consider(
        _videoWidth(
          columns * width + (columns - 1) * _gap,
          size.height - used - (rows == 0 ? 0 : _gap),
          video,
        ),
        inGrid: false,
      );
    }
  }
  final layout = chosen;
  if (layout == null) return _scrollingSideBoards(size, boards, video: video);
  final (columns, width, stream, inGrid) = layout;
  final card = desktopBoardCardHeight(width);
  final rows = (boards / columns).ceil();
  final inRow = math.min(columns, math.max(1, boards));
  final gridWidth = inRow * width + (inRow - 1) * _gap;
  final ownRow = video != null && !inGrid;
  final gridHeight = rows * card + math.max(0, rows - 1) * _gap;
  final total = gridHeight + (ownRow ? _gap + _videoHeight(stream, video) : 0);
  final origin = Offset(
    (size.width - gridWidth) / 2,
    math.max(0.0, (size.height - total) / 2),
  );
  final places = _grid(origin, columns, Size(width, card));
  return (
    boards: [for (var index = 0; index < boards; index++) places(index)],
    cards: Offset.zero & size,
    video:
        video == null
            ? null
            : (inGrid
                    ? places(boards).topLeft
                    : origin + Offset(0, boards == 0 ? 0 : gridHeight + _gap)) &
                Size(stream, _videoHeight(stream, video)),
  );
}

Rect Function(int index) _grid(Offset origin, int columns, Size card) =>
    (index) =>
        origin +
            Offset(
              index % columns * (card.width + _gap),
              index ~/ columns * (card.height + _gap),
            ) &
        card;

/// More than fits at a readable size: as many columns as [_minCard] allows,
/// and the cards scroll. The stream stays in sight below them.
SideBoardsTiles _scrollingSideBoards(Size size, int boards, {Size? video}) {
  final columns = math.max(
    1,
    math.min(boards, ((size.width + _gap) / (_minCard + _gap)).floor()),
  );
  // Wide cards on a low screen would show only half a board at a time.
  final room =
      video == null
          ? size.height
          : size.height - video.height - sideVideoBarHeight - _gap;
  final width = math.min(
    (size.width - (columns - 1) * _gap) / columns,
    math.max(_minCard, _cardWidth(room)),
  );
  final card = desktopBoardCardHeight(width);
  final rows = (boards / columns).ceil();
  final all = rows * card + math.max(0, rows - 1) * _gap;
  var stream = 0.0;
  if (video != null) {
    // Two whole rows and the start of a third, where the stream allows it.
    final wanted = math.max(
      video.height + sideVideoBarHeight,
      size.height - math.min(all + _gap, 2 * card + 3 * _gap + 24),
    );
    // One whole row has to stay readable, or there is no room for both.
    if (size.height - wanted - _gap >= math.min(card, all)) {
      stream = _videoWidth(size.width, wanted, video);
    }
  }
  if (video != null && stream <= 0) {
    return _streamBesideSideBoards(size, boards, video) ??
        _scrollingSideBoards(
          Size(size.width, math.max(0, size.height - _noRoomLine - _gap)),
          boards,
        );
  }
  final cards = Rect.fromLTWH(
    0,
    0,
    size.width,
    stream <= 0
        ? size.height
        : math.max(0, size.height - _videoHeight(stream, video!) - _gap),
  );
  // Cards and stream share one left edge, the wider of them in the middle.
  final gridWidth = columns * width + (columns - 1) * _gap;
  final left = (size.width - math.max(gridWidth, stream)) / 2;
  final places = _grid(Offset(left, 0), columns, Size(width, card));
  return (
    boards: [for (var index = 0; index < boards; index++) places(index)],
    cards: cards,
    video:
        stream <= 0
            ? null
            : Offset(left, cards.bottom + _gap) &
                Size(stream, _videoHeight(stream, video!)),
  );
}

/// The line that takes the stream's place where there is no room for it.
const double _noRoomLine = 40;

/// On a low window the stream stands in a column of its own beside the cards,
/// which scroll. Null when the window is too small for that as well.
SideBoardsTiles? _streamBesideSideBoards(Size size, int boards, Size video) {
  final room = size.width - video.width - _gap;
  if (room < _minCard) return null;
  final columns = math.max(
    1,
    math.min(boards, ((room + _gap) / (_minCard + _gap)).floor()),
  );
  final width = math.min(
    (room - (columns - 1) * _gap) / columns,
    math.max(_minCard, _cardWidth(size.height)),
  );
  final gridWidth = columns * width + (columns - 1) * _gap;
  final stream = _videoWidth(size.width - gridWidth - _gap, size.height, video);
  if (stream <= 0) return null;
  final left = (size.width - gridWidth - _gap - stream) / 2;
  final places = _grid(
    Offset.zero,
    columns,
    Size(width, desktopBoardCardHeight(width)),
  );
  return (
    boards: [for (var index = 0; index < boards; index++) places(index)],
    cards: Rect.fromLTWH(left, 0, gridWidth, size.height),
    video:
        Offset(left + gridWidth + _gap, 0) &
        Size(stream, _videoHeight(stream, video)),
  );
}

/// The widest card that is no higher than [height].
double _cardWidth(double height) =>
    height - 2 * desktopBoardCardLineHeight + desktopBoardCardRailWidth;

/// Whether a board's card may offer what the game card of a list offers:
/// save, like and share. A game its publisher protects gets the plain card,
/// as its board refuses the same.
@visibleForTesting
bool sideCardMayLeave(BoardTabGameArgs args) {
  final egress = boardPaneEgress(args);
  return egress.offersCopy &&
      egress.offersSave &&
      egress.copyLevel == CollectionCopyLevel.full;
}

/// The boards sharing the active board's screen, and the event's stream.
class SideBoards extends ConsumerWidget {
  const SideBoards({super.key, required this.group, required this.drop});

  /// Null while the first board is still being dragged in.
  final BoardSplitLayout? group;
  final BoardDropPreview? drop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabIds = group?.watchedTabIds.toList(growable: false) ?? const [];
    final main = group?.mainTabId;
    final source = ref.watch(
      sideVideoSourceProvider.select(
        (source) => source?.tabId == main ? source : null,
      ),
    );
    final kept = ref.watch(sideStreamChoiceProvider);
    return ColoredBox(
      color: context.chessColors.background,
      child: _SideVideoScope(
        source: source,
        builder:
            (video, shown) => SideStreamPull(
              margin: _gap,
              kept: kept,
              builder: (context, size, choice, lifted) {
                final boards = tabIds.length + (drop == null ? 0 : 1);
                final tiles = packSideBoards(
                  size,
                  boards,
                  video: shown,
                  share: choice.share,
                  place: choice.place,
                );
                final rect = tiles.video;
                final stream =
                    shown == null || drop != null
                        ? null
                        : SideStream.of(
                          size,
                          boards,
                          packSideBoards(size, boards, video: shown),
                          shown,
                          place: choice.place,
                        );
                return (
                  child: Stack(
                    children: [
                      Positioned.fromRect(
                        key: const ValueKey('side-boards-cards'),
                        rect: tiles.cards,
                        child: _Cards(
                          tabIds: tabIds,
                          drop: drop,
                          places: tiles.boards,
                          onMove: ref.read(boardSplitProvider.notifier).move,
                        ),
                      ),
                      if (video != null)
                        Positioned.fromRect(
                          key: const ValueKey('side-boards-video'),
                          rect:
                              rect == null
                                  ? const Rect.fromLTWH(0, 0, 320, 240)
                                  : (lifted ?? rect.topLeft) & rect.size,
                          // Out of sight it stays in place: a player that
                          // leaves the page starts over.
                          child: Offstage(
                            offstage: tiles.video == null,
                            child: video(tiles.video != null),
                          ),
                        ),
                      if (shown != null && tiles.video == null)
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: _noRoomLine,
                          child: _NoRoomForStream(),
                        ),
                    ],
                  ),
                  stream: rect == null ? null : stream,
                  rect: rect,
                );
              },
            ),
      ),
    );
  }
}

class _Cards extends StatefulWidget {
  const _Cards({
    required this.tabIds,
    required this.drop,
    required this.places,
    required this.onMove,
  });

  final void Function(String tabId, int place) onMove;

  final List<String> tabIds;
  final BoardDropPreview? drop;
  final List<Rect> places;

  @override
  State<_Cards> createState() => _CardsState();
}

class _CardsState extends State<_Cards> {
  final _controller = DesktopScrollController();

  /// The same widgets while the stream is pulled: a card is laid out again,
  /// not built again.
  final Map<String, Widget> _cards = {};

  /// A card on its way to another place, and the place under the pointer.
  ({String tabId, int place})? _moving;
  final _placesKey = GlobalKey();

  List<String> get _order {
    final moving = _moving;
    if (moving == null || !widget.tabIds.contains(moving.tabId)) {
      return widget.tabIds;
    }
    final others = [...widget.tabIds]..remove(moving.tabId);
    // A board may close while another one is on its way.
    return others..insert(math.min(moving.place, others.length), moving.tabId);
  }

  bool _mine(BoardTabDragPayload payload) =>
      payload.fromSide && widget.tabIds.contains(payload.tabId);

  void _hover(DragTargetDetails<BoardTabDragPayload> details) {
    final box = _placesKey.currentContext?.findRenderObject();
    if (!_mine(details.data) || box is! RenderBox) return;
    if (details.data.isCancelled) return _settle(keep: false);
    final pointer = box.globalToLocal(details.offset);
    var place = 0;
    for (var i = 1; i < widget.tabIds.length; i++) {
      double away(int i) => (widget.places[i].center - pointer).distanceSquared;
      if (away(i) < away(place)) place = i;
    }
    final next = (tabId: details.data.tabId, place: place);
    if (next != _moving) setState(() => _moving = next);
  }

  void _settle({required bool keep}) {
    final moving = _moving;
    if (moving == null) return;
    setState(() => _moving = null);
    if (keep) widget.onMove(moving.tabId, moving.place);
  }

  @override
  void didUpdateWidget(_Cards oldWidget) {
    super.didUpdateWidget(oldWidget);
    _cards.removeWhere((tabId, _) => !widget.tabIds.contains(tabId));
    // A new card lands after the last one: show that place, then the card.
    final appeared = oldWidget.drop == null && widget.drop != null;
    if (appeared || widget.tabIds.length > oldWidget.tabIds.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _controller.jumpTo(_controller.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final places = widget.places;
    final tabIds = _order;
    return DragTarget<BoardTabDragPayload>(
      onWillAcceptWithDetails: (details) {
        _hover(details);
        return _mine(details.data);
      },
      onMove: _hover,
      onLeave: (_) => _settle(keep: false),
      onAcceptWithDetails:
          (details) => _settle(keep: !details.data.isCancelled),
      builder:
          (context, _, _) => SingleChildScrollView(
            controller: _controller,
            child: SizedBox(
              key: _placesKey,
              height: places.isEmpty ? 0 : places.last.bottom,
              child: Stack(
                children: [
                  for (var i = 0; i < places.length; i++)
                    if (i < tabIds.length)
                      AnimatedPositioned.fromRect(
                        key: ValueKey(tabIds[i]),
                        rect: places[i],
                        // Only cards that make room glide; a pulled stream moves
                        // them with the pointer.
                        duration:
                            _moving == null
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        child: Opacity(
                          opacity: _moving?.tabId == tabIds[i] ? .4 : 1,
                          child:
                              _cards[tabIds[i]] ??= _SideBoardCard(
                                tabId: tabIds[i],
                              ),
                        ),
                      )
                    else if (widget.drop case final drop?)
                      Positioned.fromRect(
                        key: const ValueKey('side-boards-drop'),
                        rect: places[i],
                        child: _DropSlot(drop: drop),
                      ),
                ],
              ),
            ),
          ),
    );
  }
}

/// Owns whether the stream shows. One player serves the whole screen, so the
/// stream plays on while another board becomes the active one.
class _SideVideoScope extends ConsumerStatefulWidget {
  const _SideVideoScope({required this.source, required this.builder});

  final SideVideoSource? source;

  /// Gets the player, which fills its tile where it has room for one, and the
  /// smallest size it needs, null while no stream is to show.
  final Widget Function(Widget Function(bool hasRoom)? video, Size? shown)
  builder;

  @override
  ConsumerState<_SideVideoScope> createState() => _SideVideoScopeState();
}

class _SideVideoScopeState extends ConsumerState<_SideVideoScope> {
  String? _event;
  bool _available = false;
  Size _least = const Size(200, 200);
  SideVideoSource? _source;

  // Read here: by the time this closes, reading a provider is an error, and
  // the boards closing with it would be left connected.
  late final StateController<VoidCallback?> _show;

  @override
  void initState() {
    super.initState();
    _show = ref.read(sideVideoShowProvider.notifier);
  }

  void _offer(bool closed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (closed == (_show.state != null)) return;
      _show.state = closed ? () => _remember(true) : null;
    });
  }

  void _remember(bool visible) {
    final event = _source?.storageId;
    if (event == null) return;
    unawaited(
      ref
          .read(broadcastVideoVisibilityProvider(event).notifier)
          .remember(visible),
    );
  }

  @override
  void dispose() {
    final show = _show;
    scheduleMicrotask(() {
      if (show.mounted) show.state = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Between two active boards the source is missing for a frame: the
    // player stays.
    final source = _source = widget.source ?? _source;
    if (source == null) return widget.builder(null, null);
    if (_event != source.scopeKey) {
      _event = source.scopeKey;
      _available = false;
    }
    final wanted =
        ref
            .watch(broadcastVideoVisibilityProvider(source.storageId))
            .valueOrNull ??
        false;
    final shown = _available && wanted;
    _offer(_available && !wanted);
    // The same widget while its tile is pulled larger: only laid out again.
    final players = <bool, Widget>{};
    return widget.builder(
      // The scope of the board's own tab: a stream paused there stays paused
      // here, and the speaker on that tab speaks for this player.
      (hasRoom) =>
          players[hasRoom] ??= DesktopTabScope(
            tabId: source.tabId,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(shown ? 12 : 0),
              child: ColoredBox(
                color: context.chessColors.panel,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: source.build(
                    // The tile is as high as the picture needs at its width.
                    maxPlayerHeight: hasRoom ? double.infinity : null,
                    // Nothing plays that nobody can see.
                    shown: shown && hasRoom,
                    onClose: () => _remember(false),
                    onAvailable: (available) {
                      if (mounted && available != _available) {
                        setState(() => _available = available);
                      }
                    },
                    onLeastSize: (least) {
                      if (mounted && least != _least) {
                        setState(() => _least = least);
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
      shown ? _least : null,
    );
  }
}

class _NoRoomForStream extends StatelessWidget {
  const _NoRoomForStream();

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      'The stream needs more room than this window has.',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: context.chessColors.secondary, fontSize: 13),
    ),
  );
}

/// The place the dragged game will take, in the size of its card.
class _DropSlot extends StatelessWidget {
  const _DropSlot({required this.drop});

  final BoardDropPreview drop;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color:
            drop.lit
                ? Color.alphaBlend(
                  colors.accent.withValues(alpha: 0.16),
                  colors.panel,
                )
                : colors.hover,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        drop.label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: drop.lit ? colors.foreground : colors.secondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      ),
    );
  }
}

enum _OwnBoardAction { open, moveToOwnTab, remove }

/// One board beside the active one: the game card every list uses. Its Board
/// tab stays mounted and already follows the game, so the card reads what
/// that tab receives and starts no reading of its own.
class _SideBoardCard extends ConsumerStatefulWidget {
  const _SideBoardCard({required this.tabId});

  final String tabId;

  @override
  ConsumerState<_SideBoardCard> createState() => _SideBoardCardState();
}

class _SideBoardCardState extends ConsumerState<_SideBoardCard> {
  bool _closing = false;
  String? _pgn;
  String? _finalFen;

  void _activate() => ref.read(desktopTabsProvider.notifier).pick(widget.tabId);

  void _moveToOwnTab() =>
      ref.read(boardSplitProvider.notifier).remove(widget.tabId);

  Future<void> _remove() async {
    if (_closing) return;
    final id = widget.tabId;
    if (boardTabHasUnsavedAnalysis(tabId: id, read: ref.read)) {
      _closing = true;
      final confirmed = await confirmDiscardBoardAnalysis(
        context,
      ).whenComplete(() => _closing = false);
      if (!mounted || !confirmed) return;
    }
    ref.read(desktopTabsProvider.notifier).close(id);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.tabId;
    final args = ref.watch(
      boardTabGameArgsByTabIdProvider.select((byTab) => byTab[id]),
    );
    final gameId = args?.gameId;
    final live = gameId == null ? null : ref.watch(baseGameProvider(gameId));
    final game = live ?? args?.sourceGame;
    final pasted = ref.watch(
      boardTabWatchPreviewProvider.select((byTab) => byTab[id]?.pasted),
    );
    final Widget card;
    if (args != null &&
        game != null &&
        pasted == null &&
        sideCardMayLeave(args)) {
      // The tab can hold the moves of a finished game whose row has none.
      final hasMoves = pgnHasMoves(game.pgn);
      card = LiveDesktopGameCard(
        game: hasMoves ? game : game.copyWith(pgn: args.pgn),
        tournamentTitle: args.tournamentTitle,
        layout: DesktopCardLayout.grid,
        viewSource: args.viewSource,
        accessContext: args.accessContext,
        streamingEnabled: false,
        // The round's shared rows, which the board's own tab follows as well.
        liveBatchKey: LiveGamesBatchKey(
          scopeId: 'side-board',
          gameIds: [game.gameId],
        ),
        paneActive: true,
        onTap: _activate,
        onRemove: () => unawaited(_remove()),
        onMoveToOwnTab: _moveToOwnTab,
      );
    } else {
      card = DesktopGameCard(
        data: _ownBoard(id, args),
        layout: DesktopCardLayout.grid,
        allowStockfishFallback: false,
        onTap: _activate,
        onRemove: () => unawaited(_remove()),
        onContextMenu: (position) => unawaited(_showMenu(position)),
      );
    }
    final white = pasted?.white ?? args?.whiteName ?? '';
    final black = pasted?.black ?? args?.blackName ?? '';
    final label =
        white.isEmpty && black.isEmpty
            ? _title(id)
            : gameDragLabel(white, black);
    return BoardTabDragSource(
      payload: BoardTabDragPayload(
        tabId: id,
        label: label,
        fromSide: true,
        cancelled: _cancelled,
      ),
      onDragStarted: () {
        _cancelled.value = false;
        _escape.start();
      },
      onDragEnd: (_) => _escape.stop(),
      child: card,
    );
  }

  /// Not disposed with the card: a drag under way outlives it and still asks.
  final _cancelled = ValueNotifier(false);

  /// Escape gives the drag up; the card is back at once, not at the next
  /// move of the pointer.
  late final _escape = DragEscape(() {
    _cancelled.value = true;
    context.findAncestorStateOfType<_CardsState>()?._settle(keep: false);
  });

  @override
  void dispose() {
    _escape.stop();
    super.dispose();
  }

  String _title(String id) => ref.watch(
    desktopTabsProvider.select(
      (state) =>
          state.tabs.where((tab) => tab.id == id).firstOrNull?.title ?? 'Board',
    ),
  );

  /// A board with no broadcast behind it: a game from a database shows how
  /// it ended, an analysis board the position it was left at.
  GameCardData _ownBoard(String id, BoardTabGameArgs? tabArgs) {
    final preview = ref.watch(
      boardTabWatchPreviewProvider.select((byTab) => byTab[id]),
    );
    final pasted = preview?.pasted;
    // A game pasted onto the board replaced the one the tab was opened with.
    final args = pasted == null ? tabArgs : null;
    final fen = ref.watch(boardTabFenProvider.select((byTab) => byTab[id]));
    if (_pgn != args?.pgn) {
      _pgn = args?.pgn;
      _finalFen =
          pgnHasMoves(_pgn) ? resolveFinalPositionFromPgn(_pgn!)?.fen : null;
    }
    return GameCardData(
      id: args?.gameListSelectedId ?? id,
      title: _title(id),
      whiteName: args?.whiteName ?? _named(pasted?.white, 'White'),
      blackName: args?.blackName ?? _named(pasted?.black, 'Black'),
      whiteFederation: args?.whiteFederation ?? '',
      blackFederation: args?.blackFederation ?? '',
      whiteTitle: args?.whiteTitle ?? '',
      blackTitle: args?.blackTitle ?? '',
      whiteRating: args?.whiteRating ?? 0,
      blackRating: args?.blackRating ?? 0,
      whiteFideId: args?.whiteFideId,
      blackFideId: args?.blackFideId,
      fen: _finalFen ?? fen ?? args?.fenSeed,
      lastMove: _finalFen == null ? preview?.lastMove?.uci : null,
      status: switch (preview?.result) {
        '1-0' => GameStatus.whiteWins,
        '0-1' => GameStatus.blackWins,
        '1/2-1/2' => GameStatus.draw,
        _ => GameStatus.unknown,
      },
      hasStarted: true,
    );
  }

  static String _named(String? name, String fallback) =>
      name == null || name.isEmpty || name == '?' ? fallback : name;

  Future<void> _showMenu(Offset position) async {
    final picked = await showDesktopContextMenu<_OwnBoardAction>(
      context: context,
      position: position,
      entries: const [
        DesktopContextMenuItem(
          value: _OwnBoardAction.open,
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
        ),
        DesktopContextMenuItem(
          value: _OwnBoardAction.moveToOwnTab,
          icon: Icons.add_to_photos_outlined,
          label: 'Move to its own tab',
        ),
        DesktopContextMenuItem(
          value: _OwnBoardAction.remove,
          icon: Icons.close_rounded,
          label: 'Remove from this screen',
        ),
      ],
    );
    if (!mounted) return;
    switch (picked) {
      case _OwnBoardAction.open:
        _activate();
      case _OwnBoardAction.moveToOwnTab:
        _moveToOwnTab();
      case _OwnBoardAction.remove:
        await _remove();
      case null:
        break;
    }
  }
}
