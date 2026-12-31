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
import 'package:chessever/desktop/events/desktop_events.dart'
    show eventDirectoryByTabProvider, eventLocationByTabProvider;
import 'package:chessever/desktop/state/active_tournament.dart'
    show tournamentDetailSegmentByTabIdProvider;
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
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

/// Where the dock slides away with the header while the page scrolls.
bool _slidingDock(TabKind? kind) =>
    kind == TabKind.favorites ||
    kind == TabKind.headToHead ||
    kind == TabKind.events ||
    kind == TabKind.eventDetail ||
    kind == TabKind.tournamentDetail;

const _dockSlideDuration = Duration(milliseconds: 210);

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
    final hideDock =
        browsing &&
        _slidingDock(kind) &&
        !MediaQuery.accessibleNavigationOf(context);
    final enabled = hideDock || browsing && phonePaneHasFloatingSearch(kind);
    final id = tabs.activeId;
    final page = switch (enabled ? kind : null) {
      TabKind.events => ref.watch(
        eventDirectoryByTabProvider.select((pages) => pages[id]),
      ),
      TabKind.eventDetail => ref.watch(
        eventLocationByTabProvider.select((pages) {
          final location = pages[id];
          // Round changes can follow the boards while the reader scrolls.
          return (
            location?.slug,
            location?.section,
            location?.coverage,
            location?.tour,
            location?.edition,
          );
        }),
      ),
      TabKind.favorites => ref.watch(selectedFavoritesModeProvider),
      TabKind.tournamentDetail when id != null => ref.watch(
        tournamentDetailSegmentByTabIdProvider(id),
      ),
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
    final history = page is RankingsLocation && page.page.isHistory;
    // Only the For You surface mounts Home's floating dock. A tournament
    // search or category view shares the tab but has no invitation slot.
    final canOffer =
        browsing &&
        !history &&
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
    final workspace = Semantics(
      container: landmark,
      explicitChildNodes: landmark,
      role: landmark ? SemanticsRole.main : null,
      child: Column(children: children),
    );
    return PhoneAppOfferHost(
      page: canOffer ? kind : null,
      child: Builder(
        builder: (context) {
          // Like Home, reveal a newly arrived invitation with its dock once.
          final offer =
              hideDock &&
              PhoneAppOfferHost.bannerOf(context, home: false) != null;
          return PhoneScrollScope(
            enabled: enabled && !history,
            page: (id, kind, page, offer),
            child: workspace,
          );
        },
      ),
    );
  }
}

