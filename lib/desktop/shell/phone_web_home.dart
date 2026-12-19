import 'dart:math' as math;
import 'dart:ui' show ImageFilter, SemanticsRole;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/phone_app_banner.dart';
import 'package:chessever/desktop/shell/phone_scroll_actions.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_dock.dart'
    show botvinnikDockVisibleProvider;
import 'package:chessever/providers/group_event_category.dart' as ge;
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
    this.keyboardVisible = false,
    required this.onSearch,
    required this.onProfile,
    required this.onBotvinnik,
    required this.onPane,
    required super.child,
  });

  final VoidCallback? onBack;
  final bool keyboardVisible;
  final VoidCallback onSearch;
  final void Function({VoidCallback? onTodayOptions}) onProfile;
  final VoidCallback onBotvinnik;
  final ValueChanged<DesktopPane> onPane;

  static PhoneWebActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneWebActions>();

  // Scaffold can consume the inset before it reaches the workspace.
  static bool keyboardVisibleOf(BuildContext context) =>
      maybeOf(context)?.keyboardVisible == true ||
      MediaQuery.viewInsetsOf(context).bottom > 0;

  @override
  bool updateShouldNotify(PhoneWebActions oldWidget) =>
      onBack != oldWidget.onBack ||
      keyboardVisible != oldWidget.keyboardVisible ||
      onSearch != oldWidget.onSearch ||
      onProfile != oldWidget.onProfile ||
      onBotvinnik != oldWidget.onBotvinnik ||
      onPane != oldWidget.onPane;
}

/// These panes replace the generic toolbar with their own Back and title.
/// Their global Search stays above the dock, separate from list filters.
bool phonePaneHasFloatingSearch(TabKind? kind) =>
    kind == TabKind.rankings || kind == TabKind.playerProfile;

double _phoneSearchSize(Size size) =>
    (52.0 * math.min(size.width / 393, size.height / 852)).clamp(50.0, 58.0);

// Keep the first rating visible when the browser toolbars leave only one
// player row on screen. The dock has room on either side in landscape.
bool _searchBesideDock(Size size) => size.height < 500 && size.width >= 520;

/// Portrait Search floats inside the workspace. In landscape it sits beside
/// the dock, so listen for vertical scrolls above both siblings.
class PhoneWorkspaceColumn extends ConsumerWidget {
  const PhoneWorkspaceColumn({
    super.key,
    required this.tabs,
    required this.compact,
    required this.keyboardVisible,
    required this.children,
  });

  final DesktopTabsState tabs;
  final bool compact;
  final bool keyboardVisible;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = tabs.active?.kind;
    final browsing =
        compact && !keyboardVisible && !ref.watch(botvinnikDockVisibleProvider);
    final enabled = browsing && phonePaneHasFloatingSearch(kind);
    final id = tabs.activeId;
    final page = switch (enabled ? kind : null) {
      TabKind.rankings => ref.watch(
        rankingsLocationByTabProvider.select((pages) => pages[id]),
      ),
      TabKind.playerProfile => (
        ref.watch(
          playerProfileByTabIdProvider.select((players) => players[id]),
        ),
        ref.watch(
          playerProfileSectionByTabIdProvider.select((tabs) => tabs[id]),
        ),
      ),
      _ => null,
    };
    // Only the For You surface mounts Home's floating dock. A tournament
    // search or category view shares the tab but has no invitation slot.
    final canOffer =
        browsing &&
        appOfferPage(kind) &&
        ref.watch(webVisitorProvider) &&
        (kind != TabKind.tournaments ||
            (ref.watch(ge.selectedGroupCategoryProvider) ==
                    ge.GroupEventCategory.forYou &&
                ref.watch(
                  desktopGlobalSearchQueryProvider.select(
                    (query) => (query?.trim().length ?? 0) < 2,
                  ),
                )));
    // Keep the workspace mounted when a tab changes. The phone board owns
    // its own reading order, independent of the surrounding browsing UI.
    final landmark = !compact || kind != TabKind.board;
    return PhoneScrollScope(
      enabled: enabled,
      page: (id, kind, page),
      child: PhoneAppOfferHost(
        page: canOffer ? kind : null,
        child: Semantics(
          container: landmark,
          explicitChildNodes: landmark,
          role: landmark ? SemanticsRole.main : null,
          child: Column(children: children),
        ),
      ),
    );
  }
}

class PhoneWorkspaceSearch extends StatelessWidget {
  const PhoneWorkspaceSearch({super.key});

