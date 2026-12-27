part of 'site_marketing_layout.dart';

const _report = _Asset(
  'game-report.jpg',
  'Caruana and So with the evaluation graph, accuracy and key moves in Game Report',
  1280,
  688,
);

typedef _Demo = ({String label, _Asset image, String description});

extension on _MarketingLayout {
  List<SiteMarketingSection> mobileShowcase(
    BuildContext context,
    _Copy hero,
    _Copy boards,
    _Copy events,
    _Copy analysis,
  ) {
    final stores = hero.of<SiteLinks>().single.items;
    String text(_Copy section) =>
        section.of<SiteParagraph>().single.spans.single.text;
    final computer = visitorComputer();
    return [
      if (computer != null) _computerFirst(context, computer),
      _section(
        null,
        (width) => _columns(
          width,
          [
            _stack([
              _productMark(context, 'iOS & Android'),
              _appTitle(
                context,
                'Follow live chess',
                'ChessEver',
                _heroSize(width),
                secondPrefix: 'with ',
              ),
              _body(context, document.description, size: 16),
              _storeChoices(stores, onLink),
            ], gap: 18),
            _DemoGallery(
              phone: true,
              demos: [
                (
                  label: 'Analysis',
                  image: _mobileAnalysis,
                  description: text(analysis),
                ),
                (
                  label: 'Live boards',
                  image: _mobileBoards,
                  description: text(boards),
                ),
                (
                  label: 'Events',
                  image: _tournaments,
                  description: text(events),
                ),
              ],
            ),
          ],
          alignment: CrossAxisAlignment.center,
          gap: width < 768 ? PageGrid.space6 : PageGrid.space8,
        ),
        hero: true,
      ),
      _section(
        null,
        (width) => _related(context, analysis.of<SiteLinks>().last.items),
        vertical: PageGrid.space8,
      ),
    ];
  }

  /// The installed desktop app sends people here when an update fails, so a
  /// computer gets its own download before the phone apps.
  SiteMarketingSection _computerFirst(BuildContext context, String computer) {
    final links = kDownloadPage.blocks.whereType<SiteLinks>().first.items;
    final (name, note, downloads) = switch (computer) {
      'windows' => (
        'Windows',
        'Installer · .exe. Already have ChessEver? It updates your copy.',
        [('Download ChessEver for Windows', links[2])],
      ),
      'linux' => (
        'Linux',
        'Debian / Ubuntu · .deb. Already have ChessEver? It updates your copy.',
        [('Download ChessEver for Linux', links[3])],
      ),
      _ => (
        'Mac',
        'Not sure which Mac you have? Choose Apple menu → About This Mac.',
        [
          ('Download for Apple Silicon', links[0]),
          ('Download for Intel', links[1]),
        ],
      ),
    };
    return _section(
      null,
      (width) => _columns(
        width,
        [
          _stack([
            _productMark(context, 'ChessEver Desktop'),
            _title(context, 'ChessEver for $name', _heroSize(width)),
            _body(context, kDesktopPage.description, size: 16),
            Wrap(
              spacing: PageGrid.space3,
              runSpacing: PageGrid.space3,
              children: [
                for (final (index, (label, link)) in downloads.indexed)
                  _button(
                    context,
                    label,
                    () => onLink(link.href),
                    filled: index == 0,
                    icon: FIcons.download,
                  ),
              ],
            ),
            _body(context, note, size: 13),
            _textLink(
              context,
              const SiteLink(label: 'All downloads', href: '/download'),
              onLink,
            ),
          ], gap: 18),
          if (width >= 900) _Screenshot(_report, zoom: true, radius: 8),
        ],
        breakpoint: 900,
        weights: const [4, 6],
        alignment: CrossAxisAlignment.center,
        gap: PageGrid.space8,
      ),
      hero: true,
    );
  }

