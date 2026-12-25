part of 'site_marketing_layout.dart';

extension on _MarketingLayout {
  List<SiteMarketingSection> premium(
    BuildContext context,
    _Copy plans,
    _Copy features,
    _Copy benefits,
    _Copy desktop,
    _Copy faq,
    _Copy closing,
    WidgetBuilder premiumPlans,
  ) => [
    // No article gutters here. The illustration fills the whole pane and the
    // plans widget sets its own readable width, including on narrow phones.
    (heading: plans.heading, build: premiumPlans),
    _section(
      features,
      (width) => _stack(
        [
          _premiumIntro(
            context,
            features,
            _sectionSize(width),
            'Explore ChessEver',
          ),
          Builder(
            builder:
                (context) => FutureBuilder<Map<String, String>>(
                  future: DefaultAssetBundle.of(context).loadStructuredData(
                    'assets/site_pages/learn_guides.json',
                    _premiumDemos,
                  ),
                  builder:
                      (_, videos) => _premiumGrid(
                        context,
                        features,
                        width,
                        demos: videos.data ?? const {},
                      ),
                ),
          ),
          _premiumAction(context, features, filled: false),
        ],
        alignment: CrossAxisAlignment.center,
        gap: PageGrid.space6,
      ),
    ),
    _section(
      benefits,
      (width) => _stack(
        [
          _premiumIntro(context, benefits, _sectionSize(width)),
          _premiumGrid(context, benefits, width),
        ],
        alignment: CrossAxisAlignment.center,
        gap: PageGrid.space6,
      ),
    ),
    _section(
      desktop,
      (width) => Container(
        padding: EdgeInsets.all(
          width < 640 ? PageGrid.space5 : PageGrid.space8,
        ),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.chessColors.edge),
        ),
        child: _columns(
          width,
          [
            _stack([
              _label(context, 'ChessEver Desktop'),
              _title(context, desktop.title, _sectionSize(width)),
              _paragraph(context, desktop.of<SiteParagraph>().single),
              // Its page offers the website's downloads.
              if (kIsWeb || !isMacAppStore) _premiumAction(context, desktop),
            ]),
            const _Screenshot(_workspace, zoom: true),
          ],
          breakpoint: 880,
          gap: width < 880 ? PageGrid.space6 : PageGrid.space8,
          alignment: CrossAxisAlignment.center,
        ),
      ),
    ),
    _section(
      faq,
      (width) => _stack(
        [
          _title(
            context,
            faq.title,
            _sectionSize(width),
            alignment: TextAlign.center,
          ),
          _stack(
            [
              ColoredBox(
                color: context.chessColors.divider,
                child: SizedBox(height: 1),
              ),
              for (final item in _premiumFaqs(faq)) ...[
                SiteFaqItem(faq: item, onLink: onLink),
                ColoredBox(
                  color: context.chessColors.divider,
                  child: SizedBox(height: 1),
                ),
              ],
            ],
            gap: 6,
            alignment: CrossAxisAlignment.stretch,
          ),
        ],
        alignment: CrossAxisAlignment.stretch,
        gap: PageGrid.space6,
      ),
      measure: 816,
    ),
    _section(
      closing,
      (width) => _stack(
        [
          _title(
            context,
            closing.title,
            _sectionSize(width),
            alignment: TextAlign.center,
          ),
          _premiumAction(context, closing),
        ],
        alignment: CrossAxisAlignment.center,
        gap: PageGrid.space6,
      ),
    ),
  ];

  /// Apple's plans carry their own billing terms, and Lifetime is only sold
  /// on the website, so the store edition leaves those answers out.
  Iterable<SiteFaq> _premiumFaqs(_Copy faq) {
    final items = faq.of<SiteFaqs>().single.items;
    return !kIsWeb && isMacAppStore
        ? items.where((item) => !kPremiumWebsiteFaqs.contains(item.question))
        : items;
  }

  Widget _premiumIntro(
    BuildContext context,
    _Copy section,
    double size, [
    String? label,
  ]) => _stack(
    [
      if (label != null) _label(context, label),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: _title(
          context,
          section.title,
          size,
          alignment: TextAlign.center,
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: DefaultTextStyle.merge(
          textAlign: TextAlign.center,
          child: _paragraph(
            context,
            section.of<SiteParagraph>().single,
            size: 16,
          ),
        ),
      ),
    ],
    alignment: CrossAxisAlignment.center,
    gap: 12,
  );

  Widget _premiumAction(
    BuildContext context,
    _Copy copy, {
    bool filled = true,
  }) {
    final action = copy.of<SiteCallToAction>().single;
    return _button(
      context,
      action.label,
      () => onLink(action.href),
      filled: filled,
      icon: action.href.startsWith('#') ? FIcons.arrowUp : FIcons.arrowRight,
    );
  }

  Widget _premiumGrid(
    BuildContext context,
    _Copy section,
    double width, {
    Map<String, String>? demos,
  }) {
    final facts = section.of<SiteFacts>().single.items;
    final columns =
        width < 640
            ? 1
            : width < 960
            ? 2
            : 3;
    return _grid(
      width,
      [
        for (final fact in facts)
          _panel(
            context,
            Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PageGrid.space3,
              children: [
                _stack([
                  _cardTitle(context, fact.label),
                  _body(context, fact.value, size: 14),
                ], gap: PageGrid.space2),
                if (demos?[fact.label] case final href?)
                  _textLink(
                    context,
                    SiteLink(label: 'Watch how it works', href: href),
                    onLink,
                  ),
              ],
            ),
          ),
      ],
      count: columns,
      breakpoint: 640,
      equalHeight: true,
    );
  }
}

// Use Learn's bundled links so refreshed videos follow the same release.
// Missing guides leave the feature description and the Learn link intact.
Future<Map<String, String>> _premiumDemos(String json) async {
  final guides = (jsonDecode(json) as List).cast<Map<String, dynamic>>();
  return {
    for (final guide in guides)
      if (guide case {'title': final String title, 'video': final String href})
        (switch (title) {
              'Explore a player’s opening tree' => 'Player Preparation',
              'My Space & Smart Events' => 'Smart Events',
              _ => title,
            }):
            href,
  };
}