  @override
  Widget build(BuildContext context) {
    final search = PhoneWebActions.maybeOf(context)?.onSearch;
    if (search == null ||
        _searchBesideDock(MediaQuery.sizeOf(context)) ||
        PhoneWebActions.keyboardVisibleOf(context)) {
      return const SizedBox.shrink();
    }
    return PositionedDirectional(
      end: 12,
      bottom: 10,
      child: PhoneFloatingActions(
        child: PhoneGlassButton(
          label: 'Search',
          onPress: search,
          disc: _phoneSearchSize(MediaQuery.sizeOf(context)),
        ),
      ),
    );
  }
}

enum PhoneDockSection { home, events, profile, other }

/// Direct links go through this same decision as in-app navigation.
/// Home supplies its own floating dock. An active game uses the same strip
/// for move controls, and the back arrow remains available in its header.
PhoneDockSection? phoneWorkspaceDockSection(
  TabKind? kind, {
  required bool homeVisible,
  required bool playing,
  required bool chatVisible,
  required bool keyboardVisible,
}) {
  if (homeVisible ||
      chatVisible ||
      keyboardVisible ||
      kind == TabKind.board ||
      (kind == TabKind.play && playing)) {
    return null;
  }
  return switch (kind) {
    TabKind.events ||
    TabKind.eventDetail ||
    TabKind.tournamentDetail ||
    TabKind.calendar => PhoneDockSection.events,
    TabKind.userProfile => PhoneDockSection.profile,
    TabKind.tournaments => PhoneDockSection.home,
    _ => PhoneDockSection.other,
  };
}

void openPhoneHome(WidgetRef ref) {
  ref.read(desktopGlobalSearchQueryProvider.notifier).state = null;
  ref.read(ge.selectedGroupCategoryProvider.notifier).state =
      ge.GroupEventCategory.forYou;
  ref.read(desktopTabsProvider.notifier).showHome();
}

/// A single in-flow dock keeps the final row of any list tappable. Keyboard
/// and chat changes are watched here rather than rebuilding the workspace.
class PhoneWorkspaceDock extends ConsumerWidget {
  const PhoneWorkspaceDock({
    super.key,
    required this.tabs,
    this.keyboardVisible = false,
    required this.onSearch,
    required this.onEvents,
    required this.onProfile,
    required this.onBotvinnik,
  });

  final DesktopTabsState tabs;
  final bool keyboardVisible;
  final VoidCallback onSearch;
  final VoidCallback onEvents;
  final VoidCallback onProfile;
  final VoidCallback onBotvinnik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = tabs.active?.kind;
    final section = phoneWorkspaceDockSection(
      kind,
      homeVisible: tabs.isHomeVisible,
      playing:
          kind == TabKind.play &&
          ref.watch(
            playSessionArgsByTabIdProvider.select(
              (sessions) => sessions.containsKey(tabs.activeId),
            ),
          ),
      chatVisible: ref.watch(botvinnikDockVisibleProvider),
      keyboardVisible:
          keyboardVisible || MediaQuery.viewInsetsOf(context).bottom > 0,
    );
    if (section == null) return const SizedBox.shrink();
    final dock = PhoneRootDock(
      section: section,
      onHome: () => openPhoneHome(ref),
      onEvents: onEvents,
      onProfile: onProfile,
      onBotvinnik: onBotvinnik,
    );
    if (!phonePaneHasFloatingSearch(kind) ||
        !_searchBesideDock(MediaQuery.sizeOf(context))) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [const PhoneAppOfferSlot(home: false), dock],
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 48),
          child: dock,
        ),
        PositionedDirectional(
          end: 10,
          child: PhoneFloatingActions(
            child: PhoneGlassButton(
              label: 'Search',
              onPress: onSearch,
              disc: 44,
            ),
          ),
        ),
      ],
    );
  }
}

class PhoneRootDock extends ConsumerWidget {
  const PhoneRootDock({
    super.key,
    required this.section,
    required this.onHome,
    required this.onEvents,
    required this.onProfile,
    required this.onBotvinnik,
  });