  List<SiteMarketingSection> desktopShowcase(
    BuildContext context,
    _Copy hero,
    _Copy report,
    _Copy prep,
    _Copy install,
  ) {
    final links = install.of<SiteLinks>().toList();
    final facts = prep.of<SiteFacts>().single.items;
    final action = hero.of<SiteCallToAction>().single;
    return [
      _section(
        null,
        (width) => _columns(
          width,
          [
            _stack([
              _productMark(context, 'ChessEver Desktop'),
              _appTitle(
                context,
                'Follow live chess.',
                'Prepare with confidence.',
                _heroSize(width),
              ),
              _body(context, document.description, size: 16),
              _button(
                context,
                action.label,
                () => onLink(action.href),
                filled: true,
                icon: FIcons.download,
              ),
              _body(context, 'macOS  ·  Windows  ·  Linux', size: 13),
            ]),
            _DemoGallery(
              phone: false,
              demos: [
                (
                  label: 'Game Report',
                  image: _report,
                  description:
                      report.of<SiteParagraph>().single.spans.single.text,
                ),
                (
                  label: 'Openings',
                  image: _opening,
                  description: facts[0].value,
                ),
                (
                  label: 'Players',
                  image: _preparation,
                  description: facts[1].value,
                ),
              ],
            ),
          ],
          breakpoint: 900,
          weights: const [4, 6],
          alignment: CrossAxisAlignment.center,
          gap: PageGrid.space8,
        ),
        hero: true,
      ),
      _section(
        install,
        (width) => _stack([
          _title(context, install.title, _sectionSize(width)),
          _paragraph(context, install.of<SiteParagraph>().single),
          _computerChoices(links.first.items, onLink),
          _body(context, facts[2].value, size: 14),
          _related(context, links.last.items),
        ]),
      ),
    ];
  }

  Widget _related(BuildContext context, List<SiteLink> links) => Wrap(
    spacing: 22,
    runSpacing: 6,
    children: [for (final link in links) _textLink(context, link, onLink)],
  );
}

Widget _productMark(BuildContext context, String text) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Image.asset(
      'assets/pngs/chessever-logo-mark.png',
      width: 26,
      height: 26,
      excludeFromSemantics: true,
    ),
    const SizedBox(width: 10),
    Flexible(child: _label(context, text)),
  ],
);

Widget _textLink(BuildContext context, SiteLink link, SiteHrefHandler onLink) =>
    DesktopKeyboardAction(
      onPress: () => onLink(link.href),
      label: link.label,
      focusRingRadius: 6,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                link.label,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              FIcons.arrowRight,
              size: 15,
              color: context.chessColors.accent,
            ),
          ],
        ),
      ),
    );

/// The selected screenshot and caption travel together. Only the visible
/// page and neighbours reached during a swipe need to decode their images.
class _DemoGallery extends StatefulWidget {
  const _DemoGallery({required this.phone, required this.demos});
  final bool phone;
  final List<_Demo> demos;

  @override
  State<_DemoGallery> createState() => _DemoGalleryState();
}

class _DemoGalleryState extends State<_DemoGallery> {
  final _pages = PageController(keepPage: false);
  int _selected = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _choose(int index) {
    if (MediaQuery.disableAnimationsOf(context) ||
        (_selected - index).abs() > 1) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 245),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h =
          widget.phone
              ? (MediaQuery.sizeOf(context).height * .59).clamp(360.0, 536.0)
              : box.maxWidth * .588;
      return _stack([
        Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: DesktopSegmentedTabs<int>(
              expand: true,
              tabs: [
                for (final (i, demo) in widget.demos.indexed)
                  DesktopSegmentedTab(value: i, label: demo.label),
              ],
              selected: _selected,
              onChanged: _choose,
            ),
          ),
        ),
        SizedBox(
          height: h,
          child: PageView.builder(
            controller: _pages,
            itemCount: widget.demos.length,
            onPageChanged: (index) => setState(() => _selected = index),
            itemBuilder: (context, i) {
              final asset = widget.demos[i].image;
              return Center(
                child: SizedBox(
                  width: math.min(box.maxWidth, h * asset.width / asset.height),
                  child: _Screenshot(
                    asset,
                    zoom: true,
                    radius: widget.phone ? 19 : 8,
                  ),
                ),
              );
            },
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.demos[_selected].description,
                textAlign: TextAlign.center,
                style: _bodyStyle(context, 14),
              ),
            ),
          ),
        ),
      ], gap: PageGrid.space4);
    },
  );
}

/// Keep the same public product URLs for signed-in and anonymous visitors.
/// A platform hint changes order only. All four installers remain available.
class SiteDownloadChoices extends StatelessWidget {
  const SiteDownloadChoices({
    super.key,
    required this.document,
    required this.onLink,
    this.platform,
  });

  final SitePageDocument document;
  final SiteHrefHandler onLink;
  final String? platform;

