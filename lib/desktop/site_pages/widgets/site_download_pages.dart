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
    _Copy hero,
    _Copy boards,
    _Copy events,
    _Copy analysis,
  ) {
    final stores = hero.of<SiteLinks>().single.items;
    String text(_Copy section) =>
        section.of<SiteParagraph>().single.spans.single.text;
    return [
      _section(
        null,
        (width) => _columns(
          width,
          [
            _stack([
              _productMark('iOS & Android'),
              _appTitle(
                'Follow live chess',
                'ChessEver',
                width < 640 ? 35 : 50,
                secondPrefix: 'with ',
              ),
              _body(document.description, size: 16),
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
          gap: width < 768 ? 24 : 46,
        ),
        maxWidth: 1100,
        vertical: 26,
        decorated: true,
      ),
      _section(
        null,
        (width) => _related(analysis.of<SiteLinks>().last.items),
        vertical: 30,
        maxWidth: 1100,
      ),
    ];
  }

  List<SiteMarketingSection> desktopShowcase(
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
              _productMark('ChessEver Desktop'),
              _appTitle(
                'Follow live chess.',
                'Prepare with confidence.',
                width < 640 ? 34 : 45,
              ),
              _body(document.description, size: 16),
              _button(
                action.label,
                () => onLink(action.href),
                filled: true,
                icon: FIcons.download,
              ),
              _body('macOS  ·  Windows  ·  Linux', size: 13),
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
          gap: 32,
        ),
        maxWidth: 1360,
        vertical: 32,
        decorated: true,
      ),
      _section(
        install,
        (width) => _stack([
          _title(install.title, width < 640 ? 25 : 32),
          _paragraph(install.of<SiteParagraph>().single),
          _computerChoices(links.first.items, onLink),
          _body(facts[2].value, size: 14),
          _related(links.last.items),
        ]),
        vertical: 34,
        maxWidth: 1100,
      ),
    ];
  }

  Widget _related(List<SiteLink> links) => Wrap(
    spacing: 22,
    runSpacing: 6,
    children: [for (final link in links) _textLink(link, onLink)],
  );
}

Widget _productMark(String text) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Image.asset(
      'assets/pngs/chessever-logo-mark.png',
      width: 26,
      height: 26,
      excludeFromSemantics: true,
    ),
    const SizedBox(width: 10),
    Flexible(child: _label(text, size: 11)),
  ],
);

Widget _textLink(SiteLink link, SiteHrefHandler onLink) =>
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
                style: const TextStyle(
                  color: kPrimaryColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(FIcons.arrowRight, size: 15, color: kPrimaryColor),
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

  Widget _choice(int index) {
    final active = _selected == index;
    final label = widget.demos[index].label;
    return Semantics(
      selected: active,
      child: DesktopKeyboardAction(
        label: label,
        onPress: () => _choose(index),
        focusRingRadius: 8,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color:
                active
                    ? kPrimaryColor.withValues(alpha: .13)
                    : const Color(0x00000000),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 13),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: active ? kPrimaryColor : kWhiteColor70,
              ),
            ),
          ),
        ),
      ),
    );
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
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: kBlack2Color,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: kDividerColor),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    for (var i = 0; i < widget.demos.length; i++)
                      Expanded(child: _choice(i)),
                  ],
                ),
              ),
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
                    radius: widget.phone ? 19 : 9,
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
                style: _bodyStyle(14),
              ),
            ),
          ),
        ),
      ], gap: 14);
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
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Geist'),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 30, 20, 84),
            child: LayoutBuilder(
              builder: (context, box) {
                final mobile = _stack([
                  _title('Mobile apps', 20),
                  _storeChoices(groups[1].items, onLink),
                  _textLink(shortcuts[2], onLink),
                ], gap: 10);
                final desktop = _stack([
                  _title('Download for your computer', 20),
                  _computerChoices(
                    groups.first.items,
                    onLink,
                    preferred: preferred,
                  ),
                  _textLink(shortcuts[1], onLink),
                ], gap: 10);
                final firstPhone =
                    preferred == null &&
                    isCompactWebViewport(MediaQuery.sizeOf(context));
                return _stack([
                  _productMark('ChessEver'),
                  _title(document.title, box.maxWidth < 600 ? 32 : 48),
                  _body(document.description, size: 16),
                  if (firstPhone) mobile else desktop,
                  Container(height: 1, color: kDividerColor),
                  if (firstPhone) desktop else mobile,
                  _button(
                    shortcuts.first.label,
                    () => onLink(shortcuts.first.href),
                    filled: false,
                    icon: FIcons.globe,
                  ),
                ], gap: 20);
              },
            ),
          ),
        ),
      ),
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
      final wide = bounds.maxWidth >= 620;
      return _stack([
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final system in ordered)
              SizedBox(
                width: wide ? (bounds.maxWidth - 10) / 2 : bounds.maxWidth,
                child: _installTile(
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
          'On a Mac, choose Apple menu → About This Mac to check your chip.',
          size: 13,
        ),
      ], gap: 12);
    },
  );
}

Widget _installTile(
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
      color: kWhiteColor70,
      fontSize: compact ? 10 : 12,
      height: 1.3,
    ),
  );
  final title = Text(
    link.label,
    style: TextStyle(
      color: kWhiteColor,
      fontSize: compact ? 14 : 16,
      height: 1.26,
      fontWeight: FontWeight.w600,
    ),
  );
  return DesktopKeyboardAction(
    label: '${link.label}, ${link.description ?? detail}',
    onPress: () => onLink(link.href),
    focusRingRadius: 12,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? kPrimaryColor.withValues(alpha: .1) : kBlack2Color,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: selected ? kPrimaryColor : kDividerColor),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 15,
          vertical: 14,
        ),
        child: Row(
          children: [
            _platformIcon(icon, compact ? 18 : 23, kWhiteColor),
            SizedBox(width: compact ? 7 : 12),
            Expanded(
              child: _stack(
                store ? [caption, title] : [title, caption],
                gap: 2,
              ),
            ),
            if (!store) ...[
              const SizedBox(width: 8),
              const Icon(FIcons.download, color: kPrimaryColor, size: 18),
            ],
          ],
        ),
      ),
    ),
  );
}
