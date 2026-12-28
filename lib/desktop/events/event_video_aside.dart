import 'package:chessever/desktop/widgets/bucketed_layout_builder.dart';
import 'dart:async';

import 'package:chessever/desktop/state/event_aside_state.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/desktop/widgets/tournament_standings_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Counts the page's open pickers. In the browser a stream player takes every
/// click over it, also where a picker's list hangs over it.
class EventMenusOpen extends ValueNotifier<bool> {
  EventMenusOpen() : super(false);

  int _open = 0;
  bool _disposed = false;

  void changed(bool open) {
    if (_disposed) return;
    _open += open ? 1 : -1;
    value = _open > 0;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _EventMenus extends InheritedWidget {
  const _EventMenus({required this.menus, required super.child});

  final EventMenusOpen menus;

  @override
  bool updateShouldNotify(_EventMenus oldWidget) => menus != oldWidget.menus;
}

/// An event's stream and standings beside its games, so all of them can be
/// watched at once: the flags stand on the tabs' line, the player at the page's
/// right with the standings under it, and the games scroll beside them. Each of
/// the two is there by default and closed on its own.
class EventVideoAside {
  const EventVideoAside._(this._state);

  final _EventVideoAsideHostState _state;

  static EventMenusOpen? menusOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_EventMenus>()?.menus;

  /// About a third of the page. Twitch plays nothing narrower than 400.
  static double _playerWidth(double pageWidth) =>
      (pageWidth * .34).clamp(400.0, 640.0).toDouble();

  /// A table alone needs no more than a name's room.
  static double _tableWidth(double pageWidth) => 340;

  /// The player's most height on a page of this size, or null where the
  /// games would get too little room and the player belongs in the header.
  static double? playerHeightFor(BoxConstraints page) {
    if (page.maxWidth < 880 || page.maxHeight < 560) return null;
    // In steps, so a window being resized is not rebuilt for every pixel.
    final room = ((page.maxHeight - 240) / 20).floor() * 20.0;
    return room.clamp(300.0, 360.0).toDouble();
  }

  BroadcastVideoToolbarHost get toolbarHost => _state._toolbar;
  ValueChanged<bool> get onPlayerShown => _state._playerShown;

  /// The flags, for the header's tabs line.
  Widget toolbar(double leadingInset) => ValueListenableBuilder(
    valueListenable: _state._toolbar,
    builder:
        (_, build, _) => build?.call(leadingInset) ?? const SizedBox.shrink(),
  );

  /// Whether a stream opens by itself; null until the stored choice is read.
  bool? get opensStream => _state._choice?.video;

  /// Whether the event is known to have streams.
  bool get streamsExpected => _state._streamsExpected;

  /// Whether the player should let the games and the standings load first.
  bool get playerWaits => !_state._ready;

  void streamChosen(bool open) => _state._choose(video: open);

  void _standingsChosen(bool open) => _state._choose(standings: open);

  /// Shows and hides the standings, for the games' own toolbar. Null for an
  /// event without a table.
  Widget? get standingsButton {
    if (!_state._hasTable) return null;
    final shown = _state._standingsShown;
    return DesktopSegmentFrame(
      height: 38,
      child: DesktopSegmentIconButton(
        key: const ValueKey('event-standings-toggle'),
        icon: Icons.leaderboard_rounded,
        label: shown ? 'Hide standings' : 'Show standings',
        framed: false,
        toggle: true,
        selected: shown,
        onPress: () => _standingsChosen(!shown),
      ),
    );
  }

  /// Places [player], and the standings under it or in its place.
  CollapsingHeaderAside around(Widget player, {required Widget table}) =>
      CollapsingHeaderAside(
        open: _state._playing || _state._standingsShown,
        widthFor: _state._playing ? _playerWidth : _tableWidth,
        tail: _state._tail,
        margin: PageGrid.gutter,
        child: CustomMultiChildLayout(
          delegate: _PlayerThenStandings(),
          children: [
            LayoutId(
              id: _AsidePart.player,
              child: ValueListenableBuilder(
                valueListenable: _state._menus,
                child: player,
                builder:
                    (_, open, child) =>
                        BroadcastVideoFrameCover(covered: open, child: child!),
              ),
            ),
            LayoutId(
              id: _AsidePart.standings,
              child:
                  _state._standingsShown
                      ? _AsideStandings(
                        underPlayer: _state._playing,
                        onHide: () => _standingsChosen(false),
                        table: table,
                      )
                      : const SizedBox.shrink(),
            ),
          ],
        ),
      );
}

enum _AsidePart { player, standings }

/// The player at its own height and the standings in what is left, however
/// little that is while the header still takes its share.
class _PlayerThenStandings extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final player = layoutChild(
      _AsidePart.player,
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    );
    positionChild(_AsidePart.player, Offset.zero);
    layoutChild(
      _AsidePart.standings,
      BoxConstraints.tight(
        Size(
          size.width,
          (size.height - player.height).clamp(0.0, double.infinity).toDouble(),
        ),
      ),
    );
    positionChild(_AsidePart.standings, Offset(0, player.height));
  }

  @override
  bool shouldRelayout(_PlayerThenStandings oldDelegate) => false;
}

/// Holds what a page's header and its [EventVideoAside] share.
class EventVideoAsideHost extends ConsumerStatefulWidget {
  const EventVideoAsideHost({
    super.key,
    required this.eventId,
    required this.tour,
    required this.tableTour,
    required this.offersStandings,
    required this.streamsExpected,
    required this.builder,
  });

  /// The section whose games are shown.
  final String tour;

