import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart' show FIcons;

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/site_pages/content/landing_pages.dart'
    show kDesktopPage, kDownloadPage;
import 'package:chessever/desktop/site_pages/content/premium.dart'
    show kPremiumWebsiteFaqs;
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/visitor_computer.dart';

part 'site_download_pages.dart';
part 'site_premium_sections.dart';

/// Marks each landing-page section's content box, which sits on the page
/// grid ([PageGrid.marketingInset]).
const kSiteSectionBodyKey = ValueKey<String>('site-section-body');

typedef SiteMarketingSection = ({SiteHeading? heading, WidgetBuilder build});

/// The marketing pages use the website's section layouts. Their copy and
/// links still come from the same documents as the other site pages.
List<SiteMarketingSection> siteMarketingSections(
  BuildContext context,
  SitePageDocument document,
  SiteHrefHandler onLink, {
  required WidgetBuilder premiumPlans,
}) {
  final copy = [_Copy()];
  for (final block in document.blocks) {
    if (block case SiteHeading(level: 2)) {
      copy.add(_Copy(block));
    } else {
      copy.last.blocks.add(block);
    }
  }
  final layout = _MarketingLayout(document, onLink);
  return switch ((document.page, copy)) {
    (
      SitePage.premium,
      [
        _,
        final plans,
        final features,
        final benefits,
        final desktop,
        final faq,
        final closing,
      ],
    ) =>
      layout.premium(
        context,
        plans,
        features,
        benefits,
        desktop,
        faq,
        closing,
        premiumPlans,
      ),
    (
      SitePage.mobile,
      [final hero, final boards, final events, final analysis],
    ) =>
      layout.mobileShowcase(context, hero, boards, events, analysis),
    (SitePage.desktop, [final hero, final report, final prep, final install]) =>
      layout.desktopShowcase(context, hero, report, prep, install),
    (
      SitePage.apps,
      [
        final hero,
        final workspace,
        final mobile,
        final desktop,
        final faq,
        final closing,
      ],
    ) =>
      layout.apps(context, hero, workspace, mobile, desktop, faq, closing),
    (
      SitePage.chessbaseAlternative,
      [
        final hero,
        final essentials,
        final sources,
        final workflow,
        final faq,
        final closing,
      ],
    ) =>
      layout.chessbase(
        context,
        hero,
        essentials,
        sources,
        workflow,
        faq,
        closing,
      ),
    (
      SitePage.followchessAlternative,
      [
        final hero,
        final calendar,
        final mobile,
        final discovery,
        final faq,
        final related,
      ],
    ) =>
      layout.followchess(
        context,
        hero,
        [calendar, mobile, discovery],
        faq,
        related,
      ),
    _ => const [],
  };
}

class _Copy {
  _Copy([this.heading]);
  final SiteHeading? heading;
  final blocks = <SitePageBlock>[];

  String get title => heading!.text;
  Iterable<T> of<T extends SitePageBlock>() => blocks.whereType<T>();
}

class _MarketingLayout {
  const _MarketingLayout(this.document, this.onLink);

  final SitePageDocument document;
  final SiteHrefHandler onLink;

