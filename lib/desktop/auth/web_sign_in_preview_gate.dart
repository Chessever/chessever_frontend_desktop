import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/auth/phone_visitor_dock.dart';
import 'package:chessever/desktop/auth/web_sign_in_public_data.dart';
import 'package:chessever/desktop/auth/web_sign_in_events_data.dart';
import 'package:chessever/desktop/news/article_event_links.dart';
import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/panes/desktop_news_pane.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/desktop/panes/desktop_likes_pane.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/likes/community_likes_models.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';

import 'package:chessever/desktop/auth/desktop_welcome_screen.dart';
import 'package:chessever/desktop/auth/web_sign_in_preview_data.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/desktop_chrome_metrics.dart';
import 'package:chessever/desktop/shell/desktop_sidebar.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_like_count_heart.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/web/web_url_sync_lifecycle.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Shows public site pages directly. Workspace routes get an inert
/// preview behind the sign-in prompt, without mounting the workspace.
class WebSignInPreviewGate extends StatefulWidget {
  const WebSignInPreviewGate({
    super.key,
    this.location,
    this.loadPreview,
    this.loadLikes,
    this.loadEvents,
  });
  final Uri? location;
  final Future<WebSignInPreviewData> Function()? loadPreview;
  final Future<PublicLikesPreview> Function(CommunityLikesQuery)? loadLikes;
  final Future<PublicEventsPreview> Function()? loadEvents;

  @override
  State<WebSignInPreviewGate> createState() => _WebSignInPreviewGateState();
}

/// Public articles have no workspace navigator. Keep an internal event on
/// the same app mount and browser tab, so Back can return to the article.
Uri? publicArticleEventDestination(Uri target, Uri page, String mount) {
  if (target.scheme != 'https' ||
      target.host != 'chessever.com' ||
      target.userInfo.isNotEmpty ||
      target.port != 443 ||
      target.hasQuery ||
      target.hasFragment ||
      !isArticleEventPath(target.path)) {
    return null;
  }
  return webOwnUrl(page, target.path, mount);
}

class _PublicNewsPage extends StatelessWidget {
  const _PublicNewsPage({super.key, required this.link});

  final NewsLink link;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      desktopNewsSelectedArticleIdProvider.overrideWith((_) => link.key),
      desktopEditorialLinkOpenerProvider.overrideWithValue((context, uri) {
        final event = publicArticleEventDestination(
          uri,
          Uri.base,
          webMountPath,
        );
        return openSitePageInBrowser(
          context,
          event ?? uri,
          sameTab: event != null,
        );
      }),
    ],
    child: SafeArea(
      child: Consumer(
        builder: (context, ref, _) {
          final key = link.key;
          if (key != null) {
            final article =
                ref.watch(
                  desktopNewsCatalogProvider.select(
                    (state) => state.byKey(key),
                  ),
                ) ??
                ref.watch(desktopNewsArticleProvider(key)).valueOrNull;
            if (article != null) {
              final canonicalPath = newsPath(article);
              if (canonicalPath != link.path) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) {
                    replacePublicNewsArticlePath(link, canonicalPath);
                  }
                });
              }
            }
          }
          return DesktopNewsPane(
            tabId: 'public-news',
            onNavigate: (key) => unawaited(_navigate(context, ref, key)),
          );
        },
      ),
    ),
  );

  Future<void> _navigate(
    BuildContext context,
    WidgetRef ref,
    String? key,
  ) async {
    if (key == link.key) return;
    var path = '/news';
    if (key != null) {
      final target = newsLinkOfKey(key);
      if (target == null || target.publisher.isAuxiliary) return;
      final listed = ref.read(desktopNewsCatalogProvider).byKey(key);
      path = listed == null ? target.path : newsPath(listed);
    }
    await openSitePageInBrowser(
      context,
      webOwnUrl(Uri.base, path, webMountPath),
      sameTab: true,
    );
  }
}