  final PhoneDockSection section;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback onProfile;
  final VoidCallback onBotvinnik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final enabled =
        ChatApi.buildEnabled &&
        (ref.watch(botvinnikEnabledProvider).valueOrNull ?? true);
    return PhoneDock(
      section: section,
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
    required this.section,
    required this.onHome,
    required this.onEvents,
    required this.onBotvinnik,
    required this.onProfile,
    this.showProfile = false,
  });

  final PhoneDockSection section;
  final VoidCallback onHome;
  final VoidCallback onEvents;
  final VoidCallback? onBotvinnik;
  final VoidCallback onProfile;
  final bool showProfile;

  @override
  Widget build(BuildContext context) {
    final home = section == PhoneDockSection.home;
    final events = section == PhoneDockSection.events;
    final short = MediaQuery.sizeOf(context).height < 500;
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
          onPress: () {
            WebEvent.navigationClick.track(WebPlacement.dock);
            press();
          },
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
      padding: EdgeInsets.fromLTRB(16, 4, 16, short ? 4 : 12),
      child: Container(
        height: short ? 44 : 56,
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
                        color: home ? kWhiteColor : kWhiteColor70,
                      ),
                      onHome,
                      selected: home,
                    ),
                    item(
                      'Events',
                      svg('events', events),
                      onEvents,
                      selected: events,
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
                        selected: section == PhoneDockSection.profile,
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

/// Phone Home's three pages, in their swipe order.
enum PhoneHomePage {
  space('My Space'),
  today('Today'),
  discovery('Discovery');

  const PhoneHomePage(this.title);
  final String title;
}

/// The page phone Home shows. The browser address follows it (Discovery is
/// `/discovery`, see `desktopWebLocationProvider`), and an arrival at a
/// Home page's address selects it, so a shared Discovery link opens
/// Discovery rather than the Today feed.
final phoneHomePageProvider = StateProvider<PhoneHomePage>(
  (ref) => PhoneHomePage.today,
);

/// Horizontal navigation stays inside the page viewport. A child carousel
/// wins its own drag arena, and vertical drags belong to the current list.
class PhoneWebHome extends ConsumerStatefulWidget {
  const PhoneWebHome({
    super.key,
    required this.today,
    required this.space,
    required this.discovery,
    required this.onTodayTop,
    required this.onSearch,
    this.liveFirst = false,
    this.onLiveFirst,
    this.openOnDiscovery = false,
    required this.dockBuilder,
  });

  // Keep the final board above the dock and its margin.
  static const double todayBottomPadding = 88;

  final Widget today;
  final Widget space;
  final Widget discovery;
  final bool liveFirst;
  final VoidCallback? onLiveFirst;
  final VoidCallback onTodayTop;
  final VoidCallback onSearch;
  final Widget Function(VoidCallback onHome) dockBuilder;

  /// Opens on Discovery instead of Today. Home comes back here after a
  /// Discovery tile that replaced it (Tournaments) is left with Back.
  /// Read once, when Home mounts.
  final bool openOnDiscovery;

  @override
  ConsumerState<PhoneWebHome> createState() => _PhoneWebHomeState();
}

class _PhoneWebHomeState extends ConsumerState<PhoneWebHome> {
  late PhoneHomePage _page =
      widget.openOnDiscovery
          ? PhoneHomePage.discovery
          : ref.read(phoneHomePageProvider);
  late final _pages = PageController(initialPage: _page.index, keepPage: false);
  final _space = ScrollController();
  final _discovery = ScrollController();
  bool _hidden = false;
  bool _hasOffer = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final offer = PhoneAppOfferHost.bannerOf(context, home: true) != null;
    // Reveal the dock once, after the user has stopped scrolling. The next
    // downward scroll hides the whole group as usual.
    if (offer && !_hasOffer) _hidden = false;
    _hasOffer = offer;
  }

  @override
  void dispose() {
    _space.dispose();
    _discovery.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _select(PhoneHomePage page) {
    WebEvent.navigationClick.track(WebPlacement.dock);
    if (_page != page) {
      _pages.jumpToPage(page.index);
    } else if (page == PhoneHomePage.today) {
      widget.onTodayTop();
    } else {
      final controller = page == PhoneHomePage.space ? _space : _discovery;
      if (controller.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          controller.jumpTo(0);
          return;
        }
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

  Widget _shortcuts(
    PhoneHomePage page,
    ScrollController controller,
    Widget content,
  ) => SingleChildScrollView(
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
    // History (Back to a Home page) and arrivals select a page from outside.
    ref.listen(phoneHomePageProvider, (_, next) {
      if (next != _page && _pages.hasClients) _pages.jumpToPage(next.index);
    });
    final tabs = PhoneSectionTitles(
      controller: _pages,
      labels: [for (final page in PhoneHomePage.values) page.title],
      selected: _page.index,
      onTap: (index) => _select(PhoneHomePage.values[index]),
      position:
          () =>
              _pages.hasClients && _pages.position.hasContentDimensions
                  ? _pages.page ?? _page.index.toDouble()
                  : _page.index.toDouble(),
    );
    return Column(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 0), child: tabs),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: PhoneListTools(
            searchKey: const ValueKey('phone-home-search'),
            searchLabel: 'Search ChessEver',
            onSearch: widget.onSearch,
            onLiveFirst:
                _page == PhoneHomePage.today ? widget.onLiveFirst : null,
            liveFirst: widget.liveFirst,
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Home floats its dock over the page. Leave the last row
              // reachable even while the invitation is above the dock.
              Padding(
                padding: EdgeInsets.only(
                  bottom:
                      _hasOffer && !_hidden
                          ? PhoneAppBanner.clearance(context)
                          : 0,
                ),
                child: NotificationListener<ScrollUpdateNotification>(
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
                        WebEvent.sectionSelect.track(WebPlacement.dock);
                        FocusScope.of(context).unfocus();
                        final page = PhoneHomePage.values[index];
                        setState(() {
                          _page = page;
                          _hidden = false;
                        });
                        ref.read(phoneHomePageProvider.notifier).state = page;
                      },
                      children: [
                        _shortcuts(PhoneHomePage.space, _space, widget.space),
                        _RetainedToday(
                          active: _page == PhoneHomePage.today,
                          child: widget.today,
                        ),
                        _shortcuts(
                          PhoneHomePage.discovery,
                          _discovery,
                          widget.discovery,
                        ),
                      ],
                    ),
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
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const PhoneAppOfferSlot(home: true),
                            SizedBox(
                              height: 72,
                              child: widget.dockBuilder(
                                () => _select(PhoneHomePage.today),
                              ),
                            ),
                          ],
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

/// Search and sort stay in the list header, clear of boards and clocks.
/// A stable leading slot preserves the scroll position when search opens.
class PhoneListTools extends StatelessWidget {
  const PhoneListTools({
    super.key,
    required this.searchKey,
    required this.searchLabel,
    required this.onSearch,
    this.liveFirst = false,
    this.onLiveFirst,
  });

  final Key searchKey;
  final String searchLabel;
  final VoidCallback onSearch;
  final bool liveFirst;
  final VoidCallback? onLiveFirst;

  @override
  Widget build(BuildContext context) => FTheme(
    data: FThemes.zinc.dark,
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: _ListAction(
            key: searchKey,
            icon: FIcons.search,
            label: searchLabel,
            onPress: onSearch,
          ),
        ),
        if (onLiveFirst case final toggle?)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .43,
            ),
            child: _ListAction(
              key: const ValueKey('event-live-first'),
              icon: FIcons.radio,
              label: 'Live first',
              onPress: toggle,
              toggled: liveFirst,
            ),
          ),
      ],
    ),
  );
}