  List<SiteMarketingSection> followchess(
    BuildContext context,
    _Copy hero,
    List<_Copy> features,
    _Copy faq,
    _Copy related,
  ) => [
    _section(
      hero,
      (width) => _columns(
        width,
        [
          _stack([
            SiteRichText(
              spans: [
                const SiteSpan('ChessEver', href: '/'),
                SiteSpan('  ›  ${document.title}'),
              ],
              onLink: onLink,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
              ),
            ),
            _label(context, 'Followchess alternative'),
            _title(context, document.title, _heroSize(width)),
            _body(context, document.description, size: 16),
            _actions(context, hero.of<SiteCallToAction>()),
          ]),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: const _Screenshot(_tournaments),
            ),
          ),
        ],
        breakpoint: 980,
        gap: PageGrid.space8,
        weights: const [1, 1],
      ),
      hero: true,
    ),
    _section(
      null,
      (width) => _grid(width, [
        for (final (index, feature) in features.indexed)
          _panel(
            context,
            _stack([
              Icon(
                const [FIcons.trophy, FIcons.bell, FIcons.search][index],
                size: 20,
                color: context.chessColors.accent,
              ),
              _cardTitle(context, feature.title),
              _paragraph(context, feature.of<SiteParagraph>().single),
            ], gap: 12),
          ),
      ], count: 3),
    ),
    _section(
      faq,
      (width) => _stack([
        _title(context, faq.title, _sectionSize(width)),
        _faqGrid(context, width, faq, count: 2),
      ]),
    ),
    _section(
      related,
      (width) => _stack([
        _title(context, related.title, _sectionSize(width)),
        _grid(width, [
          for (final link in related.of<SiteLinks>().single.items)
            _linkPanel(context, link),
        ], count: 3),
      ]),
    ),
  ];

  List<SiteMarketingSection> chessbase(
    BuildContext context,
    _Copy hero,
    _Copy essentials,
    _Copy sources,
    _Copy workflow,
    _Copy faq,
    _Copy closing,
  ) => [
    _section(
      hero,
      (width) => _columns(
        width,
        [
          _stack([
            _label(context, 'ChessEver Desktop'),
            _title(context, document.title, _heroSize(width)),
            _body(context, document.description),
            _actions(context, hero.of<SiteCallToAction>()),
          ], gap: 24),
          const _Screenshot(_opening, frame: 'Opening preparation'),
        ],
        breakpoint: 1200,
        weights: const [5, 7],
        gap: PageGrid.space8,
      ),
      hero: true,
    ),
    _section(
      essentials,
      (width) => _columns(
        width,
        [
          _stack([
            _label(context, 'The essentials'),
            _title(context, essentials.title, _sectionSize(width)),
          ]),
          _featureGrid(
            context,
            width,
            essentials,
            icons: const [FIcons.database, FIcons.gitBranch, FIcons.search],
            bordered: true,
          ),
        ],
        breakpoint: 1024,
        weights: const [4, 8],
      ),
    ),
    _section(
      sources,
      (width) => _columns(
        width,
        [
          const _Screenshot(_preparation, frame: 'Player sources + Build Tree'),
          _stack([
            _label(context, 'One preparation library'),
            _title(context, sources.title, _sectionSize(width)),
            _paragraph(context, sources.of<SiteParagraph>().single),
            for (final item in sources.of<SiteList>().single.items)
              Row(
                children: [
                  Icon(
                    FIcons.squareCheck,
                    color: context.chessColors.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _paragraph(context, SiteParagraph(item))),
                ],
              ),
          ]),
        ],
        breakpoint: 1024,
        weights: const [7, 5],
        gap: 56,
      ),
    ),
    _section(
      workflow,
      (width) => _columns(
        width,
        [
          _stack([
            Icon(FIcons.radio, color: context.chessColors.accent, size: 24),
            _title(context, workflow.title, _sectionSize(width)),
            _paragraph(context, workflow.of<SiteParagraph>().single),
          ]),
          _grid(width, [
            for (final fact in workflow.of<SiteFacts>().single.items)
              _panel(
                context,
                _stack([
                  _label(context, fact.label),
                  _body(context, fact.value),
                ]),
              ),
          ], count: 2),
        ],
        breakpoint: 1024,
        weights: const [5, 7],
      ),
    ),
    _section(
      faq,
      (width) => _stack([
        _label(context, 'Practical questions'),
        _title(context, faq.title, _sectionSize(width)),
        _faqGrid(context, width, faq, count: 3, bordered: true),
      ]),
    ),
    _section(
      closing,
      (width) => _stack([
        _label(context, 'ChessEver Desktop'),
        _title(
          context,
          closing.title,
          _sectionSize(width),
          alignment: TextAlign.center,
        ),
        _paragraph(context, closing.of<SiteParagraph>().single),
        _actions(context, closing.of<SiteCallToAction>()),
      ], alignment: CrossAxisAlignment.center),
      measure: 880,
    ),
  ];

  List<SiteMarketingSection> apps(
    BuildContext context,
    _Copy hero,
    _Copy workspace,
    _Copy mobile,
    _Copy desktop,
    _Copy faq,
    _Copy closing,
  ) {
    final intro = workspace.of<SiteParagraph>().first;
    final gallery = workspace.of<SiteFacts>().single.items;
    final mobileIntro = mobile.of<SiteParagraph>().toList();
    final mobileCaptions = mobile.of<SiteFacts>().single.items;
    return [
      _section(hero, (width) {
        final phone = width < 768;
        return _stack([
          _columns(
            width,
            [
              _stack([
                _label(
                  context,
                  phone
                      ? 'Following chess, your way'
                      : 'The full ChessEver workspace',
                ),
                _appTitle(
                  context,
                  phone ? 'Follow live chess.' : 'Your chess workspace.',
                  phone ? 'Wherever you are.' : 'Right in your browser.',
                  _heroSize(width),
                ),
              ]),
              _stack([
                _body(
                  context,
                  phone
                      ? 'Keep up with tournaments and players right here on the website. No download needed.'
                      : document.description,
                ),
                _actions(context, [
                  if (phone)
                    const SiteCallToAction(
                      label: 'Follow live games',
                      href: '/?tab=current',
                    )
                  else
                    hero.of<SiteCallToAction>().first,
                  hero.of<SiteCallToAction>().last,
                ]),
              ]),
            ],
            weights: const [5, 3],
            alignment: CrossAxisAlignment.end,
            gap: PageGrid.space8,
          ),
          if (phone)
            const Center(
              child: SizedBox(
                width: 218,
                child: _Screenshot(
                  _websitePhone,
                  zoom: true,
                  radius: 20,
                  caption:
                      'Follow tournaments on the website.\nNo app required.',
                ),
              ),
            )
          else
            const _Screenshot(
              _workspace,
              zoom: true,
              caption: '01 / Live games. Analysis. The whole position.',
              detail: 'Actual product screenshot',
            ),
        ], gap: PageGrid.space8);
      }, hero: true),
      _section(
        workspace,
        (width) => _stack([
          _columns(
            width,
            [
              _stack([
                _label(context, 'One workspace. More ways to explore.'),
                _appTitle(
                  context,
                  'From the live game',
                  'your next idea.',
                  _sectionSize(width),
                  secondPrefix: 'to ',
                ),
              ]),
              if (width >= 768)
                _paragraph(context, intro)
              else
                _body(
                  context,
                  'For analysis and preparation, open the full workspace on your computer—in your browser or as an installed app.',
                ),
            ],
            alignment: CrossAxisAlignment.end,
            gap: 60,
          ),
          _featureGrid(context, width, workspace),
          _grid(
            width,
            [
              _Screenshot(
                _opening,
                zoom: true,
                caption: gallery.first.label,
                detail: gallery.first.value,
              ),
              _Screenshot(
                _preparation,
                zoom: true,
                caption: gallery.last.label,
                detail: gallery.last.value,
              ),
            ],
            count: 2,
            gap: 22,
          ),
        ], gap: 27),
      ),
      _section(
        mobile,
        (width) => _columns(
          width,
          [
            _stack([
              _label(context, 'ChessEver for iOS & Android'),
              _appTitle(
                context,
                'Take the game',
                'with you.',
                _sectionSize(width),
              ),
              _paragraph(context, mobileIntro.first),
              for (final item in mobile.of<SiteList>().single.items)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: context.chessColors.divider),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: _stack([
                      _title(context, item.first.text, 14),
                      _body(context, item.last.text.trim(), size: 12),
                    ], gap: 4),
                  ),
                ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (index, store)
                      in mobile.of<SiteLinks>().first.items.indexed)
                    _button(
                      context,
                      store.label,
                      () => onLink(store.href),
                      filled: index == 0,
                      subtitle: store.description,
                      icon: index == 0 ? FIcons.apple : FIcons.play,
                    ),
                ],
              ),
              SiteInlineLinks(
                links: mobile.of<SiteLinks>().last.items,
                resolve: document.page.websiteUri.resolve,
                onLink: onLink,
              ),
            ], gap: 20),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Row(
                  children: [
                    Expanded(
                      flex: 23,
                      child: _Screenshot(
                        _mobileBoards,
                        zoom: true,
                        radius: 22,
                        caption:
                            '${mobileCaptions.first.label}  ${mobileCaptions.first.value}',
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 20,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 48),
                        child: _Screenshot(
                          _mobileAnalysis,
                          zoom: true,
                          radius: 22,
                          caption:
                              '${mobileCaptions.last.label}  ${mobileCaptions.last.value}',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          gap: 64,
          alignment: CrossAxisAlignment.center,
        ),
      ),
      _section(
        null,
        (width) => _columns(
          width,
          [
            _label(context, 'From the chess community'),
            _stack([
              _body(
                context,
                '“${mobileIntro[1].spans.single.text}”',
                size: 20,
                color: context.chessColors.foreground,
              ),
              _paragraph(context, mobileIntro[2], size: 12),
            ]),
          ],
          weights: const [1, 4],
          alignment: CrossAxisAlignment.center,
        ),
      ),
      _section(desktop, (width) {
        final downloads = desktop.of<SiteLinks>().toList();
        final mac = downloads.first.items;
        final copy = desktop.of<SiteParagraph>().toList();
        return _columns(
          width,
          [
            _stack([
              _label(context, 'The installed app'),
              _appTitle(
                context,
                'Prefer an',
                'installed app?',
                _sectionSize(width),
              ),
              _paragraph(context, copy.first),
            ]),
            _stack([
              _grid(
                width,
                [
                  Builder(
                    builder:
                        (context) => _download(
                          context,
                          'macOS',
                          FIcons.apple,
                          () => _macChooser(context, mac, copy.last),
                        ),
                  ),
                  for (final (i, link) in downloads.last.items.indexed)
                    _download(
                      context,
                      link.label,
                      i == 0 ? FIcons.panelsTopLeft : FIcons.terminal,
                      () => onLink(link.href),
                    ),
                ],
                count: 3,
                breakpoint: 480,
              ),
              Center(child: _paragraph(context, copy[1], size: 11)),
            ]),
          ],
          weights: const [4, 5],
          alignment: CrossAxisAlignment.center,
        );
      }),
      _section(
        faq,
        (width) => _columns(
          width,
          [
            _stack([
              _label(context, 'Before your first move'),
              _appTitle(
                context,
                'One ChessEver.',
                'Your way in.',
                _sectionSize(width),
              ),
              for (final paragraph in faq.of<SiteParagraph>())
                _paragraph(context, paragraph),
            ]),
            _stack([
              for (final item in faq.of<SiteFaqs>().single.items)
                SiteFaqItem(faq: item, onLink: onLink),
            ], gap: 0),
          ],
          weights: const [9, 11],
          gap: 66,
        ),
      ),
      _section(
        closing,
        (width) => _columns(
          width,
          [
            _stack([
              _label(context, 'Your next move is here.'),
              _appTitle(
                context,
                'Follow chess',
                'better.',
                _sectionSize(width),
                inline: true,
              ),
            ]),
            _actions(
              context,
              width < 768
                  ? const [
                    SiteCallToAction(
                      label: 'Follow live games',
                      href: '/?tab=current',
                    ),
                  ]
                  : closing.of<SiteCallToAction>(),
            ),
          ],
          weights: const [3, 1],
          alignment: CrossAxisAlignment.center,
        ),
      ),
    ];
  }

  /// One landing-page section on the app's page grid: its content starts
  /// and ends on the same edges as every other
  /// marketing page ([PageGrid.marketingInset]), on
  /// the app background, with a rule along those edges below it. A
  /// [measure] keeps a centred reading column narrower than the grid.
  SiteMarketingSection _section(
    _Copy? copy,
    Widget Function(double width) body, {
    double? measure,
    double vertical = _sectionGap,
    bool hero = false,
  }) => (
    heading: copy?.heading,
    build:
        (context) => LayoutBuilder(
          builder: (context, constraints) {
            final inset = PageGrid.marketingInset(constraints.maxWidth);
            // Layouts switch on the pane's width (as the website does), not
            // the content's, so a phone layout never shows on a tablet.
            final width = constraints.maxWidth;
            final content =
                measure == null
                    ? body(width)
                    : Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: measure),
                        child: body(math.min(width, measure)),
                      ),
                    );
            // The hero starts where every page's title row does.
            final top = hero ? PageGrid.headerTop : vertical;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: top, bottom: vertical),
                    child: SizedBox(
                      key: kSiteSectionBodyKey,
                      width: double.infinity,
                      child: content,
                    ),
                  ),
                  ColoredBox(
                    color: context.chessColors.divider,
                    child: SizedBox(height: 1),
                  ),
                ],
              ),
            );
          },
        ),
  );

  Widget _featureGrid(
    BuildContext context,
    double width,
    _Copy copy, {
    List<IconData> icons = const [],
    bool bordered = false,
  }) {
    final titles = copy.of<SiteHeading>().toList();
    final paragraphs = copy.of<SiteParagraph>().toList();
    return _grid(
      width,
      [
        for (var i = 0; i < titles.length; i++)
          _panel(
            context,
            _stack([
              if (icons.isNotEmpty)
                Icon(icons[i], size: 21, color: context.chessColors.accent),
              _cardTitle(context, titles[i].text),
              _paragraph(
                context,
                paragraphs[paragraphs.length - titles.length + i],
                size: 14,
              ),
            ], gap: 12),
            plain: !bordered,
          ),
      ],
      count: 3,
      gap: bordered ? _gridGap : PageGrid.space6,
      equalHeight: bordered,
    );
  }

  Widget _faqGrid(
    BuildContext context,
    double width,
    _Copy copy, {
    required int count,
    bool bordered = false,
  }) => _grid(
    width,
    [
      for (final faq in copy.of<SiteFaqs>().single.items)
        _panel(
          context,
          _stack([
            _cardTitle(context, faq.question, size: 16),
            SiteRichText(
              spans: faq.answer,
              onLink: onLink,
              style: _bodyStyle(context, 14),
            ),
          ], gap: 10),
        ),
    ],
    count: count,
    equalHeight: true,
  );

  Widget _linkPanel(BuildContext context, SiteLink link) =>
      DesktopKeyboardAction(
        onPress: () => onLink(link.href),
        label: link.label,
        focusRingRadius: 8,
        child: _panel(
          context,
          _stack([
            _cardTitle(context, link.label, size: 16),
            _body(context, link.description!, size: 14),
          ], gap: 8),
        ),
      );

  Widget _paragraph(
    BuildContext context,
    SiteParagraph paragraph, {
    double size = 15,
  }) => SiteRichText(
    spans: paragraph.spans,
    onLink: onLink,
    style: _bodyStyle(context, size),
  );

  Widget _actions(BuildContext context, Iterable<SiteCallToAction> actions) =>
      Wrap(
        spacing: PageGrid.space3,
        runSpacing: PageGrid.space3,
        children: [
          for (final (index, action) in actions.indexed)
            _button(
              context,
              action.label,
              () => onLink(action.href),
              filled: index == 0,
              icon:
                  action.href.startsWith('#')
                      ? FIcons.arrowDown
                      : FIcons.arrowRight,
            ),
        ],
      );

  Widget _download(
    BuildContext context,
    String label,
    IconData icon,
    VoidCallback onPress,
  ) => DesktopKeyboardAction(
    onPress: onPress,
    label: label,
    focusRingRadius: 8,
    child: _panel(
      context,
      SizedBox(
        height: 68,
        child: _stack(
          [
            _platformIcon(icon, 24, context.chessColors.foreground),
            _cardTitle(context, label, size: 16),
          ],
          gap: 10,
          alignment: CrossAxisAlignment.center,
        ),
      ),
    ),
  );

  void _macChooser(
    BuildContext context,
    List<SiteLink> choices,
    SiteParagraph help,
  ) {
    showDesktopDialog<void>(
      context,
      constraints: const BoxConstraints(maxWidth: 430),
      builder:
          (context) => Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              border: Border.all(color: context.chessColors.divider),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _stack([
              _title(context, 'Choose your Mac', 24),
              _body(
                context,
                'Each package ships the engine built for that chip.',
                size: 13,
              ),
              for (final choice in choices)
                _button(
                  context,
                  choice.label,
                  () {
                    Navigator.of(context).pop();
                    onLink(choice.href);
                  },
                  filled: false,
                  subtitle: choice.description,
                  icon: FIcons.download,
                ),
              _paragraph(context, help, size: 13),
              DesktopDialogButton(
                label: 'Close',
                tone: DesktopDialogButtonTone.ghost,
                onPress: () => Navigator.of(context).pop(),
              ),
            ]),
          ),
    );
  }
}