class PhoneWorkspaceSearch extends ConsumerWidget {
  const PhoneWorkspaceSearch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = PhoneWebActions.maybeOf(context)?.onSearch;
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId),
    );
    final history = ref.watch(
      rankingsLocationByTabProvider.select(
        (pages) => pages[active]?.page.isHistory == true,
      ),
    );
    if (search == null ||
        history ||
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
    final page =
        kind == TabKind.rankings
            ? ref.watch(
              rankingsLocationByTabProvider.select(
                (pages) => pages[tabs.activeId]?.page,
              ),
            )
            : null;
    if (page?.isHistory == true && ref.watch(activeRankingsFocusProvider)) {
      return const SizedBox.shrink();
    }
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
    if (page?.isHistory == true ||
        !phonePaneHasFloatingSearch(kind) ||
        !_searchBesideDock(MediaQuery.sizeOf(context))) {
      final group = Column(
        mainAxisSize: MainAxisSize.min,
        children: [const PhoneAppOfferSlot(home: false), dock],
      );
      if (!_slidingDock(kind)) return group;
      // This dock is in the workspace column. Shrink its slot as it slides
      // below the screen so the list gets the room back.
      final hidden = PhoneScrollScope.hiddenOf(context);
      return ExcludeFocus(
        excluding: hidden,
        child: ExcludeSemantics(
          excluding: hidden,
          child: IgnorePointer(
            ignoring: hidden,
            child: TweenAnimationBuilder<double>(
              duration:
                  MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _dockSlideDuration,
              curve: Curves.easeOutCubic,
              tween: Tween(end: hidden ? 0.0 : 1.0),
              child: group,
              builder:
                  (_, value, child) => ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: value,
                      child: child,
                    ),
                  ),
            ),
          ),
        ),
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

  static EdgeInsets _insets(Size size) =>
      EdgeInsets.fromLTRB(16, 4, 16, size.height < 500 ? 4 : 12);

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
          hoverColor: context.chessColors.hover,
          child: Center(child: ExcludeSemantics(child: mark)),
        ),
      ),
    );
    Widget svg(String name, bool selected) => SvgPicture.asset(
      'assets/svgs/${name}_nav.svg',
      width: 28,
      height: 28,
      colorFilter: ColorFilter.mode(
        selected
            ? context.chessColors.foreground
            : context.chessColors.secondary,
        BlendMode.srcIn,
      ),
    );

    return Padding(
      padding: _insets(MediaQuery.sizeOf(context)),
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
                color:
                    context.chessColors.isLight
                        ? context.chessColors.panel.withValues(alpha: .96)
                        : const Color(0xDC28282C),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color:
                      context.chessColors.isLight
                          ? context.chessColors.divider
                          : const Color(0x30FFFFFF),
                ),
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
                        color:
                            home
                                ? context.chessColors.foreground
                                : context.chessColors.secondary,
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
                        Icon(
                          compactMenuIcon,
                          size: 30,
                          color: context.chessColors.secondary,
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
            : _dockSlideDuration;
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
                        child: _HomeActions(
                          onSearch: widget.onSearch,
                          onLiveFirst:
                              _page == PhoneHomePage.today
                                  ? widget.onLiveFirst
                                  : null,
                          liveFirst: widget.liveFirst,
                          dock: widget.dockBuilder(
                            () => _select(PhoneHomePage.today),
                          ),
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
    final disc = _phoneSearchSize(size);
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
          // Align the buttons with the capsule inside its vertical padding.
          final insets = PhoneDock._insets(size);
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
                  padding: EdgeInsets.only(bottom: insets.bottom - insets.top),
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
            const PhoneAppOfferSlot(home: true),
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
    final ink =
        context.chessColors.isLight ? context.chessColors.foreground : _ink;
    final glyph = disc * 0.42;
    final plate = Color.lerp(
      context.chessColors.background,
      context.chessColors.panel,
      .5,
    )!.withValues(alpha: context.chessColors.isLight ? .94 : .58);
    return DesktopTooltip(
      message: label,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: label,
        button: liveFirst == null,
        onTap: onPress,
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
                            context.chessColors.accent.withValues(
                              alpha: .16 * t,
                            ),
                            plate,
                          ),
                          child: Center(
                            child:
                                liveFirst == null
                                    ? SvgPicture.asset(
                                      'assets/svgs/search.svg',
                                      width: glyph,
                                      height: glyph,
                                      colorFilter: ColorFilter.mode(
                                        ink,
                                        BlendMode.srcIn,
                                      ),
                                    )
                                    : CustomPaint(
                                      size: Size.square(glyph),
                                      painter: _LiveGlyph(
                                        t,
                                        ink,
                                        context.chessColors.accent,
                                      ),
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
  const _LiveGlyph(this.t, this.ink, this.accent);
  final Color ink, accent;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 24;
    final center = size.center(Offset.zero);
    final spread = math.sin(math.pi * t);
    canvas.drawCircle(center, 2.9 * unit, Paint()..color = accent);
    final pen =
        Paint()
          ..color = Color.lerp(ink, accent, t)!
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
  bool shouldRepaint(_LiveGlyph oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent;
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
  }) : assert(labels.length >= 3);
  final Listenable controller;
  final List<String> labels;
  final int selected;
  final double Function() position;
  final ValueChanged<int> onTap;

  static const _fontSize = 19.0;

  /// Four titles do not fit at the size of three.
  static const _denseFontSize = 14.5;

  TextStyle _style(BuildContext context, {required bool bold}) => TextStyle(
    fontSize: labels.length > 3 ? _denseFontSize : _fontSize,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  );

  /// Each title's share of the row. Three share it equally; more get their
  /// own width (at its boldest, so selecting moves nothing) and an equal part
  /// of what is left, so the gaps between them are the same.
  List<double> _widths(BuildContext context, double width) {
    if (labels.length <= 3) {
      return [for (final _ in labels) width / labels.length];
    }
    final natural = [
      for (final label in labels)
        () {
          final text = TextPainter(
            text: TextSpan(
              text: label,
              style: DefaultTextStyle.of(
                context,
              ).style.merge(_style(context, bold: true)),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final measured = text.width + 6;
          text.dispose();
          return measured;
        }(),
    ];
    final total = natural.reduce((a, b) => a + b);
    if (total >= width) return [for (final w in natural) w * width / total];
    final gap = (width - total) / labels.length;
    return [for (final w in natural) w + gap];
  }

  @override
  Widget build(BuildContext context) => Container(
    color:
        context.chessColors.isLight
            ? context.chessColors.navigationSurface
            : null,
    height: 48,
    child: LayoutBuilder(
      builder: (context, bounds) {
        final widths = _widths(context, bounds.maxWidth);
        final centers = <double>[];
        final bar = labels.length > 3 ? 44.0 : 64.0;
        var start = 0.0;
        for (final width in widths) {
          centers.add(start + width / 2);
          start += width;
        }
        return Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, label) in labels.indexed)
                  SizedBox(
                    width: widths[index],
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
                                style: _style(
                                  context,
                                  bold: index == selected,
                                ).copyWith(
                                  color:
                                      index == selected ||
                                              !context.chessColors.isLight
                                          ? context.chessColors.navigationTitle
                                          : context.chessColors.navigationLabel,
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
                  final offset = position().clamp(0.0, labels.length - 1.0);
                  final from = offset.floor(), to = offset.ceil();
                  final center =
                      centers[from] +
                      (centers[to] - centers[from]) * (offset - from);
                  return Align(
                    alignment: AlignmentDirectional.bottomStart,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: math.max(0, center - bar / 2),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.chessColors.accent,
                          borderRadius: BorderRadius.all(Radius.circular(3)),
                        ),
                        child: SizedBox(width: bar, height: 3),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );
}
