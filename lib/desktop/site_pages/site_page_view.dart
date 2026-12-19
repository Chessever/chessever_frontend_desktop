import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/site_pages/widgets/site_premium_plans.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/news/news_rich_blocks.dart'
    show NewsLinkSurface, NewsOutArrow;
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_marketing_layout.dart';
import 'package:chessever/desktop/site_pages/widgets/site_public_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_chesscom_archive.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_page.dart';
import 'package:chessever/desktop/site_pages/widgets/site_gift_page.dart';
import 'package:chessever/desktop/site_pages/widgets/site_fide_player_search.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_toc.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_visitor_sign_up.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// Widest the page's text runs. The column starts on the page grid's edge
/// ([PageGrid.inset]), where every other page's title and content start.
const double kSitePageReadingWidth = 720;

/// Narrowest pane that shows the table of contents beside the column (on
/// the page grid's end edge).
const double kSitePageTocBreakpoint = 1100;

/// Fewest headings that earn a table of contents.
const int kSitePageTocMinHeadings = 4;

const double _tocWidth = 224;
const double _tocGap = PageGrid.space8 + PageGrid.space6;

/// Space under the last block, so the end of the page does not sit on the
/// pane's edge.
const double _pageEnd = 2 * PageGrid.space8;

/// A standfirst longer than this reads as the page's first paragraph
/// rather than a one-line subtitle under the title.
const int _subtitleMaxLength = 120;

/// Where a heading lands below the top edge after a jump from the contents.
const double _headingInset = 28;

/// How far below the top edge a heading must pass to make its section the
/// one being read.
const double _readingLine = 120;

/// [href] as written in the website copy, resolved against [page]'s address
/// on chessever.com: `/premium` becomes `https://chessever.com/premium`,
/// absolute and `mailto:` addresses stay as they are.
Uri? resolveSiteHref(String href, {SitePage? page}) {
  final text = href.trim();
  if (text.isEmpty) return null;
  final parsed = Uri.tryParse(text);
  if (parsed == null) return null;
  final base = page?.websiteUri ?? Uri.https('chessever.com', '/');
  return base.resolveUri(parsed);
}