const _sectionGap = 48.0;
const _gridGap = PageGrid.space4;

/// Hero titles: larger than a page title, in the app's font and weight.
double _heroSize(double width) => width >= 768 ? 44 : 32;

/// Section titles under a hero.
double _sectionSize(double width) => width >= 768 ? 30 : 24;

Widget _panel(BuildContext context, Widget child, {bool plain = false}) =>
    plain
        ? child
        : Container(
          padding: const EdgeInsets.all(PageGrid.space5),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            border: Border.all(color: context.chessColors.divider),
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );

Widget _stack(
  List<Widget> children, {
  double gap = PageGrid.space4,
  CrossAxisAlignment alignment = CrossAxisAlignment.start,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: alignment,
  spacing: gap,
  children: children,
);

Widget _columns(
  double width,
  List<Widget> children, {
  double breakpoint = 768,
  double gap = PageGrid.space6,
  List<int> weights = const [1, 1],
  CrossAxisAlignment alignment = CrossAxisAlignment.start,
}) =>
    width < breakpoint
        ? _stack(children, gap: gap)
        : Row(
          spacing: gap,
          crossAxisAlignment: alignment,
          children: [
            for (final (i, child) in children.indexed)
              Expanded(flex: weights[i], child: child),
          ],
        );

/// Cards in [count] columns. With [equalHeight] every card in a row takes
/// the row's tallest height (cards must not hold a [LayoutBuilder]).
Widget _grid(
  double width,
  List<Widget> children, {
  required int count,
  double gap = _gridGap,
  double breakpoint = 768,
  bool equalHeight = false,
}) => LayoutBuilder(
  builder: (context, constraints) {
    if (width < breakpoint || constraints.maxWidth < 360) {
      return _stack(children, gap: gap, alignment: CrossAxisAlignment.stretch);
    }
    if (equalHeight) {
      return _stack(
        [
          for (var i = 0; i < children.length; i += count)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  for (var j = i; j < i + count; j++)
                    Expanded(
                      child:
                          j < children.length
                              ? children[j]
                              : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
        gap: gap,
        alignment: CrossAxisAlignment.stretch,
      );
    }
    final itemWidth = (constraints.maxWidth - gap * (count - 1)) / count;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final child in children) SizedBox(width: itemWidth, child: child),
      ],
    );
  },
);