class _WebSignInPreviewGateState extends State<WebSignInPreviewGate> {
  late final Future<WebSignInPreviewData> _data =
      (widget.loadPreview ?? WebSignInPreviewData.load)();
  final GlobalKey _previewKey = GlobalKey();
  late final WebSignInPublicDataClient _publicData =
      WebSignInPublicDataClient();
  late final Future<PublicEventsPreview> _events =
      widget.loadEvents?.call() ??
      _publicData.events().then(PublicEventsPreview.fromJson);
  final FocusScopeNode _authFocus = FocusScopeNode(
    debugLabel: 'Required web sign-in',
  );

  Widget _destination(WebSignInPreviewLocation location) {
    if (location.kind == 'likes') {
      return const DesktopLikesPane(
        tabId: 'public-signin-destination',
        readOnlyPresentation: true,
      );
    }
    if (location.kind == 'events') {
      return FutureBuilder<PublicEventsPreview>(
        future: _events,
        builder:
            (context, value) => TournamentsPane(
              tabId: 'public-signin-destination',
              readOnlyPresentation: true,
              presentationData:
                  value.hasError
                      ? SignedOutEventsPresentationData(
                        capturedAt: DateTime.now().toUtc(),
                        forYouEvents: AsyncValue.error(
                          StateError('Public Events feed is unavailable'),
                          StackTrace.empty,
                        ),
                      )
                      : value.data?.presentation,
            ),
      );
    }
    return FutureBuilder<WebSignInPreviewData>(
      future: _data,
      builder:
          (context, value) =>
              _PreviewPage(location: location, data: value.data),
    );
  }