class _ListAction extends StatelessWidget {
  const _ListAction({
    required super.key,
    required this.icon,
    required this.label,
    required this.onPress,
    this.toggled,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPress;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final active = toggled == true;
    return Semantics(
      container: true,
      label: label,
      toggled: toggled,
      button: toggled == null,
      onTap: onPress,
      excludeSemantics: true,
      child: FTappable.static(
        onPress: onPress,
        builder: (context, states, child) {
          final focus = states.contains(WidgetState.focused);
          final highlight =
              states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered);
          final fg =
              active
                  ? kPrimaryColor
                  : highlight
                  ? kWhiteColor
                  : kWhiteColor70;
          return Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color:
                  active
                      ? kPrimaryColor.withValues(alpha: highlight ? .16 : .10)
                      : highlight
                      ? kBlack3Color
                      : kBlack2Color,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    focus
                        ? kPrimaryColor
                        : active
                        ? kPrimaryColor.withValues(alpha: .5)
                        : kDividerColor,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Icon(icon, size: 17, color: fg),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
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

/// The three pinned pages on Home and Events share a finger-following underline.
class PhoneSectionTitles extends StatelessWidget {
  const PhoneSectionTitles({
    super.key,
    required this.controller,
    required this.labels,
    required this.selected,
    required this.position,
    required this.onTap,
  }) : assert(labels.length == 3);
  final Listenable controller;
  final List<String> labels;
  final int selected;
  final double Function() position;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, label) in labels.indexed)
              Expanded(
                child: Semantics(
                  selected: index == selected,
                  child: DesktopTappable(
                    onPress: () => onTap(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight:
                                  index == selected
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
              final offset = position();
              return Align(
                alignment: AlignmentDirectional(offset.clamp(0.0, 2.0) - 1, 1),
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
