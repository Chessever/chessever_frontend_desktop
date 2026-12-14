import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_unread_anchor.dart';
import 'package:chessever/theme/app_theme.dart';

/// The shell owns history, search and chat. Home only switches among its
/// three local pages. Never create a second Navigator for the phone.
class PhoneWebActions extends InheritedWidget {
  const PhoneWebActions({
    super.key,
    this.onBack,
    required this.onSearch,
    required this.onProfile,
    required this.onBotvinnik,
    required this.onPane,
    required super.child,
  });

  final VoidCallback? onBack;
  final VoidCallback onSearch;
  final void Function({VoidCallback? onTodayOptions}) onProfile;
  final VoidCallback onBotvinnik;
  final ValueChanged<DesktopPane> onPane;

  static PhoneWebActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneWebActions>();

  @override
  bool updateShouldNotify(PhoneWebActions oldWidget) =>
      onBack != oldWidget.onBack ||
      onSearch != oldWidget.onSearch ||
      onProfile != oldWidget.onProfile ||
      onBotvinnik != oldWidget.onBotvinnik ||
      onPane != oldWidget.onPane;
}

enum PhoneDockDestination { home, events }

/// Reserves space below the mobile workspace for the same dock Home uses.
class PhoneWorkspaceDock extends ConsumerWidget {
  const PhoneWorkspaceDock({
    super.key,
    required this.activeTab,
    required this.keyboardVisible,
    required this.onHome,
    required this.onEvents,
    required this.onProfile,
    required this.onBotvinnik,
  });

  final TabKind? activeTab;
  final bool keyboardVisible;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback onProfile;
  final VoidCallback onBotvinnik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showDock = switch (activeTab) {
      TabKind.events => MediaQuery.sizeOf(context).height >= 500,
      TabKind.rankings || TabKind.players || TabKind.news => true,
      _ => false,
    };
    if (!showDock ||
        !isCompactWebLayout(context) ||
        keyboardVisible ||
        ref.watch(botvinnikDockVisibleProvider)) {
      return const SizedBox.shrink();
    }

    return PhoneRootDock(
      selected:
          activeTab == TabKind.events ? PhoneDockDestination.events : null,
      onHome: onHome,
      onEvents: onEvents,
      onProfile: onProfile,
      onBotvinnik: onBotvinnik,
    );
  }
}

class PhoneRootDock extends ConsumerWidget {
  const PhoneRootDock({
    super.key,
    required this.selected,
    required this.onHome,
    required this.onEvents,
    required this.onProfile,
    required this.onBotvinnik,
  });

  final PhoneDockDestination? selected;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback onProfile;
  final VoidCallback onBotvinnik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled =
        ChatApi.buildEnabled &&
        (ref.watch(botvinnikEnabledProvider).valueOrNull ?? true);
    return PhoneDock(
      selected: selected,
      onHome: onHome,
      onEvents: onEvents,
      onBotvinnik: enabled ? onBotvinnik : null,
      onProfile: onProfile,
      showProfile: ref.watch(phoneHasAccountProvider),
    );
  }
}

/// Same 56-point capsule, inset, spacing and icon sizes as HomeNavDock
/// on the phone. The enclosing web shell already consumes the safe area.
class PhoneDock extends StatelessWidget {
  const PhoneDock({
    super.key,
    required this.selected,
    required this.onHome,
    required this.onEvents,
    required this.onBotvinnik,
    required this.onProfile,
    this.showProfile = false,
  });

  final PhoneDockDestination? selected;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback? onBotvinnik;
  final VoidCallback onProfile;
  final bool showProfile;

