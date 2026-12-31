import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart';
import 'package:chessever/theme/app_theme.dart';

/// The title popdown uses the same order as a swipe. Each slot has the
/// phone's 168 px card and 12 px gap, even at round boundaries. Only the
/// visible slots create boards. Selection never needs a key per game.
class PhoneGamePicker extends StatelessWidget {
  const PhoneGamePicker({
    super.key,
    required this.games,
    required this.selectedId,
    required this.rounds,
    required this.title,
    required this.onSelect,
    required this.board,
    this.onLoadMore,
    this.loading = false,
    this.onChangeSource,
    this.event = true,
    this.emptyLabel = 'No other games in this round',
  });

  final List<TournamentGameSummary> games;
  final String? selectedId;
  final List<({int start, String title})> rounds;
  final String title;
  final ValueChanged<TournamentGameSummary> onSelect;
  final Widget Function(TournamentGameSummary game, double width, bool selected)
  board;
  final VoidCallback? onLoadMore;
  final bool loading;
  final VoidCallback? onChangeSource;
  final bool event;
  final String emptyLabel;

  /// The panel under the title is as high as what it holds: this, and the
  /// event's section above it where there is a choice.
  static const double height = 276;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, child: _content(context));

  Widget _content(BuildContext context) {
    if (games.isEmpty) {
      return Center(
        child:
            loading
                ? const Text('Loading games…')
                : onLoadMore == null
                ? Text(emptyLabel)
                : FTheme(
                  data: context.chessColors.forui,
                  child: FButton(
                    onPress: onLoadMore,
                    child: const Text('Retry'),
                  ),
                ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final side = math
            .min(168.0, math.min(box.maxWidth * .53, box.maxHeight - 102))
            .clamp(72.0, 168.0);
        final index = games.indexWhere((g) => g.id == selectedId);
        final selected = math.max(0, index);
        final strip = _GameStrip(
          // Recenter on a new selection, an inserted round before it, or a
          // resize. Live updates to rows leave the reader where they are.
          key: ValueKey((selectedId, selected, side, event)),
          picker: this,
          selected: selected,
          side: side,
        );
        return FTheme(
          data: context.chessColors.forui,
          child:
              box.maxHeight < side + 94
                  ? SingleChildScrollView(
                    primary: false,
                    child: SizedBox(height: side + 94, child: strip),
                  )
                  : strip,
        );
      },
    );
  }
}

class _GameStrip extends StatefulWidget {
  const _GameStrip({
    super.key,
    required this.picker,
    required this.selected,
    required this.side,
  });
  final PhoneGamePicker picker;
  final int selected;
  final double side;

  @override
  State<_GameStrip> createState() => _GameStripState();
}

class _GameStripState extends State<_GameStrip> {
  double get _stride => widget.side + 12;
  late final _scroll = ScrollController(
    initialScrollOffset: widget.selected * _stride,
    keepScrollOffset: false,
  )..addListener(_onScroll);
  late final _center = ValueNotifier(widget.selected);

  void _onScroll() {
    _center.value = (_scroll.offset / _stride).round().clamp(
      0,
      widget.picker.games.length - 1,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _center.dispose();
    super.dispose();
  }

  void _go(int index) {
    final offset = (index * _stride).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(offset);
    } else {
      _scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _heading(BuildContext context, int center, Widget? child) {
    final picker = widget.picker;
    final i = math.min(center, picker.games.length - 1);
    final rounds = picker.rounds;
    final round = rounds.lastIndexWhere((r) => r.start <= i);
    final hasRounds = round >= 0 && rounds.length > 1;
    final game = picker.games[i];
    final title = round < 0 ? picker.title : rounds[round].title;
    final label = title.isEmpty ? 'Games' : title;
    final prev = hasRounds && round > 0 ? rounds[round - 1].start : i - 1;
    final next =
        hasRounds && round + 1 < rounds.length
            ? rounds[round + 1].start
            : i + 1;
    final board = game.boardNumber;
    return Row(
      children: [
        PhoneGameIconButton(
          icon: FIcons.chevronLeft,
          label: hasRounds && round > 0 ? 'Previous round' : 'Previous board',
          onPress: prev >= 0 ? () => _go(prev) : null,
        ),
        Expanded(
          child: Center(
            child: Text(
              board == null
                  ? '$label  ·  ${i + 1} / ${picker.games.length}'
                  : '$label  ·  Board $board',
              key: const ValueKey('phone-picker-heading'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: context.chessColors.foreground,
                fontSize: 13,
              ),
            ),
          ),
        ),
        PhoneGameIconButton(
          icon: FIcons.chevronRight,
          label:
              hasRounds && round + 1 < rounds.length
                  ? 'Next round'
                  : 'Next board',
          onPress:
              next < picker.games.length ? () => _go(next) : picker.onLoadMore,
        ),
        if (picker.onChangeSource != null)
          PhoneGameIconButton(
            icon: picker.event ? FIcons.route : FIcons.trophy,
            label: picker.event ? 'Source games' : 'Event games',
            onPress: picker.onChangeSource,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final picker = widget.picker;
    final roundStarts = {
      for (final r in picker.rounds)
        if (r.start > 0) r.start,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder(valueListenable: _center, builder: _heading),
        SizedBox(
          height: widget.side + 48,
          child: LayoutBuilder(
            builder:
                (context, constraints) => ListView.builder(
                  key: const ValueKey('phone-round-boards'),
                  scrollDirection: Axis.horizontal,
                  controller: _scroll,
                  itemExtent: _stride,
                  padding: EdgeInsets.symmetric(
                    horizontal: math.max(
                      0,
                      (constraints.maxWidth - _stride) / 2,
                    ),
                  ),
                  itemCount:
                      picker.games.length +
                      (picker.onLoadMore != null || picker.loading ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == picker.games.length) {
                      return Center(
                        child:
                            picker.loading
                                ? const Text('Loading…')
                                : FButton(
                                  onPress: picker.onLoadMore,
                                  child: const Flexible(
                                    child: Text(
                                      'More games',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                      );
                    }
                    final game = picker.games[i];
                    final selected = game.id == picker.selectedId;
                    void select() {
                      if (selected) {
                        PhoneGameLayout.dismissPicker(context);
                      } else {
                        picker.onSelect(game);
                      }
                    }

                    return Stack(
                      children: [
                        if (roundStarts.contains(i))
                          Positioned(
                            left: 0,
                            top: 6,
                            bottom: 6,
                            width: 1,
                            child: ColoredBox(
                              color: context.chessColors.accent,
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: '${game.whitePlayer} vs ${game.blackPlayer}',
                            child: FTappable(
                              key: ValueKey('phone-pick-${game.id}'),
                              onPress: select,
                              child: picker.board(game, widget.side, selected),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
          ),
        ),
      ],
    );
  }
}