  @override
  void dispose() {
    _publicData.close();
    _authFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appUri = widget.location ?? webAppUri(Uri.base, webMountPath);
    final compact = isCompactWebViewport(MediaQuery.sizeOf(context));
    _authFocus.traversalEdgeBehavior =
        compact
            ? TraversalEdgeBehavior.parentScope
            : TraversalEdgeBehavior.closedLoop;
    final content = _content(context, appUri, compact);
    if (!compact) return content;
    return ColoredBox(
      color: context.chessColors.background,
      child: Column(
        children: [
          Expanded(child: content),
          SafeArea(
            top: false,
            child: PhoneVisitorDock(
              location: appUri,
              open: (uri) => openSitePageInBrowser(context, uri, sameTab: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, Uri appUri, bool compact) {
    final news = NewsLink.fromAppLocation(appUri);
    if (news != null && !news.publisher.isAuxiliary) {
      return _PublicNewsPage(key: ValueKey(appUri.path), link: news);
    }
    final page = SitePage.ofPath(appUri.path);
    final watchPlayback = parseBroadcastWatchPath(appUri.path) != null;
    if (page != null) {
      return SafeArea(
        child: SitePageView(
          key: ValueKey(appUri),
          document: sitePageDocument(page),
          location: appUri,
          initialAnchor: appUri.hasFragment ? appUri.fragment : null,
          onOpenLink: (context, uri) {
            if (isChesseverWebUri(uri) &&
                !SitePage.usesWebsite(uri) &&
                (SitePage.ofPath(uri.path) != null ||
                    (watchPlayback || page == SitePage.chesscomEvents) &&
                        const {
                          'games',
                          'broadcast',
                        }.contains(uri.pathSegments.firstOrNull) ||
                    page == SitePage.fidePlayerProfiles &&
                        const {
                          'player',
                          'chess-players',
                        }.contains(uri.pathSegments.firstOrNull))) {
              final destination = webOwnUrl(
                Uri.base,
                uri.path,
                webMountPath,
              ).replace(
                query: uri.hasQuery ? uri.query : null,
                fragment: uri.hasFragment ? uri.fragment : null,
              );
              return openSitePageInBrowser(context, destination, sameTab: true);
            }
            return openSitePageInBrowser(context, uri);
          },
        ),
      );
    }
    final location = WebSignInPreviewLocation.fromUri(appUri);
    return PopScope(
      canPop: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: ExcludeFocus(
              child: AbsorbPointer(
                child: TickerMode(
                  enabled: false,
                  child: ProviderScope(
                    overrides: [
                      desktopTabsProvider.overrideWith(
                        (ref) => _PublicDestinationTabs(location),
                      ),
                      communityLikesPeriodProvider.overrideWith(
                        (ref) => CommunityLikesPeriod.values.firstWhere(
                          (period) => period.name == location.period,
                          orElse: () => CommunityLikesPeriod.week,
                        ),
                      ),
                      communityLikesSectionProvider.overrideWith(
                        (ref) => CommunityLikesSection.games,
                      ),
                      communityLikesDayProvider.overrideWith((ref) => null),
                      communityLikesProvider.overrideWith(
                        (ref, query) async =>
                            (await (widget.loadLikes ?? _publicData.likes)(
                              query,
                            )).result,
                      ),
                      communityLikesPagesProvider.overrideWith(
                        (ref, query) => CommunityLikesPages(
                          null,
                          (_) async =>
                              throw StateError(
                                'Sign in to explore further pages',
                              ),
                        ),
                      ),
                      boardSettingsProviderNew.overrideWith(
                        _PreviewBoardSettings.new,
                      ),
                      gamesListViewModeProvider.overrideWithValue(
                        GamesListViewMode.chessBoardGrid,
                      ),
                      engineSettingsProviderNew.overrideWith(
                        _PreviewEngineSettings.new,
                      ),
                    ],
                    child: CompactWebLayout(
                      // This preview is only entered from the web sign-in gate.
                      enabled: true,
                      child: ColoredBox(
                        color: context.chessColors.background,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final destination = _destination(location);
                            if (compact) {
                              return SafeArea(
                                bottom: false,
                                child: destination,
                              );
                            }
                            return Row(
                              children: [
                                DesktopSidebar(
                                  current: location.pane,
                                  expanded: constraints.maxWidth >= 1000,
                                  readOnlyPreview: true,
                                  feedbackScreenshotKey: _previewKey,
                                  onSelect: (_, {required bool inNewTab}) {},
                                  onToggleExpanded: () {},
                                  onSearch: () {},
                                  onHowToUse: () {},
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      if (location.kind == 'likes' ||
                                          location.kind == 'events')
                                        const DesktopTabBar(
                                          readOnlyPresentation: true,
                                        )
                                      else
                                        _PreviewTabs(title: location.title),
                                      Expanded(child: destination),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const ModalBarrier(
            key: ValueKey('web-sign-in-barrier'),
            color: Color(0x66000000),
            dismissible: false,
            barrierSemanticsDismissible: false,
          ),
          SafeArea(
            child: FocusScope(
              node: _authFocus,
              autofocus: true,
              onKeyEvent: (_, event) {
                final keyboard = HardwareKeyboard.instance;
                final modified =
                    keyboard.isControlPressed ||
                    keyboard.isMetaPressed ||
                    keyboard.isAltPressed;
                final key = event.logicalKey;
                if (!modified &&
                    (key == LogicalKeyboardKey.tab ||
                        key == LogicalKeyboardKey.enter ||
                        key == LogicalKeyboardKey.space ||
                        key == LogicalKeyboardKey.shiftLeft ||
                        key == LogicalKeyboardKey.shiftRight)) {
                  return KeyEventResult.ignored;
                }
                return KeyEventResult.handled;
              },
              child: Align(
                alignment: compact ? Alignment.bottomCenter : Alignment.center,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Semantics(
                    scopesRoute: true,
                    namesRoute: true,
                    explicitChildNodes: true,
                    label: 'Sign in to explore ChessEver',
                    child: const DesktopWelcomeScreen(compact: true),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// In-memory destination tabs only. Never restores or mutates a previous
/// account's tabs, and never calls navigation/analytics admission methods.
DesktopTabsState publicSignInPreviewTabsState(
  WebSignInPreviewLocation location,
) {
  final kind = location.kind == 'likes' ? TabKind.likes : TabKind.tournaments;
  if (kind == TabKind.tournaments) {
    return const DesktopTabsState(tabs: [], activeId: desktopHomeTabId);
  }
  return DesktopTabsState(
    tabs: [
      DesktopTab(
        id: 'public-signin-destination',
        kind: kind,
        title: location.title,
      ),
    ],
    activeId: 'public-signin-destination',
  );
}

class _PublicDestinationTabs extends DesktopTabsNotifier {
  _PublicDestinationTabs(WebSignInPreviewLocation location) {
    state = publicSignInPreviewTabsState(location);
  }
}

class _PreviewBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _PreviewEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
  // No Toby bar either: the decorative backdrop asks Toby nothing.
  const EngineSettings(
    showEngineGauge: false,
    showTobyBar: false,
    showEngineAnalysis: false,
  );
}

class _PreviewTabs extends StatelessWidget {
  const _PreviewTabs({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Container(
    height: kDesktopChromeBarHeight,
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      border: Border(bottom: BorderSide(color: context.chessColors.divider)),
    ),
    child: Row(
      children: [
        const SizedBox(width: 14),
        Icon(
          Icons.arrow_back_rounded,
          color: context.chessColors.secondary,
          size: 18,
        ),
        const SizedBox(width: 22),
        Icon(
          Icons.arrow_forward_rounded,
          color: context.chessColors.secondary,
          size: 18,
        ),
        const SizedBox(width: 24),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: _tab(
                  context,
                  'Events',
                  Icons.emoji_events_outlined,
                  title == 'Events',
                ),
              ),
              if (title != 'Events')
                Flexible(
                  child: _tab(
                    context,
                    title,
                    title == 'Likes'
                        ? Icons.favorite_border
                        : Icons.tab_outlined,
                    true,
                  ),
                ),
              if (MediaQuery.sizeOf(context).width >= 1100)
                Flexible(
                  child: _tab(context, 'How to use', Icons.help_outline, false),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 18),
          child: Icon(
            Icons.account_circle_outlined,
            color: context.chessColors.secondary,
            size: 28,
          ),
        ),
      ],
    ),
  );
  Widget _tab(BuildContext context, String label, IconData icon, bool active) =>
      Container(
        width: 212,
        margin: const EdgeInsets.fromLTRB(0, 5, 8, 0),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color:
              active
                  ? context.chessColors.background
                  : context.chessColors.hover,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
          border: Border(
            top: BorderSide(
              color: active ? context.chessColors.accent : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color:
                  active
                      ? context.chessColors.accent
                      : context.chessColors.secondary,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.chessColors.foreground,
                ),
              ),
            ),
          ],
        ),
      );
}

class _PreviewPage extends StatelessWidget {
  const _PreviewPage({required this.location, required this.data});
  final WebSignInPreviewLocation location;
  final WebSignInPreviewData? data;

  @override
  Widget build(BuildContext context) {
    if (location.kind == 'likes') {
      return const DesktopLikesPane(
        tabId: 'public-signin-destination',
        readOnlyPresentation: true,
      );
    }
    if (location.kind == 'events') {
      return const TournamentsPane(
        tabId: 'public-signin-destination',
        readOnlyPresentation: true,
      );
    }
    final likes = location.kind == 'likes';
    final compact = isCompactWebViewport(MediaQuery.sizeOf(context));
    final games =
        data?.games(likes ? location.period : 'week') ??
        const <WebSignInPreviewGame>[];
    final content = switch (location.kind) {
      'private' || 'library' || 'collections' => _PrivateLayout(
        title: location.title,
        kind: location.kind,
      ),
      'players' => _PlayersPreview(games: games),
      'calendar' => _CalendarPreview(
        date: (data?.capturedAt ?? DateTime.now()).toLocal(),
        eventNames:
            games
                .map((game) => game.card.title)
                .where((name) => name.isNotEmpty)
                .toSet()
                .toList(),
      ),
      'board' => _BoardPreview(games: games, compact: compact),
      _ => _GamesPreview(games: games, showLikes: likes),
    };
    if (compact) return content;
    final sections = switch (location.kind) {
      'likes' || 'games' => const ['About', 'Games', 'Players'],
      'events' => const ['For You', 'Current', 'Past', 'Search'],
      'players' => const ['Players', 'Federations'],
      'library' => const ['My Databases', 'My Likes'],
      'collections' => const ['Collections', 'Following'],
      'calendar' => const ['Events', 'Calendar'],
      'board' => const ['Board', 'Notation', 'Explorer'],
      _ => [location.title],
    };
    final selected =
        likes || location.kind == 'games' ? 'Games' : sections.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Row(
            children: [
              Flexible(
                child: DesktopSegmentedTabs<String>(
                  selected: selected,
                  onChanged: (_) {},
                  tabs: [
                    for (final label in sections)
                      DesktopSegmentedTab(value: label, label: label),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: context.chessColors.divider),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'Preview',
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 11,
                  ),
                ),
              ),
              if (MediaQuery.sizeOf(context).width >= 800) ...[
                const SizedBox(width: 16),
                Icon(
                  Icons.view_agenda_outlined,
                  color: context.chessColors.secondary,
                  size: 19,
                ),
                const SizedBox(width: 18),
                Icon(
                  Icons.table_rows_outlined,
                  color: context.chessColors.secondary,
                  size: 19,
                ),
                const SizedBox(width: 18),
                Icon(
                  Icons.grid_view_rounded,
                  color: context.chessColors.accent,
                  size: 19,
                ),
                const SizedBox(width: 18),
                Icon(
                  Icons.refresh_rounded,
                  color: context.chessColors.secondary,
                  size: 19,
                ),
              ],
            ],
          ),
        ),
        if (likes)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Flexible(
                  child: DesktopSegmentedTabs<String>(
                    selected: location.period,
                    onChanged: (_) {},
                    tabs: [
                      for (final p in const ['today', 'week', 'month', 'year'])
                        DesktopSegmentedTab(
                          value: p,
                          label: p[0].toUpperCase() + p.substring(1),
                        ),
                    ],
                  ),
                ),
                if (MediaQuery.sizeOf(context).width >= 800) ...[
                  const SizedBox(width: 22),
                  Icon(
                    Icons.chevron_left,
                    color: context.chessColors.secondary,
                    size: 20,
                  ),
                  const SizedBox(width: 18),
                  Flexible(
                    child: Text(
                      data?.labels[location.period] ?? '',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.chessColors.foreground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Icon(
                    Icons.chevron_right,
                    color: context.chessColors.secondary,
                    size: 20,
                  ),
                ],
              ],
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}

class _GamesPreview extends StatelessWidget {
  const _GamesPreview({required this.games, required this.showLikes});
  final List<WebSignInPreviewGame> games;
  final bool showLikes;
  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = ((constraints.maxWidth - 32) / 320).floor().clamp(1, 5);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          physics: const NeverScrollableScrollPhysics(),
          itemCount: games.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .95,
          ),
          itemBuilder: (_, i) {
            final card = DesktopGameCard(
              data: games[i].card,
              onTap: null,
              layout: DesktopCardLayout.grid,
              selected: i == 0,
              allowStockfishFallback: false,
              visualPreviewOnly: true,
            );
            return showLikes
                ? DesktopBoardLikeBadge(likes: games[i].likes, child: card)
                : card;
          },
        );
      },
    );
  }
}

class _PrivateLayout extends StatelessWidget {
  const _PrivateLayout({required this.title, required this.kind});
  final String title, kind;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, constraints) => Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (constraints.maxWidth > 700)
                Container(
                  width: 190,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.chessColors.panel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Icon(
                        Icons.folder_outlined,
                        color: context.chessColors.secondary,
                      ),
                      const SizedBox(height: 12),
                      Divider(color: context.chessColors.divider),
                    ],
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: context.chessColors.panel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.chessColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            color: context.chessColors.secondary,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Search $title',
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Divider(color: context.chessColors.divider),
                      const SizedBox(height: 24),
                      Text(
                        'Your ${title.toLowerCase()} will appear after sign-in.',
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
  );
}

class _PlayersPreview extends StatelessWidget {
  const _PlayersPreview({required this.games});
  final List<WebSignInPreviewGame> games;
  @override
  Widget build(BuildContext context) {
    final players =
        <
          String,
          ({String name, String title, String federation, int rating})
        >{};
    for (final g in games) {
      final c = g.card;
      players[c.whiteName] = (
        name: c.whiteName,
        title: c.whiteTitle,
        federation: c.whiteFederation,
        rating: c.whiteRating,
      );
      players[c.blackName] = (
        name: c.blackName,
        title: c.blackTitle,
        federation: c.blackFederation,
        rating: c.blackRating,
      );
    }
    final rows =
        players.values.toList()..sort((a, b) => b.rating.compareTo(a.rating));
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows.length,
      separatorBuilder:
          (_, i) => Divider(height: 1, color: context.chessColors.divider),
      itemBuilder:
          (_, i) => SizedBox(
            height: 58,
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: context.chessColors.hover,
                  child: Icon(
                    Icons.person_outline,
                    color: context.chessColors.secondary,
                  ),
                ),
                const SizedBox(width: 16),
                FederationFlag(
                  federation: rows[i].federation,
                  width: 24,
                  height: 16,
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 38,
                  child: Text(
                    rows[i].title,
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    rows[i].name,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 14,
                    ),
                  ),
                ),
                Text(
                  rows[i].rating > 0 ? '${rows[i].rating}' : '',
                  style: TextStyle(color: context.chessColors.secondary),
                ),
              ],
            ),
          ),
    );
  }
}

class _BoardPreview extends StatelessWidget {
  const _BoardPreview({required this.games, required this.compact});
  final List<WebSignInPreviewGame> games;
  final bool compact;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, c) => Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Align(
                  alignment: compact ? Alignment.topCenter : Alignment.center,
                  child: SizedBox(
                    width: math.min(
                      c.maxHeight * .85,
                      compact
                          ? math.max(0.0, c.maxWidth - 40)
                          : c.maxWidth * .66,
                    ),
                    child:
                        games.isEmpty
                            ? const SizedBox.shrink()
                            : AspectRatio(
                              aspectRatio: .88,
                              child: DesktopGameCard(
                                data: games.first.card,
                                onTap: null,
                                layout: DesktopCardLayout.grid,
                                allowStockfishFallback: false,
                                visualPreviewOnly: true,
                              ),
                            ),
                  ),
                ),
              ),
              if (!compact && c.maxWidth > 650)
                const Expanded(
                  child: _PrivateLayout(title: 'Notation', kind: 'private'),
                ),
            ],
          ),
        ),
  );
}

