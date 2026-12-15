part of 'site_marketing_layout.dart';

extension on _MarketingLayout {
  List<SiteMarketingSection> premium(
    _Copy plans,
    _Copy features,
    _Copy benefits,
    _Copy desktop,
    _Copy faq,
    _Copy closing,
  ) => [
    // No article gutters here. The illustration fills the whole pane and the
    // plans widget sets its own readable width, including on narrow phones.
    (
      heading: plans.heading,
      build: (_) => SitePremiumPlans(document: document, onLink: onLink),
    ),
    _section(
      features,
      (width) => _stack(
        [
          _premiumIntro(features, width < 768 ? 32 : 48, 'Explore ChessEver'),
          Builder(
            builder:
                (context) => FutureBuilder<Map<String, String>>(
                  future: DefaultAssetBundle.of(context).loadStructuredData(
                    'assets/site_pages/learn_guides.json',
                    _premiumDemos,
                  ),
                  builder:
                      (_, videos) => _premiumGrid(
                        features,
                        width,
                        demos: videos.data ?? const {},
                      ),
                ),
          ),
          _premiumAction(features, filled: false),
        ],
        alignment: CrossAxisAlignment.center,
        gap: 28,
      ),
      maxWidth: 1200,
      inset: 24,
      tinted: true,
    ),
    _section(
      benefits,
      (width) => _stack(
        [
          _premiumIntro(benefits, width < 640 ? 27 : 34),
          _premiumGrid(benefits, width),
        ],
        alignment: CrossAxisAlignment.center,
        gap: 28,
      ),
      maxWidth: 1072,
      inset: 24,
      tinted: true,
    ),
    _section(
      desktop,
      (width) => Container(
        padding: EdgeInsets.all(width < 640 ? 20 : 38),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                kPrimaryColor.withValues(alpha: .10),
                kBlack2Color,
              ),
              kBlack2Color,
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kDividerColor),
        ),
        child: _columns(
          width,
          [
            _stack([
              _label('ChessEver Desktop', size: 11),
              _title(desktop.title, width < 640 ? 26 : 32),
              _paragraph(desktop.of<SiteParagraph>().single),
              _premiumAction(desktop),
            ]),
            const _Screenshot(_workspace, zoom: true, radius: 12),
          ],
          breakpoint: 880,
          gap: width < 880 ? 24 : 40,
          alignment: CrossAxisAlignment.center,
        ),
      ),
      maxWidth: 1200,
      inset: 24,
    ),
    _section(
      faq,
      (width) => _stack(
        [
          _title(faq.title, width < 640 ? 27 : 32, alignment: TextAlign.center),
          _stack(
            [
              const ColoredBox(
                color: kDividerColor,
                child: SizedBox(height: 1),
              ),
              for (final item in faq.of<SiteFaqs>().single.items) ...[
                SiteFaqItem(faq: item, onLink: onLink),
                const ColoredBox(
                  color: kDividerColor,
                  child: SizedBox(height: 1),
                ),
              ],
            ],
            gap: 6,
            alignment: CrossAxisAlignment.stretch,
          ),
        ],
        alignment: CrossAxisAlignment.stretch,
        gap: 24,
      ),
      maxWidth: 816,
      inset: 24,
    ),
    _section(
      closing,
      (width) => _stack(
        [
          _title(
            closing.title,
            width < 768 ? 32 : 48,
            alignment: TextAlign.center,
          ),
          _premiumAction(closing),
        ],
        alignment: CrossAxisAlignment.center,
        gap: 26,
      ),
      maxWidth: 1024,
      vertical: 64,
      tinted: true,
    ),
  ];

  Widget _premiumIntro(_Copy section, double size, [String? label]) => _stack(
    [
      if (label != null) _label(label, size: 11),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: _title(section.title, size, alignment: TextAlign.center),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: DefaultTextStyle.merge(
          textAlign: TextAlign.center,
          child: _paragraph(section.of<SiteParagraph>().single, size: 16),
        ),
      ),
    ],
    alignment: CrossAxisAlignment.center,
    gap: 12,
  );

  Widget _premiumAction(_Copy copy, {bool filled = true}) {
    final action = copy.of<SiteCallToAction>().single;
    return _button(
      action.label,
      () => onLink(action.href),
      filled: filled,
      icon: action.href.startsWith('#') ? FIcons.arrowUp : FIcons.arrowRight,
    );
  }

  Widget _premiumGrid(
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
    return Table(
      border: TableBorder.all(color: kDividerColor),
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      children: [
        for (int i = 0; i < facts.length; i += columns)
          TableRow(
            decoration: BoxDecoration(
              color: demos == null ? kBackgroundColor : kBlack2Color,
            ),
            children: [
              for (final fact in facts.skip(i).take(columns))
                Padding(
                  padding: EdgeInsets.all(width < 640 ? 18 : 24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      _stack([
                        _title(fact.label, demos == null ? 16 : 19),
                        _body(fact.value, size: 14),
                      ], gap: 10),
                      if (demos?[fact.label] case final href?)
                        _textLink(
                          SiteLink(label: 'Watch how it works', href: href),
                          onLink,
                        ),
                    ],
                  ),
                ),
              for (var j = facts.length - i; j < columns; j++)
                const SizedBox.shrink(),
            ],
          ),
      ],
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
