import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/utils/text_line_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

export 'package:chessever/desktop/events/phone_event_swipe.dart'
    show PhoneEventTab;

/// One navigation row for both canonical Events and direct broadcast links.
/// The host owns the route. There is no second copy of the selected tab.
class PhoneEventHeader extends ConsumerWidget {
  const PhoneEventHeader({
    super.key,
    required this.title,
    this.tabs = const [],
    this.event,
    this.isLive,
    this.subtitle,
    this.controls,
    this.choices = const [],
    this.actions = const [],
    this.menuHeading,
    this.loading = false,
  });

  final String title;
  final String? subtitle;
  final GroupEventCardModel? event;
  final bool? isLive;
  final List<PhoneEventTab> tabs;
  final Widget? controls;
  final List<Widget> choices;
  final List<Widget> actions;
  final Widget? menuHeading;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shell = PhoneWebActions.maybeOf(context);
    final tournament = event;
    final starred =
        tournament != null &&
        ref.watch(isEventFavoritedProvider(tournament.id));
    final canSelect = choices.isNotEmpty;
    final hasMenu =
        actions.isNotEmpty ||
        canSelect ||
        tournament != null ||
        menuHeading != null ||
        shell != null;
    void menu() {
      showPhoneEventSheet(context, [
        menuHeading ?? _SheetTitle(title),
        if (canSelect)
          PhoneEventAction(
            label: 'Switch competition',
            icon: FIcons.rows2,
            onPress:
                () => showPhoneEventSheet(context, [
                  _SheetTitle(title),
                  ...choices,
                ]),
          ),
        if (tournament != null)
          PhoneEventAction(
            label: starred ? 'Unstar event' : 'Star event',
            icon: starred ? FIcons.starOff : FIcons.star,
            onPress:
                () => unawaited(
                  toggleDesktopEventFavorite(
                    context: context,
                    ref: ref,
                    event: tournament,
                  ),
                ),
          ),
        ...actions,
        if (shell != null) ...[
          PhoneEventAction(
            label: 'Search ChessEver',
            icon: FIcons.search,
            onPress: shell.onSearch,
          ),
          PhoneEventAction(
            label: 'Main menu',
            icon: FIcons.menu,
            onPress: () => shell.onProfile(),
          ),
        ],
      ]);
    }

    final live =
        isLive ?? tournament?.tourEventCategory == TourEventCategory.live;
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final gutter = narrow ? 22.0 : 30.0;
    final sideWidth = controls == null ? 44.0 : 88.0;
    final chipLabel = subtitle?.trim().isNotEmpty == true ? subtitle! : title;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          // Two lines of the competition's name, its padding and border.
          height: math.max(48, 2 * webTextLineHeight(context, 13.5, 1.2) + 12),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: narrow ? 0 : 8),
            child: Row(
              children: [
                // Keep the competition centered without reserving unused
                // space on pages with just the menu.
                SizedBox(
                  width: sideWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: PhoneEventButton(
                      label: 'Back',
                      icon: const Icon(FIcons.chevronLeft, size: 26),
                      onPress:
                          shell?.onBack ??
                          () =>
                              ref.read(desktopTabsProvider.notifier).showHome(),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: DesktopTappable(
                      semanticsLabel:
                          canSelect ? 'Choose competition, $title' : title,
                      onPress:
                          canSelect
                              ? () => showPhoneEventSheet(context, [
                                _SheetTitle(title),
                                ...choices,
                              ])
                              : hasMenu
                              ? menu
                              : null,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: 44,
                          maxWidth: 320,
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: DecoratedBox(
                            key: const ValueKey('event-competition'),
                            decoration: BoxDecoration(
                              color: context.chessColors.foreground.withValues(
                                alpha: .06,
                              ),
                              border: Border.all(
                                color: context.chessColors.foreground
                                    .withValues(alpha: .13),
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: narrow ? 4 : 7,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (live) ...[
                                    const LiveIndicator.dot(size: 8),
                                    const SizedBox(width: 8),
                                  ],
                                  Flexible(
                                    child: Text(
                                      chipLabel,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.chessColors.foreground,
                                        fontSize: 13.5,
                                        height: 1.2,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (canSelect) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      FIcons.chevronDown,
                                      size: 16,
                                      color: context.chessColors.secondary,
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
                ),
                if (controls != null) controls!,
                if (hasMenu)
                  PhoneEventButton(
                    label: 'Event menu',
                    icon: const Icon(FIcons.ellipsisVertical, size: 21),
                    onPress: menu,
                  )
                else
                  const SizedBox(width: 44),
              ],
            ),
          ),
        ),
        if (tabs.isNotEmpty || loading)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
            child: PhoneEventStrip(tabs: tabs, loading: loading),
          ),
      ],
    );
  }
}