TextStyle _bodyStyle(BuildContext context, double size) => TextStyle(
  fontSize: size,
  height: 1.55,
  color: context.chessColors.secondary,
);

Widget _body(
  BuildContext context,
  String text, {
  double size = 15,
  Color? color,
}) => Text(text, style: _bodyStyle(context, size).copyWith(color: color));

/// The eyebrow above a title.
Widget _label(BuildContext context, String text, {double size = 12}) => Text(
  text.toUpperCase(),
  style: TextStyle(
    fontSize: size,
    color: context.chessColors.accent,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.2,
    height: 1.5,
  ),
);

TextStyle _titleStyle(BuildContext context, double size) => PageTitleRow
    .titleStyle
    .copyWith(color: context.chessColors.foreground)
    .copyWith(
      fontSize: size,
      height: size >= 30 ? 1.12 : 1.2,
      letterSpacing: size >= 30 ? -size * 0.015 : -0.2,
    );

Widget _title(
  BuildContext context,
  String title,
  double size, {
  TextAlign? alignment,
}) => Semantics(
  header: true,
  child: Text(title, textAlign: alignment, style: _titleStyle(context, size)),
);

/// A card's heading: the app's section style.
Widget _cardTitle(BuildContext context, String title, {double size = 17}) =>
    Semantics(
      header: true,
      child: Text(
        title,
        style: PageTitleRow.sectionStyle
            .copyWith(color: context.chessColors.foreground)
            .copyWith(fontSize: size),
      ),
    );