  @override
  Widget build(BuildContext context) {
    final groups = document.blocks.whereType<SiteLinks>().toList();
    final shortcuts = groups.last.items;
    final preferred = switch (platform) {
      'macos' || 'windows' || 'linux' => platform,
      _ => null,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final inset = PageGrid.marketingInset(box.maxWidth);
        final width = box.maxWidth - 2 * inset;
        final mobile = _stack([
          _cardTitle(context, 'Mobile apps', size: 20),
          _storeChoices(groups[1].items, onLink),
          _textLink(context, shortcuts[2], onLink),
        ], gap: PageGrid.space3);
        final desktop = _stack([
          _cardTitle(context, 'Download for your computer', size: 20),
          _computerChoices(groups.first.items, onLink, preferred: preferred),
          _textLink(context, shortcuts[1], onLink),
        ], gap: PageGrid.space3);
        final firstPhone =
            preferred == null &&
            isCompactWebViewport(MediaQuery.sizeOf(context));
        return Padding(
          padding: EdgeInsets.fromLTRB(inset, PageGrid.headerTop, inset, 84),
          child: SizedBox(
            key: kSiteSectionBodyKey,
            width: double.infinity,
            child: _stack([
              _productMark(context, 'ChessEver'),
              _title(context, document.title, _heroSize(width)),
              _body(context, document.description, size: 16),
              if (firstPhone) mobile else desktop,
              Container(height: 1, color: context.chessColors.divider),
              if (firstPhone) desktop else mobile,
              _button(
                context,
                shortcuts.first.label,
                () => onLink(shortcuts.first.href),
                filled: false,
                icon: FIcons.globe,
              ),
            ], gap: PageGrid.space5),
          ),
        );
      },
    );
  }
}

Widget _storeChoices(List<SiteLink> choices, SiteHrefHandler onLink) =>
    LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 330;
        final stack =
            bounds.maxWidth < 264 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        final width = math.min(
          196.0,
          stack ? bounds.maxWidth : (bounds.maxWidth - 10) / 2,
        );
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (index, link) in choices.indexed)
              SizedBox(
                width: width,
                child: _installTile(
                  context,
                  link,
                  onLink,
                  store: true,
                  compact: compact,
                  icon: index == 0 ? FIcons.apple : FIcons.play,
                  detail: index == 0 ? 'Download on the' : 'Get it on',
                ),
              ),
          ],
        );
      },
    );

Widget _computerChoices(
  List<SiteLink> links,
  SiteHrefHandler onLink, {
  String? preferred,
}) {
  final systems = [
    (
      name: 'macos',
      icon: FIcons.apple,
      link: links[0],
      detail: 'M1 or later · .dmg',
    ),
    (
      name: 'macos',
      icon: FIcons.apple,
      link: links[1],
      detail: 'Intel Macs · .dmg',
    ),
    (
      name: 'windows',
      icon: FIcons.panelsTopLeft,
      link: links[2],
      detail: 'Installer · .exe',
    ),
    (
      name: 'linux',
      icon: FIcons.terminal,
      link: links[3],
      detail: 'Debian / Ubuntu · .deb',
    ),
  ];
  final ordered = [
    ...systems.where((s) => s.name == preferred),
    ...systems.where((s) => s.name != preferred),
  ];
  return LayoutBuilder(
    builder: (context, bounds) {
      final columns =
          bounds.maxWidth >= 1000
              ? 4
              : bounds.maxWidth >= 620
              ? 2
              : 1;
      return _stack([
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final system in ordered)
              SizedBox(
                width: (bounds.maxWidth - 10 * (columns - 1)) / columns,
                child: _installTile(
                  context,
                  system.link,
                  onLink,
                  icon: system.icon,
                  detail: system.detail,
                  selected: system.name == preferred,
                ),
              ),
          ],
        ),
        _body(
          context,
          'On a Mac, choose Apple menu → About This Mac to check your chip.',
          size: 13,
        ),
      ], gap: 12);
    },
  );
}

Widget _installTile(
  BuildContext context,
  SiteLink link,
  SiteHrefHandler onLink, {
  required IconData icon,
  required String detail,
  bool compact = false,
  bool selected = false,
  bool store = false,
}) {
  final caption = Text(
    detail,
    style: TextStyle(
      color: context.chessColors.secondary,
      fontSize: compact ? 10 : 12,
      height: 1.3,
    ),
  );
  final title = Text(
    link.label,
    style: TextStyle(
      color: context.chessColors.foreground,
      fontSize: compact ? 14 : 16,
      height: 1.26,
      fontWeight: FontWeight.w600,
    ),
  );
  return DesktopKeyboardAction(
    label: '${link.label}, ${link.description ?? detail}',
    onPress: () => onLink(link.href),
    focusRingRadius: 8,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: .1)
                : context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              selected
                  ? context.chessColors.accent
                  : context.chessColors.divider,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 15,
          vertical: 14,
        ),
        child: Row(
          children: [
            _platformIcon(
              icon,
              compact ? 18 : 23,
              context.chessColors.foreground,
            ),
            SizedBox(width: compact ? 7 : 12),
            Expanded(
              child: _stack(
                store ? [caption, title] : [title, caption],
                gap: 2,
              ),
            ),
            if (!store) ...[
              const SizedBox(width: 8),
              Icon(
                FIcons.download,
                color: context.chessColors.accent,
                size: 18,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