/// Opens a link from a website page. Mail and phone links go to the
/// system's handler; everything else goes through the editorial opener,
/// which opens ChessEver destinations (other site pages, news, reports,
/// events, players) in the workspace and the rest in the browser.
Future<void> openSiteLink(BuildContext context, Uri uri) async {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'mailto' || scheme == 'tel') {
    var opened = false;
    try {
      opened = await launchDesktopWebUrl(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      showDesktopToast(context, "Couldn't open the link.", error: true);
    }
    return;
  }
  if (editorialLink(uri.toString()) == null) {
    showDesktopToast(context, "Couldn't open the link.", error: true);
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  await container.read(desktopEditorialLinkOpenerProvider)(context, uri);
}

Future<void> openSitePageInBrowser(
  BuildContext context,
  Uri uri, {
  bool sameTab = false,
}) async {
  var opened = false;
  try {
    opened =
        sameTab
            ? await launchDesktopAttachmentWebsite(uri)
            : await launchDesktopWebUrl(uri);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    showDesktopToast(context, "Couldn't open the link.", error: true);
  }
}

/// One piece of the page body, built when it scrolls in.
class _Entry {
  const _Entry(this.gap, this.build);

  /// Space above the piece.
  final double gap;
  final WidgetBuilder build;
}

/// A heading and everything up to the next one (the first section holds
/// what precedes the first heading). Each section is its own lazy sliver,
/// so its start is known for the table of contents without building the
/// section's text.
class _Section {
  _Section(this.heading, {this.marketing, this.page});

  final SiteHeading? heading;
  final WidgetBuilder? marketing;

  /// An app page with its own header and list (Watch, Creators, the
  /// Chess.com archive). It scrolls on the site page's controller and
  /// replaces the reading column.
  final WidgetBuilder? page;

  /// Space above the heading, inside the section's sliver.
  double get headingGap => switch (marketing == null ? heading?.level : null) {
    null => 0,
    final level when level <= 2 => PageGrid.space8,
    _ => PageGrid.space6,
  };

  final List<_Entry> entries = [];
  final GlobalKey key = GlobalKey();
}

/// A chessever.com content page. Marketing pages use the website's section
/// layouts. The other pages render in a centered reading column, with a
/// table of contents on wide panes and lazy layout for long documents.
///
/// The page takes keyboard focus when it appears (PageUp/PageDown, Home and
/// End scroll it), and with [tabId] it lands on the section the tab's link
/// named (`desktopSitePageAnchorByTabIdProvider`).
class SitePageView extends ConsumerStatefulWidget {
  const SitePageView({
    super.key,
    required this.document,
    this.tabId,
    this.initialAnchor,
    this.location,
    this.onOpenLink,
  });

  final SitePageDocument document;

  /// The workspace tab showing the page, whose pending `#fragment` the page
  /// scrolls to. Null for a page shown outside a tab.
  final String? tabId;

  /// The URL fragment when the page is shown outside the workspace.
  final String? initialAnchor;

  /// Address when the page is shown outside a workspace tab.
  final Uri? location;

  /// Navigation for links that leave this page. Workspace tabs use the
  /// editorial opener by default.
  final Future<void> Function(BuildContext, Uri)? onOpenLink;

  @override
  ConsumerState<SitePageView> createState() => _SitePageViewState();
}

class _SitePageViewState extends ConsumerState<SitePageView> {
  final ScrollController _scroll = DesktopScrollController(
    debugLabel: 'site_page',
  );
  final ValueNotifier<int> _currentHeading = ValueNotifier<int>(-1);
  final FocusNode _focus = FocusNode(
    debugLabel: 'site_page',
    skipTraversal: true,
  );
  late List<_Section> _sections;
  late List<SiteHeading> _headings;
  bool _tocVisible = false;
  ValueListenable<TickerModeData>? _tickerMode;

  /// The tab's pending section, once a frame has been scheduled to reach it.
  String? _pendingAnchor;

  /// A trackpad or touch drag over the table of contents, moving the page.
  Drag? _tocDrag;

  @override
  void initState() {
    super.initState();
    _sections = _layoutSections(widget.document);
    _headings = [
      for (final s in _sections)
        if (s.heading case final SiteHeading heading) heading,
    ];
    _scroll.addListener(_syncCurrentHeading);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _claimFocus();
      if (widget.initialAnchor case final anchor?) _scrollToAnchor(anchor);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab loses focus; take it back when the tab is shown again.
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = notifier..addListener(_onTickerMode);
    }
  }

  void _onTickerMode() {
    if (_tickerMode?.value.enabled != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _claimFocus();
    });
  }

  /// Takes keyboard focus unless a text field, a dialog or a control on
  /// this page already holds it.
  void _claimFocus() {
    if (!TickerMode.valuesOf(context).enabled) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary != _focus && primary.canRequestFocus) {
      if (primary.ancestors.contains(_focus)) return;
      final primaryContext = primary.context;
      if (primaryContext != null) {
        if (primaryContext.widget is EditableText ||
            primaryContext.findAncestorWidgetOfExactType<EditableText>() !=
                null) {
          return;
        }
        final route = ModalRoute.of(primaryContext);
        final ours = ModalRoute.of(context);
        if (route != null && ours != null && route != ours) return;
      }
    }
    _focus.requestFocus();
  }

  @override
  void didUpdateWidget(covariant SitePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      _sections = _layoutSections(widget.document);
      _headings = [
        for (final s in _sections)
          if (s.heading case final SiteHeading heading) heading,
      ];
      _currentHeading.value = -1;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerMode);
    _tocDrag?.cancel();
    _scroll.removeListener(_syncCurrentHeading);
    _scroll.dispose();
    _currentHeading.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ links

  void _openHref(String href) {
    final anchor = _inPageAnchor(href);
    if (anchor != null) {
      _scrollToAnchor(anchor, toTopIfMissing: true);
      return;
    }
    final uri = resolveSiteHref(href, page: widget.document.page);
    if (uri == null) {
      showDesktopToast(context, "Couldn't open the link.", error: true);
      return;
    }
    if (uri.path.startsWith('/updates/desktop/downloads/') ||
        (uri.host == 'apps.apple.com' && uri.path.contains('/app/')) ||
        (uri.host == 'play.google.com' && uri.path == '/store/apps/details')) {
      WebEvent.downloadClick.track(WebPlacement.site);
    } else if (uri.path == '/premium') {
      WebEvent.premiumClick.track(WebPlacement.site);
      if (uri.queryParameters.containsKey('interval')) {
        WebEvent.planSelect.track(WebPlacement.site);
        if (widget.document.page == SitePage.premium &&
            uri.queryParameters['view'] == 'plans' &&
            widget.onOpenLink == null) {
          unawaited(openSitePageInBrowser(context, uri));
          return;
        }
      }
    } else if (uri.path.startsWith('/watch/') &&
        const {
          'tour',
          'group',
          'round',
        }.contains(uri.pathSegments.elementAtOrNull(1))) {
      WebEvent.streamOpen.track(WebPlacement.site);
    }
    // The Apps page also links to the public Miniatures site.
    if (widget.document.page == SitePage.apps &&
        uri == Uri.https('chessever.com', '/app/miniatures')) {
      unawaited(openSitePageInBrowser(context, uri));
      return;
    }
    unawaited((widget.onOpenLink ?? openSiteLink)(context, uri));
  }

  /// The fragment of [href] when it points into this page (`#billing`, or
  /// `/terms-of-use#billing` on the Terms page); null otherwise.
  String? _inPageAnchor(String href) {
    final text = href.trim();
    if (text.startsWith('#')) return text.substring(1);
    final uri = resolveSiteHref(text, page: widget.document.page);
    if (uri == null || !uri.hasFragment) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    final host = uri.host.toLowerCase();
    if (host != 'chessever.com' && host != 'www.chessever.com') return null;
    if (SitePage.ofPath(uri.path) != widget.document.page) return null;
    return uri.fragment;
  }

  /// Brings the section whose heading carries [anchor] near the top, the
  /// way a table-of-contents jump does. An anchor the page does not carry
  /// leaves the page where it is, or returns to the top for a link the
  /// reader just followed ([toTopIfMissing]).
  void _scrollToAnchor(String anchor, {bool toTopIfMissing = false}) {
    if (!mounted || !_scroll.hasClients) return;
    if (anchor == 'web' && widget.document.page == SitePage.apps) {
      _scroll.position.jumpTo(_scroll.position.minScrollExtent);
      return;
    }
    for (var s = 1; s < _sections.length; s++) {
      if (_sections[s].heading?.anchor == anchor) {
        _currentHeading.value = s - 1;
        _jumpToSection(s, 0);
        return;
      }
    }
    if (toTopIfMissing) {
      _scroll.position.jumpTo(_scroll.position.minScrollExtent);
    }
  }

  /// Takes the tab's pending `#fragment` (if any) after this frame's layout,
  /// scrolls to it and clears it, so it is followed once.
  void _watchPendingAnchor() {
    final tabId = widget.tabId;
    if (tabId == null) return;
    final anchor = ref.watch(
      desktopSitePageAnchorByTabIdProvider.select((anchors) => anchors[tabId]),
    );
    if (anchor == null || anchor == _pendingAnchor) return;
    _pendingAnchor = anchor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pendingAnchor = null;
      final anchors = ref.read(desktopSitePageAnchorByTabIdProvider.notifier);
      if (anchors.state[tabId] == anchor) {
        anchors.state = {
          for (final entry in anchors.state.entries)
            if (entry.key != tabId) entry.key: entry.value,
        };
      }
      _scrollToAnchor(anchor);
    });
  }

  // --------------------------------------------------------------- sections

  Uri? _siteLocation(WidgetRef ref) {
    final tabId = widget.tabId;
    return tabId == null
        ? widget.location
        : ref.watch(
          desktopSitePageLocationByTabIdProvider.select(
            (locations) => locations[tabId],
          ),
        );
  }

  List<_Section> _layoutSections(SitePageDocument document) {
    if (isSiteWatchPage(document.page)) {
      return [
        _Section(
          null,
          page:
              (_) => Consumer(
                builder: (context, ref, child) {
                  final location = _siteLocation(ref);
                  final website = document.page.websiteUri.resolveUri(
                    location == null
                        ? Uri(path: document.page.path)
                        : Uri(path: location.path, query: location.query),
                  );
                  return SiteWatchPage(
                    key: ValueKey(document.page),
                    page: document.page,
                    location: location,
                    scroll: _scroll,
                    onLink: _openHref,
                    onOpenWebsite:
                        () =>
                            unawaited(openSitePageInBrowser(context, website)),
                  );
                },
              ),
        ),
      ];
    }
    if (document.page == SitePage.chesscomEvents) {
      return [
        _Section(
          null,
          page:
              (_) => Consumer(
                builder:
                    (context, ref, _) => SiteChesscomArchive(
                      uri:
                          _siteLocation(ref) ??
                          SitePage.chesscomEvents.websiteUri,
                      onLink: _openHref,
                      scroll: _scroll,
                    ),
              ),
        ),
      ];
    }
    if (document.page == SitePage.gift) {
      return [_Section(null, marketing: (_) => const SiteGiftPage())];
    }
    if (document.page == SitePage.download) {
      return [
        _Section(
          null,
          marketing:
              (_) => Consumer(
                builder:
                    (_, ref, _) => SiteDownloadChoices(
                      document: document,
                      onLink: _openHref,
                      platform: _siteLocation(ref)?.queryParameters['platform'],
                    ),
              ),
        ),
      ];
    }
    if (SitePage.marketingPages.contains(document.page)) {
      final marketing = siteMarketingSections(
        context,
        document,
        _openHref,
        premiumPlans:
            (_) => Consumer(
              builder: (_, ref, _) {
                final interval =
                    _siteLocation(ref)?.queryParameters['interval'];
                return SitePremiumPlans(
                  key: ValueKey(interval),
                  document: document,
                  onLink: _openHref,
                  initialInterval: interval,
                );
              },
            ),
      );
      if (marketing.isNotEmpty) {
        return [
          for (final section in marketing)
            _Section(section.heading, marketing: section.build),
        ];
      }
    }
    final sections = <_Section>[_Section(null)];
    if (document.page == SitePage.fidePlayerProfiles) {
      sections.first.entries.add(
        _Entry(
          PageGrid.headerBottom,
          (_) => SiteFidePlayerSearch(onLink: _openHref),
        ),
      );
    }
    SitePageBlock? previous;
    // Consecutive calls to action share one row.
    List<SiteCallToAction>? actionRow;
    for (final block in document.blocks) {
      final section = sections.last;
      final lead = switch (previous) {
        SiteHeading() => PageGrid.space3,
        null when section.entries.isEmpty => PageGrid.headerBottom,
        _ => PageGrid.space4,
      };
      // A block that stands apart (facts, a table, a link list, calls to
      // action) sits closer under its heading and further from prose.
      final apart = previous is SiteHeading ? PageGrid.space3 : PageGrid.space6;
      if (block is SiteCallToAction && actionRow != null) {
        actionRow.add(block);
        previous = block;
        continue;
      }
      actionRow = null;
      switch (block) {
        case SiteHeading():
          final next = _Section(block);
          next.entries.add(
            _Entry(
              next.headingGap,
              (_) => SiteHeadingText(text: block.text, level: block.level),
            ),
          );
          sections.add(next);
        case SiteParagraph(:final spans):
          section.entries.add(
            _Entry(lead, (_) => SiteRichText(spans: spans, onLink: _openHref)),
          );
        case SiteList(:final items, :final ordered):
          for (var i = 0; i < items.length; i++) {
            final spans = items[i];
            section.entries.add(
              _Entry(
                i == 0 ? lead : PageGrid.space2,
                (_) => SiteListItem(
                  spans: spans,
                  onLink: _openHref,
                  number: ordered ? i + 1 : null,
                ),
              ),
            );
          }
        case SiteFaqs(:final items):
          for (var i = 0; i < items.length; i++) {
            final faq = items[i];
            section.entries.add(
              _Entry(
                i == 0 ? lead : PageGrid.space1,
                (_) => SiteFaqItem(faq: faq, onLink: _openHref),
              ),
            );
          }
        case SiteFacts():
          section.entries.add(
            _Entry(apart, (_) => SiteFactsView(facts: block)),
          );
        case SiteTable():
          section.entries.add(
            _Entry(
              apart,
              (_) => SiteTableView(table: block, onLink: _openHref),
            ),
          );
        case SiteLinks(:final items, :final title):
          if (title != null) {
            section.entries.add(
              _Entry(apart, (_) => SiteHeadingText(text: title, level: 3)),
            );
          }
          if (items.isNotEmpty &&
              items.every((link) => link.description == null)) {
            section.entries.add(
              _Entry(
                title != null ? PageGrid.space2 : lead,
                (_) => SiteInlineLinks(
                  links: items,
                  resolve: (href) => resolveSiteHref(href, page: document.page),
                  onLink: _openHref,
                ),
              ),
            );
            break;
          }
          for (var i = 0; i < items.length; i++) {
            final link = items[i];
            final resolved = resolveSiteHref(link.href, page: document.page);
            section.entries.add(
              _Entry(
                i == 0
                    ? (title != null ? PageGrid.space2 : lead)
                    : PageGrid.space1,
                (_) => SiteLinkRow(
                  link: link,
                  resolved: resolved,
                  onLink: _openHref,
                ),
              ),
            );
          }
        case SiteCallToAction():
          final row = actionRow = <SiteCallToAction>[block];
          section.entries.add(
            _Entry(
              apart,
              (_) => SiteCallToActionRow(actions: row, onLink: _openHref),
            ),
          );
      }
      previous = block;
    }
    return sections;
  }

  // ------------------------------------------------------ table of contents

  /// Where section [index] starts in the scroll view, once laid out.
  double? _sectionStart(int index) {
    final object = _sections[index].key.currentContext?.findRenderObject();
    if (object is! RenderSliver || !object.attached) return null;
    try {
      return object.constraints.precedingScrollExtent;
    } catch (_) {
      return null;
    }
  }

  void _syncCurrentHeading() {
    if (!_tocVisible || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    // A section is being read once its heading passes a line a little
    // below the top. At the very end the last headings may never reach
    // that line, so there the last heading on screen counts.
    final atEnd =
        position.maxScrollExtent > 0 &&
        position.pixels >= position.maxScrollExtent - 1;
    final line =
        position.pixels +
        (atEnd ? position.viewportDimension - 48 : _readingLine);
    var current = -1;
    for (var s = 1; s < _sections.length; s++) {
      final start = _sectionStart(s);
      if (start == null) continue;
      if (start + _sections[s].headingGap <= line) current = s - 1;
    }
    _currentHeading.value = current;
  }

  void _jumpToHeading(int heading) {
    _currentHeading.value = heading;
    _jumpToSection(heading + 1, 0);
  }

  /// Jumps so the section's heading sits near the top. Sections far away
  /// are placed on estimated sizes, so the jump re-checks the landing for
  /// a few frames until the heading is where it should be.
  void _jumpToSection(int section, int attempt) {
    if (!mounted || !_scroll.hasClients || attempt > 4) return;
    final start = _sectionStart(section);
    if (start == null) return;
    final position = _scroll.position;
    final target = (start + _sections[section].headingGap - _headingInset)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((position.pixels - target).abs() < 0.5) return;
    position.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _jumpToSection(section, attempt + 1),
    );
  }

  // --------------------------------------------------------------- keyboard

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    // Every chord (global search, tab switching) belongs to the shell.
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus?.context;
    if (primary != null &&
        (primary.widget is EditableText ||
            primary.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    if (!_scroll.hasClients) return KeyEventResult.ignored;
    final position = _scroll.position;
    final key = event.logicalKey;
    double? target;
    if (key == LogicalKeyboardKey.pageDown) {
      target = position.pixels + position.viewportDimension * 0.9;
    } else if (key == LogicalKeyboardKey.pageUp) {
      target = position.pixels - position.viewportDimension * 0.9;
    } else if (key == LogicalKeyboardKey.home) {
      target = position.minScrollExtent;
    } else if (key == LogicalKeyboardKey.end) {
      target = position.maxScrollExtent;
    }
    if (target == null) return KeyEventResult.ignored;
    final clamped = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final toEnd = key == LogicalKeyboardKey.end;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      position.jumpTo(clamped);
      if (toEnd) _settleAtEnd(0);
    } else {
      unawaited(
        position
            .animateTo(
              clamped,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
            )
            .then((_) {
              if (toEnd) _settleAtEnd(0);
            }),
      );
    }
    return KeyEventResult.handled;
  }

  /// The body's extent is estimated until its last sections are laid out,
  /// so End follows the real end for a few frames.
  void _settleAtEnd(int attempt) {
    if (!mounted || !_scroll.hasClients || attempt > 4) return;
    final position = _scroll.position;
    if ((position.maxScrollExtent - position.pixels).abs() < 0.5) return;
    position.jumpTo(position.maxScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _settleAtEnd(attempt + 1),
    );
  }

  // ------------------------------------------- scrolling over the contents

  /// A wheel step over the contents that their own list cannot take (it
  /// registers first whenever it can scroll) moves the page instead.
  void _forwardPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final delta = event.scrollDelta.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final target = (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (target != position.pixels) position.pointerScroll(delta);
    });
  }

  /// The contents beside the column, passing every scroll they cannot use
  /// to the page: wheel steps through the pointer-signal resolver, trackpad
  /// and touch drags through a drag on the page's position (the contents'
  /// own list wins the drag whenever it can scroll).
  Widget _tocScrollsPage(Widget toc) {
    final behavior = ScrollConfiguration.of(context);
    return Listener(
      onPointerSignal: _forwardPointerSignal,
      child: RawGestureDetector(
        gestures: <Type, GestureRecognizerFactory>{
          VerticalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<
            VerticalDragGestureRecognizer
          >(
            () => VerticalDragGestureRecognizer(
              supportedDevices: behavior.dragDevices,
            ),
            (recognizer) {
              recognizer
                ..supportedDevices = behavior.dragDevices
                ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(
                  context,
                )
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..onStart = (details) {
                  _tocDrag?.cancel();
                  _tocDrag =
                      _scroll.hasClients
                          ? _scroll.position.drag(
                            details,
                            () => _tocDrag = null,
                          )
                          : null;
                }
                ..onUpdate = (details) {
                  _tocDrag?.update(details);
                }
                ..onEnd = (details) {
                  _tocDrag?.end(details);
                }
                ..onCancel = () {
                  _tocDrag?.cancel();
                };
            },
          ),
        },
        child: toc,
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    _watchPendingAnchor();
    final tabId = widget.tabId;
    if (tabId != null && widget.document.page == SitePage.watch) {
      ref.listen(
        desktopSitePageLocationByTabIdProvider.select(
          (locations) =>
              parseBroadcastWatchPath(locations[tabId]?.path ?? '')?.source,
        ),
        (previous, next) {
          if (previous == next) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients) {
              _scroll.jumpTo(_scroll.position.minScrollExtent);
            }
          });
        },
      );
    }
    if (tabId != null && widget.document.page == SitePage.chesscomEvents) {
      ref.listen(
        desktopSitePageLocationByTabIdProvider.select(
          (locations) => locations[tabId]?.path,
        ),
        (previous, next) {
          if (previous == next) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients) {
              _scroll.jumpTo(_scroll.position.minScrollExtent);
            }
          });
        },
      );
    }
    return _buildPage(context);
  }

  Widget _buildPage(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _onKey,
    child: switch (_sections.first.page) {
      final page? => Builder(builder: page),
      null => _buildReadingPage(),
    },
  );

  Widget _buildReadingPage() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final marketing = _sections.first.marketing != null;
      final toc =
          !marketing &&
          _headings.length >= kSitePageTocMinHeadings &&
          width >= kSitePageTocBreakpoint;
      if (toc != _tocVisible) {
        _tocVisible = toc;
        if (toc) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _syncCurrentHeading(),
          );
        }
      }
      // The column starts on the page grid's edge, like every page's
      // title and content; the contents sit beside it, inside the grid.
      final left = PageGrid.inset(width);
      final grid = math.max(0.0, width - 2 * left);
      final aside = toc ? _tocGap + _tocWidth : 0.0;
      final column = math.max(
        0.0,
        math.min(kSitePageReadingWidth, grid - aside),
      );
      final right = math.max(0.0, width - left - column);

      final body = SelectionArea(
        child: CustomScrollView(
          controller: _scroll,
          physics: const DesktopScrollPhysics(),
          slivers: [
            for (var s = 0; s < _sections.length; s++)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  marketing ? 0 : left,
                  0,
                  marketing ? 0 : right,
                  !marketing &&
                          s == _sections.length - 1 &&
                          !hasPublicSiteDirectory(widget.document.page)
                      ? _pageEnd
                      : 0,
                ),
                sliver: _sectionSliver(s),
              ),
            // Signed-out visitors close the page with the free-account
            // invitation; it is empty for everyone else.
            if (kSiteVisitorSignUpPages.contains(widget.document.page))
              SliverToBoxAdapter(
                child: SiteVisitorSignUp(
                  onLink: _openHref,
                  padding: EdgeInsets.fromLTRB(
                    left,
                    marketing ? PageGrid.space8 : 0,
                    marketing ? left : right,
                    _pageEnd,
                  ),
                ),
              ),
            if (hasPublicSiteDirectory(widget.document.page))
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  left,
                  PageGrid.space6,
                  right,
                  _pageEnd,
                ),
                sliver: SliverToBoxAdapter(
                  child: SitePublicDirectory(
                    key: ValueKey(widget.document.page),
                    onLink: _openHref,
                  ),
                ),
              ),
          ],
        ),
      );

      return ColoredBox(
        color: context.chessColors.background,
        child:
            toc
                ? Stack(
                  children: [
                    Positioned.fill(child: body),
                    Positioned(
                      // On the grid's end edge, where a title row's
                      // controls sit. Entries pad their text by 10, so
                      // the text ends on that edge.
                      right: left - 10,
                      width: _tocWidth,
                      top: PageGrid.headerTop,
                      bottom: 0,
                      child: _tocScrollsPage(
                        SitePageToc(
                          headings: _headings,
                          current: _currentHeading,
                          onSelect: _jumpToHeading,
                        ),
                      ),
                    ),
                  ],
                )
                : body,
      );
    },
  );

  Widget _sectionSliver(int index) {
    final section = _sections[index];
    if (section.marketing case final builder?) {
      return SliverToBoxAdapter(
        key: section.key,
        child: Builder(builder: builder),
      );
    }
    final header = index == 0;
    final count = section.entries.length + (header ? 1 : 0);
    return SliverList.builder(
      key: section.key,
      itemCount: count,
      itemBuilder: (context, i) {
        if (header && i == 0) {
          return _SitePageHeader(document: widget.document);
        }
        final entry = section.entries[header ? i - 1 : i];
        return Padding(
          padding: EdgeInsets.only(top: entry.gap),
          child: entry.build(context),
        );
      },
    );
  }
}