class _CalendarPreview extends StatelessWidget {
  const _CalendarPreview({required this.date, required this.eventNames});
  final DateTime date;
  final List<String> eventNames;
  @override
  Widget build(BuildContext context) {
    final first = DateTime(date.year, date.month, 1);
    final count = DateTime(date.year, date.month + 1, 0).day;
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return Padding(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder:
            (context, outer) => Row(
              children: [
                if (outer.maxWidth >= 850) ...[
                  SizedBox(
                    width: 280,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Events',
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 20),
                        for (final name in eventNames)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: context.chessColors.panel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: context.chessColors.divider,
                              ),
                            ),
                            child: Text(
                              name,
                              style: TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 20),
                ],
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${months[date.month - 1]} ${date.year}',
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          for (final day in const [
                            'Mon',
                            'Tue',
                            'Wed',
                            'Thu',
                            'Fri',
                            'Sat',
                            'Sun',
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  day,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: context.chessColors.secondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder:
                              (context, cells) => GridView.builder(
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: 42,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 7,
                                      mainAxisExtent: cells.maxHeight / 6,
                                    ),
                                itemBuilder: (_, i) {
                                  final day = i - first.weekday + 2;
                                  return Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color:
                                          day == date.day
                                              ? context.chessColors.accent
                                                  .withValues(alpha: .08)
                                              : context.chessColors.panel,
                                      border: Border.all(
                                        color: context.chessColors.divider,
                                        width: .5,
                                      ),
                                    ),
                                    child: Text(
                                      day >= 1 && day <= count ? '$day' : '',
                                      style: TextStyle(
                                        color: context.chessColors.secondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  );
                                },
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      ),
    );
  }
}