class PhoneEventButton extends StatelessWidget {
  const PhoneEventButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPress,
  });
  final String label;
  final Widget icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => DesktopTooltip(
    message: label,
    child: DesktopTappable(
      semanticsLabel: label,
      onPress: onPress,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: IconTheme(
            data: IconThemeData(
              size: 22,
              color: context.chessColors.foreground,
            ),
            child: icon,
          ),
        ),
      ),
    ),
  );
}

/// Games and Standings replace the title and tabs while filtering the list.
class PhoneEventSearchBar extends StatelessWidget {
  const PhoneEventSearchBar({
    super.key,
    required this.closeLabel,
    required this.onClose,
    required this.field,
  });

  final String closeLabel;
  final VoidCallback onClose;
  final Widget field;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
    child: Row(
      children: [
        PhoneEventButton(
          label: closeLabel,
          icon: const Icon(FIcons.chevronLeft),
          onPress: onClose,
        ),
        Expanded(child: field),
      ],
    ),
  );
}

class PhoneGameViewButton extends ConsumerWidget {
  const PhoneGameViewButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(gamesListViewModeProvider);
    final label = switch (mode) {
      GamesListViewMode.gamesCard => 'Show board grid',
      GamesListViewMode.chessBoardGrid => 'Show large boards',
      GamesListViewMode.chessBoard => 'Show game cards',
    };
    return PhoneEventButton(
      label: label,
      icon: Transform.translate(
        offset: const Offset(6, 0),
        child: SvgPicture.asset(
          SvgAsset.chase_grid,
          width: 18,
          height: 18,
          colorFilter: ColorFilter.mode(
            context.chessColors.foreground,
            BlendMode.srcIn,
          ),
        ),
      ),
      onPress: () => ref.read(gamesListViewModeSwitcher).toggleViewMode(),
    );
  }
}

/// Three headings fit at a time. A drag moves the strip and the incoming
/// page together, keeping one option ahead visible where possible.
class PhoneEventStrip extends StatefulWidget {
  const PhoneEventStrip({super.key, required this.tabs, this.loading = false});
  final List<PhoneEventTab> tabs;
  final bool loading;
  @override
  State<PhoneEventStrip> createState() => _EventStripState();
}