/// Title, standfirst, and the line with the update date and the canonical
/// page on chessever.com, set like every page's title row: the app's title
/// style on the grid's edge, a short standfirst as the subtitle and a long
/// one as the first paragraph.
class _SitePageHeader extends StatelessWidget {
  const _SitePageHeader({required this.document});

  final SitePageDocument document;

  @override
  Widget build(BuildContext context) {
    final updated = document.updated;
    final description = document.description;
    final subtitle =
        description.isNotEmpty && description.length <= _subtitleMaxLength;
    final compact = isCompactWebLayout(context);
    final meta = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 13,
      height: 1.5,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: EdgeInsets.only(
        top: compact ? PageGrid.space4 : PageGrid.headerTop,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              document.title,
              style: PageTitleRow.titleStyle.copyWith(
                color: context.chessColors.foreground,
              ),
            ),
          ),
          if (subtitle) ...[
            const SizedBox(height: 6),
            Text(
              description,
              style: PageTitleRow.subtitleStyle.copyWith(
                color: context.chessColors.secondary,
              ),
            ),
          ],
          const SizedBox(height: PageGrid.space2),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: PageGrid.space3,
            runSpacing: PageGrid.space1,
            children: [
              if (updated != null) Text('Last updated $updated', style: meta),
              if (!kIsWeb) _WebsiteLink(uri: document.page.websiteUri),
            ],
          ),
          if (description.isNotEmpty && !subtitle) ...[
            const SizedBox(height: PageGrid.space4),
            Text(
              description,
              style: kSiteBodyStyle(
                context,
              ).copyWith(color: context.chessColors.secondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// "On chessever.com": the canonical original, one click away.
class _WebsiteLink extends StatelessWidget {
  const _WebsiteLink({required this.uri});

  final Uri uri;

  @override
  Widget build(BuildContext context) => NewsLinkSurface(
    label: 'Open this page on chessever.com',
    onPress: () => unawaited(openSitePageInBrowser(context, uri)),
    builder: (hovered) {
      final color =
          hovered
              ? context.chessColors.foreground
              : context.chessColors.secondary;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'On chessever.com',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
            const SizedBox(width: 5),
            NewsOutArrow(color: color, size: 11),
          ],
        ),
      );
    },
  );
}

/// The page a tab asks for is not one the app carries (or the tab is
/// gone): say so plainly and hand over the website.
class SitePageUnavailable extends StatelessWidget {
  const SitePageUnavailable({super.key});

  static final Uri _website = Uri.https('chessever.com', '/');

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.chessColors.background,
    child: Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "This page isn't available",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                'It may have moved. The website always has the current '
                'version.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(height: 14),
            DesktopKeyboardAction(
              label: 'Open chessever.com',
              onPress:
                  () => unawaited(openSitePageInBrowser(context, _website)),
              child: DesktopToolbarPillButton(
                label: 'Open chessever.com',
                icon: Icons.north_east_rounded,
                onPress:
                    () => unawaited(openSitePageInBrowser(context, _website)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
