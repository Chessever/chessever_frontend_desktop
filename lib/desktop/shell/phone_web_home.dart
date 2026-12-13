import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_unread_anchor.dart';
import 'package:chessever/theme/app_theme.dart';

/// The shell owns history, search and chat. Home only switches among its
/// three local pages. Never create a second Navigator for the phone.
class PhoneWebActions extends InheritedWidget {
  const PhoneWebActions({
    super.key,
    required this.onSearch,
    required this.onProfile,
    required this.onBotvinnik,
    required this.onPane,
    required super.child,
  });

  final VoidCallback onSearch;
  final VoidCallback onProfile;
  final VoidCallback onBotvinnik;
  final ValueChanged<DesktopPane> onPane;

  static PhoneWebActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneWebActions>();

  @override
  bool updateShouldNotify(PhoneWebActions oldWidget) =>
      onSearch != oldWidget.onSearch ||
      onProfile != oldWidget.onProfile ||
      onBotvinnik != oldWidget.onBotvinnik ||
      onPane != oldWidget.onPane;
}

class PhoneRootDock extends ConsumerWidget {
  const PhoneRootDock({
    super.key,
    required this.events,
    required this.onHome,
    required this.onEvents,
    required this.onProfile,
    required this.onBotvinnik,
  });

  final bool events;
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
      events: events,
      onHome: onHome,
      onEvents: onEvents,
      onBotvinnik: enabled ? onBotvinnik : null,
      onProfile: onProfile,
      avatar: const DesktopInboxUnreadAnchor(
        child: DesktopUserAvatar(size: 32),
      ),
    );
  }
}

/// Same 56-point capsule, inset, spacing and icon sizes as HomeNavDock
/// on the phone. The enclosing web shell already consumes the safe area.
class PhoneDock extends StatelessWidget {
  const PhoneDock({
    super.key,
    required this.events,
    required this.onHome,
    required this.onEvents,
    required this.onBotvinnik,
    required this.onProfile,
    required this.avatar,
  });

  final bool events;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback? onBotvinnik;
  final VoidCallback onProfile;
  final Widget avatar;

  @override
  Widget build(BuildContext context) {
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
                        color: events ? kWhiteColor70 : kWhiteColor,
                      ),
                      onHome,
                      selected: !events,
                    ),
                    item(
                      'Events',
                      svg('events', events),
                      onEvents,
                      selected: events,
                    ),
                    if (onBotvinnik != null)
                      item('Botvinnik', svg('botvinnik', false), onBotvinnik!),
                    item('Profile', avatar, onProfile),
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
    required this.todayControls,
    required this.dockBuilder,
  });

  final Widget today;
  final Widget space;
  final Widget discovery;
  final Widget todayControls;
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
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        child: content,
      );

  @override
  Widget build(BuildContext context) {
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 210);
    final tabs = _Titles(controller: _pages, page: _page, onTap: _select);
    final tools = Row(
      children: [
        Expanded(
          child: DesktopTappable(
            semanticsLabel: 'Search',
            onPress: widget.onSearch,
            child: ExcludeSemantics(
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: kBlack3Color,
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: const Row(
                  children: [
                    Icon(FIcons.search, size: 18, color: kWhiteColor70),
                    SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        'Search',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kWhiteColor70, fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_page == _Page.today) ...[
          const SizedBox(width: 8),
          widget.todayControls,
        ],
      ],
    );
    return Column(
      children: [
        // Keep controls clear of clocks and board tap targets. Short
        // landscape windows fit the entire header on one line.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: LayoutBuilder(
            builder: (context, bounds) {
              if (bounds.maxWidth >= 590) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: tabs),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: tools),
                  ],
                );
              }
              return Column(
                children: [tabs, const SizedBox(height: 12), tools],
              );
            },
          ),
        ),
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
                child: AnimatedSlide(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  offset: _hidden ? const Offset(0, 1.2) : Offset.zero,
                  child: widget.dockBuilder(() => _select(_Page.today)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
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
                      padding: const EdgeInsets.symmetric(horizontal: 8),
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

class PhoneHomeButton extends StatelessWidget {
  const PhoneHomeButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPress,
    this.active = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPress;
  final bool active;

  @override
  Widget build(BuildContext context) => DesktopTappable(
    semanticsLabel: label,
    onPress: onPress,
    child: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? kPrimaryColor : kBlack3Color,
      ),
      child: Icon(icon, color: active ? kBlackColor : kWhiteColor, size: 22),
    ),
  );
}