  /// The section whose table this is; empty for several sections at once.
  final String tableTour;

  /// What the event's catalog says about its standings, for the time until
  /// the table itself is known.
  final bool offersStandings;

  /// The event is known to have streams.
  final bool streamsExpected;

  /// The event whose stream this is, as its panel's `tournamentStorageId`.
  final String eventId;

  /// Builds the page. The player's most height is null where the page is too
  /// small for a player beside the games.
  final Widget Function(double? playerHeight, EventVideoAside aside) builder;

  @override
  ConsumerState<EventVideoAsideHost> createState() =>
      _EventVideoAsideHostState();
}

class _EventVideoAsideHostState extends ConsumerState<EventVideoAsideHost> {
  final _toolbar = BroadcastVideoToolbarHost();
  final _menus = EventMenusOpen();
  final _tail = CollapsingHeaderTailExtent();
  late final _aside = EventVideoAside._(this);
  bool _playing = false;
  bool _asked = false;
  EventAsideChoice? _choice;
  bool _hasTable = false;

  /// The last answer of [tableTour]'s table, for the time it is not watched.
  bool? _tableKnown;

  /// The games are drawn and the standings are there, or have none to show.
  /// A page that is slow to get so far does not keep its stream any longer.
  static const _longestWait = Duration(seconds: 5);
  bool _ready = false;
  bool _gamesDrawn = false;
  bool _tableSettled = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _startWait();
  }

  @override
  void didUpdateWidget(EventVideoAsideHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tour != widget.tour) _startWait();
    if (oldWidget.tableTour != widget.tableTour) _tableKnown = null;
  }

  void _startWait() {
    _ready = _gamesDrawn = false;
    _wait?.cancel();
    _wait = Timer(_longestWait, _setReady);
  }

  void _setReady() {
    _wait?.cancel();
    if (mounted && !_ready) setState(() => _ready = true);
  }

  /// After the frame that shows them, so they are on screen first.
  void _checkReady() {
    if (_ready || !_gamesDrawn || !_tableSettled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_gamesDrawn && _tableSettled) _setReady();
    });
  }

  bool get _streamsExpected => widget.streamsExpected;
  bool get _standingsShown => _hasTable && (_choice?.standings ?? true);

  void _choose({bool? video, bool? standings}) => unawaited(
    ref
        .read(eventAsideChoiceProvider.notifier)
        .choose(video: video, standings: standings),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _playing = BroadcastVideoPanel.eventStreamLeftOpen(
      context,
      ref.read(streamsLeftProvider),
      widget.eventId,
    );
  }

  void _playerShown(bool shown) {
    if (mounted && shown != _playing) setState(() => _playing = shown);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _toolbar.dispose();
    _menus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _choice = ref.watch(eventAsideChoiceProvider).valueOrNull;
    return _EventMenus(
      menus: _menus,
      child: NotificationListener<EventGamesDrawn>(
        onNotification: (_) {
          _gamesDrawn = true;
          _checkReady();
          WidgetsBinding.instance.ensureVisualUpdate();
          return true;
        },
        child: BucketedLayoutBuilder<double?>(
          bucket: EventVideoAside.playerHeightFor,
          builder:
              (_, height) => Consumer(
                builder: (_, ref, _) {
                  _readTable(ref, hasRoom: height != null);
                  return widget.builder(height, _aside);
                },
              ),
        ),
      ),
    );
  }

  /// Only standings that are on the page may read their table: it is built
  /// again after every result, from the event's games and its players.
  void _readTable(WidgetRef ref, {required bool hasRoom}) {
    final tour = widget.tableTour;
    final chosen = _choice?.standings;
    final reads = tour.isNotEmpty && hasRoom && (chosen ?? false);
    if (reads) {
      _tableKnown = ref.watch(eventHasTableProvider(tour)) ?? _tableKnown;
    }
    _hasTable = tour.isNotEmpty && (_tableKnown ?? widget.offersStandings);
    _tableSettled =
        chosen != null && (!reads || _tableKnown != null || !_hasTable);
    _checkReady();
  }
}

/// The standings' own heading, with the click that closes them.
class _AsideStandings extends StatelessWidget {
  const _AsideStandings({
    required this.underPlayer,
    required this.onHide,
    required this.table,
  });

  final bool underPlayer;
  final VoidCallback onHide;
  final Widget table;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, bounds) =>
            // Less than a few rows is no table.
            bounds.maxHeight < 140
                ? const SizedBox.shrink()
                : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        8,
                        underPlayer ? 14 : 0,
                        8,
                        6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Standings',
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          DesktopHeaderIconButton(
                            key: const ValueKey('event-standings-hide'),
                            message: 'Hide standings',
                            icon: Icons.close_rounded,
                            unboxed: true,
                            onPress: onHide,
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: table),
                  ],
                ),
  );
}

/// The event's table: the board page's own compact one.
class EventAsideTable extends ConsumerWidget {
  const EventAsideTable({
    super.key,
    required this.tabId,
    required this.tourId,
    required this.eventTitle,
  });

  final String tabId;
  final String tourId;
  final String eventTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = ref.watch(
      knockoutTournamentStateProvider(
        tourId,
      ).select((format) => format.isTeamEvent),
    );
    return team
        ? DesktopCompactTeamStandingsView(
          tabId: tabId,
          tournamentId: tourId,
          tournamentTitle: eventTitle,
        )
        : TournamentStandingsView(
          tabId: tabId,
          tournamentId: tourId,
          tournamentTitle: eventTitle,
          compact: true,
        );
  }
}