  @override
  Widget build(BuildContext context) {
    final homeSelected = selected == PhoneDockDestination.home;
    final eventsSelected = selected == PhoneDockDestination.events;
    Widget item(
      String label,
      Widget mark,
      VoidCallback press, {
      bool selected = false,
    }) => Expanded(
      child: Semantics(
        selected: selected,
        child: DesktopTappable(
          key: ValueKey('phone-dock-$label'),
          semanticsLabel: label,
          onPress: press,
          borderRadius: BorderRadius.circular(26),
          hoverColor: kBlack3Color,
          child: Center(child: ExcludeSemantics(child: mark)),
        ),
      ),
    );
    Widget svg(String name, bool selected) => SvgPicture.asset(
      'assets/svgs/${name}_nav.svg',
      width: 28,
      height: 28,
      colorFilter: ColorFilter.mode(
        selected ? kWhiteColor : kWhiteColor70,
        BlendMode.srcIn,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Container(
        height: 56,
        constraints: const BoxConstraints(maxWidth: 440),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xDC28282C),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0x30FFFFFF)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    item(
                      'Home',
                      Icon(
                        FIcons.house,
                        size: 32,
                        color: homeSelected ? kWhiteColor : kWhiteColor70,
                      ),
                      onHome,
                      selected: homeSelected,
                    ),
                    item(
                      'Events',
                      svg('events', eventsSelected),
                      onEvents,
                      selected: eventsSelected,
                    ),
                    if (onBotvinnik != null)
                      item('Botvinnik', svg('botvinnik', false), onBotvinnik!),
                    if (showProfile)
                      item(
                        'Profile',
                        const DesktopInboxUnreadAnchor(
                          child: DesktopUserAvatar(size: 32),
                        ),
                        onProfile,
                      )
                    else
                      item(
                        'Menu',
                        const Icon(
                          compactMenuIcon,
                          size: 30,
                          color: kWhiteColor70,
                        ),
                        onProfile,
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

enum _Page {
  space('My Space'),
  today('Today'),
  discovery('Discovery');

  const _Page(this.title);
  final String title;
}

/// Horizontal navigation stays inside the page viewport. A child carousel
/// wins its own drag arena, and vertical drags belong to the current list.
class PhoneWebHome extends StatefulWidget {
  const PhoneWebHome({
    super.key,
    required this.today,
    required this.space,
    required this.discovery,
    required this.onTodayTop,
    required this.onSearch,
    this.liveFirst = false,
    this.onLiveFirst,
    required this.dockBuilder,
  });

  // Clear the 72pt dock, 16pt margin, two 58pt buttons and their 12pt gap.
  static const double todayBottomPadding = 224;

  final Widget today;
  final Widget space;
  final Widget discovery;
  final bool liveFirst;
  final VoidCallback? onLiveFirst;
  final VoidCallback onTodayTop;
  final VoidCallback onSearch;
  final Widget Function(VoidCallback onHome) dockBuilder;

  @override
  State<PhoneWebHome> createState() => _PhoneWebHomeState();
}

class _PhoneWebHomeState extends State<PhoneWebHome> {
  final _pages = PageController(
    initialPage: _Page.today.index,
    keepPage: false,
  );
  final _space = ScrollController();
  final _discovery = ScrollController();
  _Page _page = _Page.today;
  bool _hidden = false;

  @override
  void dispose() {
    _space.dispose();
    _discovery.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _select(_Page page) {
    if (_page != page) {
      _pages.jumpToPage(page.index);
    } else if (page == _Page.today) {
      widget.onTodayTop();
    } else {
      final controller = page == _Page.space ? _space : _discovery;
      if (controller.hasClients) {
        controller.animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    }
  }

  bool _onScroll(UserScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }
    final hide =
        notification.direction == ScrollDirection.reverse &&
        metrics.extentAfter > 16 &&
        metrics.maxScrollExtent > 100;
    if (_hidden != hide) setState(() => _hidden = hide);
    return false;
  }

  Widget _shortcuts(_Page page, ScrollController controller, Widget content) =>
      SingleChildScrollView(
        key: PageStorageKey(page),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 154),
        child: content,
      );

  @override
  Widget build(BuildContext context) {
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 210);
    final tabs = _Titles(controller: _pages, page: _page, onTap: _select);
    return Column(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 0), child: tabs),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) {
                  if (_hidden &&
                      n.metrics.axis == Axis.vertical &&
                      (n.metrics.extentBefore <= 0 ||
                          n.metrics.extentAfter <= 16)) {
                    setState(() => _hidden = false);
                  }
                  return false;
                },
                child: NotificationListener<UserScrollNotification>(
                  onNotification: _onScroll,
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (index) {
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _page = _Page.values[index];
                        _hidden = false;
                      });
                    },
                    children: [
                      _shortcuts(_Page.space, _space, widget.space),
                      _RetainedToday(
                        active: _page == _Page.today,
                        child: widget.today,
                      ),
                      _shortcuts(_Page.discovery, _discovery, widget.discovery),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: ExcludeFocus(
                  excluding: _hidden,
                  child: ExcludeSemantics(
                    excluding: _hidden,
                    child: IgnorePointer(
                      ignoring: _hidden,
                      child: AnimatedSlide(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        offset: _hidden ? const Offset(0, 1.1) : Offset.zero,
                        child: _HomeActions(
                          onSearch: widget.onSearch,
                          onLiveFirst:
                              _page == _Page.today ? widget.onLiveFirst : null,
                          liveFirst: widget.liveFirst,
                          dock: widget.dockBuilder(() => _select(_Page.today)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Home's dock and buttons slide as one. Only the individual controls take
/// taps, so boards under the rest of this overlay still accept gestures.
class _HomeActions extends StatelessWidget {
  const _HomeActions({
    required this.onSearch,
    required this.onLiveFirst,
    required this.liveFirst,
    required this.dock,
  });

  final VoidCallback onSearch;
  final VoidCallback? onLiveFirst;
  final bool liveFirst;
  final Widget dock;

  @override
  Widget build(BuildContext context) {
    // InkFabSize.regular in the phone app, adapted to the browser viewport.
    final size = MediaQuery.sizeOf(context);
    final disc = (52.0 * math.min(size.width / 393, size.height / 852)).clamp(
      50.0,
      58.0,
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        // Very short browser windows put the buttons side by side. Keep
        // both full-sized and keep Search in the trailing corner.
        const dockSlot = 72.0;
        const margin = 16.0;
        final aboveDock = bounds.maxHeight - dockSlot - margin;
        // In short landscape viewports a vertical stack covers the top
        // collection cards. Use the open space beside the centered dock.
        final besideDock = bounds.maxWidth >= 540 && bounds.maxHeight < 420;
        final buttons = Padding(
          padding: const EdgeInsetsDirectional.only(end: margin),
          child: Flex(
            mainAxisSize: MainAxisSize.min,
            direction:
                besideDock || aboveDock < 2 * disc + 12
                    ? Axis.horizontal
                    : Axis.vertical,
            spacing: 12,
            children: [
              if (onLiveFirst != null)
                PhoneGlassButton(
                  label: liveFirst ? 'Turn off Live first' : 'Live first',
                  liveFirst: liveFirst,
                  onPress: onLiveFirst!,
                  disc: disc,
                ),
              PhoneGlassButton(
                key: const ValueKey('phone-home-search'),
                label: 'Search',
                onPress: onSearch,
                disc: disc,
              ),
            ],
          ),
        );
        if (besideDock) {
          final side = 2 * disc + 12 + margin;
          return SizedBox(
            height: dockSlot,
            child: Stack(
              alignment: AlignmentDirectional.centerEnd,
              children: [
                Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: dock,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: buttons,
                ),
              ],
            ),
          );
        }
        if (aboveDock < disc) {
          return Row(children: [Expanded(child: dock), buttons]);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(alignment: AlignmentDirectional.centerEnd, child: buttons),
            const SizedBox(height: margin),
            SizedBox(height: dockSlot, child: dock),
          ],
        );
      },
    );
  }
}

/// Matches the native SearchInkFab and LiveFirstCapsule, with the web
/// shell's keyboard, tooltip and button handling.
class PhoneGlassButton extends StatelessWidget {
  const PhoneGlassButton({
    super.key,
    required this.label,
    required this.onPress,
    required this.disc,
    this.liveFirst,
  });

  final String label;
  final VoidCallback onPress;
  final double disc;
  final bool? liveFirst;

  static const _ink = Color(0xE0FFFFFF);
  static const _shadow = BoxDecoration(
    shape: BoxShape.circle,
    boxShadow: [
      BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final glyph = disc * 0.42;
    final plate = Color.lerp(
      kBackgroundColor,
      kBlack2Color,
      .5,
    )!.withValues(alpha: .58);
    return DesktopTooltip(
      message: label,
      child: Semantics(
        toggled: liveFirst,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: FTappable(
            semanticsLabel: label,
            excludeSemantics: true,
            onPress: onPress,
            style:
                (style) => style.copyWith(
                  motion:
                      (_) =>
                          reduceMotion
                              ? FTappableMotion.none
                              : FTappableMotion(
                                bounceTween: Tween<double>(begin: 1, end: .9),
                              ),
                ),
            child: SingleMotionBuilder(
              motion: const CupertinoMotion.snappy(
                duration: Duration(milliseconds: 380),
              ),
              active: !reduceMotion,
              value: liveFirst == true ? 1 : 0,
              builder: (context, value, _) {
                final t = value.clamp(0.0, 1.0);
                return Container(
                  width: disc,
                  height: disc,
                  decoration: _shadow,
                  child: CustomPaint(
                    foregroundPainter: const _GlassRim(),
                    child: ClipOval(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: ColoredBox(
                          color: Color.alphaBlend(
                            kPrimaryColor.withValues(alpha: .16 * t),
                            plate,
                          ),
                          child: Center(
                            child:
                                liveFirst == null
                                    ? SvgPicture.asset(
                                      'assets/svgs/search.svg',
                                      width: glyph,
                                      height: glyph,
                                      colorFilter: const ColorFilter.mode(
                                        _ink,
                                        BlendMode.srcIn,
                                      ),
                                    )
                                    : CustomPaint(
                                      size: Size.square(glyph),
                                      painter: _LiveGlyph(t),
                                    ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassRim extends CustomPainter {
  const _GlassRim();

  @override
  void paint(Canvas canvas, Size size) {
    const rim = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x29FFFFFF), Color(0x0AFFFFFF)],
    );
    final paint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = rim.createShader(Offset.zero & size);
    canvas.drawCircle(
      size.center(Offset.zero),
      size.shortestSide / 2 - .5,
      paint,
    );
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) => false;
}

/// The phone's 24-unit live mark. The dot stays blue while the waves
/// spread once on a toggle and take on the active color.
class _LiveGlyph extends CustomPainter {
  const _LiveGlyph(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 24;
    final center = size.center(Offset.zero);
    final spread = math.sin(math.pi * t);
    canvas.drawCircle(center, 2.9 * unit, Paint()..color = kPrimaryColor);
    final pen =
        Paint()
          ..color = Color.lerp(PhoneGlassButton._ink, kPrimaryColor, t)!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * unit
          ..strokeCap = StrokeCap.round;
    const halfSweep = 50 * math.pi / 180;
    for (final radius in [6.1 + .35 * spread, 10.5 + .7 * spread]) {
      final rect = Rect.fromCircle(center: center, radius: radius * unit);
      for (final facing in const [0.0, math.pi]) {
        canvas.drawArc(rect, facing - halfSweep, 2 * halfSweep, false, pen);
      }
    }
  }

  @override
  bool shouldRepaint(_LiveGlyph oldDelegate) => oldDelegate.t != t;
}

class _RetainedToday extends StatefulWidget {
  const _RetainedToday({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_RetainedToday> createState() => _RetainedTodayState();
}

class _RetainedTodayState extends State<_RetainedToday>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ExcludeFocus(
      excluding: !widget.active,
      child: TickerMode(enabled: widget.active, child: widget.child),
    );
  }
}

class _Titles extends StatelessWidget {
  const _Titles({
    required this.controller,
    required this.page,
    required this.onTap,
  });
  final PageController controller;
  final _Page page;
  final ValueChanged<_Page> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final tab in _Page.values)
              Expanded(
                child: Semantics(
                  selected: tab == page,
                  child: DesktopTappable(
                    onPress: () => onTap(tab),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tab.title,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight:
                                  tab == page
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                              color: kWhiteColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        IgnorePointer(
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final position =
                  controller.hasClients &&
                          controller.position.hasContentDimensions
                      ? controller.page ?? page.index.toDouble()
                      : page.index.toDouble();
              return Align(
                alignment: AlignmentDirectional(
                  position.clamp(0.0, 2.0) - 1,
                  1,
                ),
                child: const FractionallySizedBox(
                  widthFactor: 1 / 3,
                  child: Center(
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: kPrimaryColor,
                        borderRadius: BorderRadius.all(Radius.circular(3)),
                      ),
                      child: SizedBox(width: 64, height: 3),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