Widget _appTitle(
  BuildContext context,
  String first,
  String second,
  double size, {
  bool inline = false,
  String secondPrefix = '',
}) => Semantics(
  header: true,
  child: Text.rich(
    TextSpan(
      text: inline ? '$first $secondPrefix' : '$first\n$secondPrefix',
      children: [
        TextSpan(
          text: second,
          style: TextStyle(color: context.chessColors.accent),
        ),
      ],
    ),
    style: _titleStyle(context, size),
  ),
);

Widget _platformIcon(IconData icon, double size, Color color) {
  // Use the website's transparent store glyphs. The sign-in Apple asset
  // includes a white background that becomes a solid block when tinted.
  final platform = switch (icon) {
    FIcons.apple => 'apple',
    FIcons.play => 'play',
    FIcons.panelsTopLeft => 'windows',
    FIcons.terminal => 'linux',
    _ => null,
  };
  if (platform != null) {
    return SvgPicture.asset(
      'assets/marketing/store-$platform.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
  return Icon(icon, size: size, color: color);
}

/// The landing pages' call to action, in the app's hero button look
/// (`DesktopHeroActionButton`): a [kPrimaryColor] plate for the main
/// action, a [kBlack2Color] one with a [kDividerColor] edge for the rest,
/// rounded 8. [subtitle] adds the store line above the label.
Widget _button(
  BuildContext context,
  String label,
  VoidCallback onPress, {
  required bool filled,
  IconData? icon,
  String? subtitle,
}) => _MarketingButton(
  label: label,
  onPress: onPress,
  filled: filled,
  icon: icon,
  subtitle: subtitle,
);

class _MarketingButton extends StatefulWidget {
  const _MarketingButton({
    required this.label,
    required this.onPress,
    required this.filled,
    this.icon,
    this.subtitle,
  });

  final String label;
  final VoidCallback onPress;
  final bool filled;
  final IconData? icon;
  final String? subtitle;

  @override
  State<_MarketingButton> createState() => _MarketingButtonState();
}

class _MarketingButtonState extends State<_MarketingButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final filled = widget.filled;
    final foreground =
        filled
            ? context.chessColors.background
            : context.chessColors.foreground;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DesktopKeyboardAction(
        label: widget.label,
        onPress: widget.onPress,
        focusRingRadius: 8,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(minHeight: 40),
          decoration: BoxDecoration(
            color:
                filled
                    ? context.chessColors.accent.withValues(
                      alpha: _hovered ? 1 : 0.92,
                    )
                    : (_hovered
                        ? context.chessColors.hover
                        : context.chessColors.panel),
            border: Border.all(
              color:
                  filled
                      ? context.chessColors.accent.withValues(alpha: 0.5)
                      : (_hovered
                          ? context.chessColors.accent.withValues(alpha: 0.42)
                          : context.chessColors.divider),
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: PageGrid.space4,
            vertical: widget.subtitle == null ? 11 : 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: PageGrid.space2 + 2,
            children: [
              if (widget.icon case final icon?)
                _platformIcon(icon, 16, foreground),
              Flexible(
                child: _stack([
                  if (widget.subtitle case final subtitle?)
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color:
                            filled
                                ? context.chessColors.background.withValues(
                                  alpha: 0.8,
                                )
                                : context.chessColors.secondary,
                      ),
                    ),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: foreground,
                    ),
                  ),
                ], gap: 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Asset {
  const _Asset(this.name, this.alt, this.width, this.height);
  final String name;
  final String alt;
  final int width;
  final int height;
}

const _tournaments = _Asset(
  'tournaments.png',
  'ChessEver tournament feed on mobile',
  820,
  1869,
);
const _workspace = _Asset(
  'workspace.webp',
  'ChessEver workspace with a large board, tournament games, Stockfish analysis and annotated notation',
  1920,
  1032,
);
const _websitePhone = _Asset(
  'website-on-phone.webp',
  'The ChessEver public tournament-following website on a phone',
  780,
  1688,
);
const _opening = _Asset(
  'opening-preparation.jpg',
  'ChessEver opening tree and matching games beside the board and engine analysis',
  1280,
  752,
);
const _preparation = _Asset(
  'player-preparation.jpg',
  'ChessEver player preparation with ChessEver, Chess.com, and Lichess connected to Build Tree',
  1280,
  752,
);
const _mobileBoards = _Asset(
  'mobile-boards.png',
  'The ChessEver mobile app showing multiple boards together',
  628,
  1280,
);
const _mobileAnalysis = _Asset(
  'mobile-analysis.webp',
  'ChessEver mobile game analysis with a board, player clocks and notation',
  574,
  1280,
);

class _Screenshot extends StatelessWidget {
  const _Screenshot(
    this.asset, {
    this.caption,
    this.detail,
    this.frame,
    this.radius = 8,
    this.zoom = false,
  });

  final _Asset asset;
  final String? caption;
  final String? detail;
  final String? frame;
  final double radius;
  final bool zoom;

  Widget _image() => Image.asset(
    'assets/marketing/${asset.name}',
    cacheWidth: asset.width,
    cacheHeight: asset.height,
    semanticLabel: asset.alt,
    fit: BoxFit.contain,
  );

  void _enlarge(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    showDesktopDialog<void>(
      context,
      constraints: BoxConstraints(
        maxWidth: viewport.width - 32,
        maxHeight: viewport.height - 32,
      ),
      builder:
          (context) => ColoredBox(
            color: context.chessColors.background,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _stack(
                [
                  Align(
                    alignment: Alignment.centerRight,
                    child: DesktopDialogButton(
                      label: 'Close',
                      tone: DesktopDialogButtonTone.ghost,
                      onPress: () => Navigator.of(context).pop(),
                    ),
                  ),
                  Flexible(
                    child: InteractiveViewer(maxScale: 5, child: _image()),
                  ),
                ],
                gap: 8,
                alignment: CrossAxisAlignment.center,
              ),
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final picture = AspectRatio(
      aspectRatio: asset.width / asset.height,
      child: _image(),
    );
    return _stack(
      [
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: context.chessColors.divider),
            borderRadius: borderRadius,
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: _stack([
              if (frame case final label?)
                ColoredBox(
                  color: context.chessColors.hover,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          FIcons.ellipsis,
                          color: context.chessColors.accent,
                          size: 20,
                        ),
                        const Spacer(),
                        Flexible(
                          flex: 5,
                          child: _label(context, label, size: 10),
                        ),
                      ],
                    ),
                  ),
                ),
              if (zoom)
                DesktopKeyboardAction(
                  label: 'Enlarge ${asset.alt}',
                  onPress: () => _enlarge(context),
                  focusRingRadius: radius,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      picture,
                      Padding(
                        padding: EdgeInsets.all(8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.chessColors.background,
                            borderRadius: BorderRadius.all(Radius.circular(6)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(
                              FIcons.zoomIn,
                              color: context.chessColors.foreground,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                picture,
            ], gap: 0),
          ),
        ),
        if (caption case final text?)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 14,
            runSpacing: 4,
            children: [
              _body(context, text, size: 11),
              if (detail case final secondary?)
                _body(context, secondary, size: 11),
            ],
          ),
      ],
      gap: 10,
      alignment: CrossAxisAlignment.stretch,
    );
  }
}