class _EventStripState extends State<PhoneEventStrip> {
  ScrollController? _scroll;
  PhoneEventMotion? _motion;
  ({double from, double to, double pixels})? _tap;
  double _width = 0;
  int get _count => widget.loading ? 3 : widget.tabs.length;
  int get _active =>
      widget.loading ? 1 : widget.tabs.indexWhere((t) => t.selected);
  double get _position =>
      widget.loading
          ? 1
          : (_motion?.page.value ?? _active.toDouble()).clamp(
            0.0,
            (_count - 1).toDouble(),
          );
  double _centeredOffset(double page) =>
      (page - 1).clamp(0.0, (_count - 3).clamp(0, _count).toDouble()) * _width;
  double get _offset => _centeredOffset(_position);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = PhoneEventSwipe.maybeOf(context);
    if (motion != _motion) {
      _motion?.page.removeListener(_follow);
      _motion = motion;
      _motion?.page.addListener(_follow);
    }
  }

  @override
  void dispose() {
    _motion?.page.removeListener(_follow);
    _scroll?.dispose();
    super.dispose();
  }

  void _follow() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow();
      });
      return;
    }
    final scroll = _scroll;
    if (scroll == null ||
        !scroll.hasClients ||
        !scroll.position.hasContentDimensions) {
      return;
    }
    var offset = _offset;
    final tap = _tap;
    if (tap != null && _motion?.page.isAnimating == true) {
      // The strip can be scrolled independently. Start a tap from its
      // visible position instead of snapping back to the selected label.
      final t = ((_position - tap.from) / (tap.to - tap.from)).clamp(0.0, 1.0);
      offset = tap.pixels + (_centeredOffset(tap.to) - tap.pixels) * t;
    } else {
      _tap = null;
    }
    final pixels = offset.clamp(0.0, scroll.position.maxScrollExtent);
    if ((pixels - scroll.offset).abs() > .1) scroll.jumpTo(pixels);
  }

  @override
  void didUpdateWidget(PhoneEventStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loading != widget.loading ||
        oldWidget.tabs.length != widget.tabs.length ||
        oldWidget.tabs.indexWhere((t) => t.selected) != _active) {
      _follow();
    }
  }

  void _select(int index) {
    final motion = _motion;
    final scroll = _scroll;
    _tap = null;
    if (_position != index && scroll != null && scroll.hasClients) {
      _tap = (from: _position, to: index.toDouble(), pixels: scroll.offset);
    } else if (index == _active && scroll != null && scroll.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(_offset);
      } else {
        scroll.animateTo(
          _offset,
          duration: DesktopMotion.revealDuration,
          curve: DesktopMotion.smoothOut,
        );
      }
    }
    if (motion != null) {
      motion.select(index);
    } else {
      widget.tabs[index].open();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth / _count.clamp(1, 3);
        if (width != _width) {
          _width = width;
          if (_scroll != null) _follow();
        }
        _scroll ??= ScrollController(
          keepScrollOffset: false,
          initialScrollOffset: _offset,
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: context.chessColors.popup,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: ListenableBuilder(
                listenable: _motion?.page ?? const AlwaysStoppedAnimation(0.0),
                builder: (context, _) {
                  final position = _position;
                  return Stack(
                    children: [
                      if (!widget.loading)
                        PositionedDirectional(
                          start: 2,
                          top: 3,
                          bottom: 3,
                          width: width - 4,
                          child: Transform.translate(
                            offset: Offset(
                              position *
                                  width *
                                  (Directionality.of(context) ==
                                          TextDirection.rtl
                                      ? -1
                                      : 1),
                              0,
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: context.chessColors.hover,
                                borderRadius: BorderRadius.all(
                                  Radius.circular(8),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < _count; i++)
                            SizedBox(
                              width: width,
                              height: 44,
                              child: _label(i, position),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _label(int i, double position) {
    final index = widget.loading ? i - 1 : i;
    if (index < 0 || index >= widget.tabs.length) {
      return Center(
        child: Container(
          width: _width * .62,
          height: 9,
          decoration: BoxDecoration(
            color: context.chessColors.divider,
            borderRadius: BorderRadius.circular(5),
          ),
        ),
      );
    }
    final item = widget.tabs[index];
    final weight = (1 - (i - position).abs()).clamp(0.0, 1.0);
    return Semantics(
      selected: item.selected,
      child: DesktopTappable(
        onPress: widget.loading ? null : () => _select(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Opacity(
                opacity: .72 + .28 * weight,
                child:
                    item.label.isEmpty
                        ? const EventTabNamePending()
                        : Text(
                          item.label,
                          maxLines: 1,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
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

/// Stands in for a tab's name, as wide as the usual one, until it is known
/// whether the tab holds Standings or Players.
class EventTabNamePending extends StatelessWidget {
  const EventTabNamePending({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading tab name',
    child: Container(
      width: 62,
      height: 9,
      decoration: BoxDecoration(
        color: context.chessColors.divider,
        borderRadius: BorderRadius.circular(5),
      ),
    ),
  );
}

void showPhoneEventSheet(BuildContext context, List<Widget> children) {
  unawaited(
    showDesktopBottomSheet<void>(
      context: context,
      mainAxisMaxRatio: .82,
      builder:
          (context) => ColoredBox(
            color: context.chessColors.panel,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.chessColors.secondary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 16, 8, 5),
    child: Text(
      title,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: context.chessColors.secondary,
        fontSize: 14,
      ),
    ),
  );
}

class PhoneEventAction extends StatelessWidget {
  const PhoneEventAction({
    super.key,
    required this.label,
    required this.onPress,
    this.icon,
    this.selected = false,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: DesktopTappable(
      onPress: () {
        Navigator.of(context).pop();
        onPress();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              if (icon != null || selected) ...[
                Icon(
                  selected ? FIcons.check : icon,
                  size: 19,
                  color:
                      selected
                          ? context.chessColors.accent
                          : context.chessColors.secondary,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color:
                        selected
                            ? context.chessColors.accent
                            : context.chessColors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
