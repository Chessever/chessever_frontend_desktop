import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/news/news_rich_blocks.dart'
    show NewsLinkSurface, NewsOutArrow;
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

// The website's content blocks set in the desktop reading column: section
// headings, list items, questions, fact grids, comparison tables, related
// links and the one call to action. Hierarchy is carried by type, weight and
// space; the only filled surfaces are an open question and the table's rows.

const double _radius = 8;

/// A section (level 2) or subsection (level 3) heading. A section takes
/// the app's body heading ([PageTitleRow.sectionStyle.copyWith(color: context.chessColors.foreground)]), under the page
/// title; a subsection is the prose size in bold.
class SiteHeadingText extends StatelessWidget {
  const SiteHeadingText({super.key, required this.text, this.level = 2});

  final String text;
  final int level;

  static TextStyle _subsectionStyle(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 15.5,
    fontWeight: FontWeight.w700,
    height: 1.45,
  );

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style:
          level <= 2
              ? PageTitleRow.sectionStyle.copyWith(
                color: context.chessColors.foreground,
              )
              : _subsectionStyle(context),
    ),
  );
}

/// One item of a [SiteList]: the marker sits on the text's first baseline.
class SiteListItem extends StatelessWidget {
  const SiteListItem({
    super.key,
    required this.spans,
    required this.onLink,
    this.number,
  });

  final List<SiteSpan> spans;
  final SiteHrefHandler onLink;

  /// The item's number in an ordered list; null draws a bullet.
  final int? number;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      SizedBox(
        width: 26,
        child: Text(
          number == null ? '•' : '$number.',
          style: kSiteBodyStyle(context).copyWith(
            color: context.chessColors.secondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      Expanded(child: SiteRichText(spans: spans, onLink: onLink)),
    ],
  );
}

/// One question of a [SiteFaqs] block, closed until the reader opens it.
///
/// The body is a lazy list, so an open question pins its row (it stays open
/// after scrolling away and back); a closed one recycles like any row.
class SiteFaqItem extends StatefulWidget {
  const SiteFaqItem({super.key, required this.faq, required this.onLink});

  final SiteFaq faq;
  final SiteHrefHandler onLink;

  @override
  State<SiteFaqItem> createState() => _SiteFaqItemState();
}

class _SiteFaqItemState extends State<SiteFaqItem>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  @override
  bool get wantKeepAlive => _open;

  void _toggle() {
    setState(() => _open = !_open);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      expanded: _open,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _open ? 1 : 0),
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder:
            (context, t, _) => DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(
                  context.chessColors.panel.withValues(alpha: 0),
                  context.chessColors.panel,
                  t,
                ),
                borderRadius: BorderRadius.circular(_radius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NewsLinkSurface(
                    label: widget.faq.question,
                    onPress: _toggle,
                    builder:
                        (hovered) => Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.faq.question,
                                  style: TextStyle(
                                    color:
                                        hovered || _open
                                            ? context.chessColors.foreground
                                            : context.chessColors.foreground
                                                .withValues(alpha: 0.88),
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Transform.rotate(
                                angle: t * math.pi,
                                child: CustomPaint(
                                  size: const Size(12, 8),
                                  painter: _ChevronPainter(
                                    hovered
                                        ? context.chessColors.foreground
                                        : context.chessColors.secondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                          ),
                        ),
                  ),
                  if (t > 0.001)
                    ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: t,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          child: SiteRichText(
                            spans: widget.faq.answer,
                            onLink: widget.onLink,
                            style: kSiteBodyStyle(context).copyWith(
                              color: context.chessColors.foreground.withValues(
                                alpha: 0.86,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
      ),
    );
  }
}

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(1, 1.5)
        ..lineTo(size.width / 2, size.height - 1.5)
        ..lineTo(size.width - 1, 1.5),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.color != color;
}

/// The small heading a facts grid, table or link list may carry.
class _BlockTitle extends StatelessWidget {
  const _BlockTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: SiteHeadingText(text: text, level: 3),
  );
}

/// Label/value facts on one grid: every label in one column, every value
/// in the next, each pair on a shared baseline.
class SiteFactsView extends StatelessWidget {
  const SiteFactsView({super.key, required this.facts});

  final SiteFacts facts;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (facts.title case final String title) _BlockTitle(title),
      LayoutBuilder(
        builder: (context, constraints) {
          // A narrow column gives the label a little more of the width so
          // two-word labels do not break into a tall stack.
          final labelShare = constraints.maxWidth < 520 ? 0.4 : 0.34;
          return Table(
            columnWidths: {
              0: FractionColumnWidth(labelShare),
              1: const FlexColumnWidth(),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              for (final fact in facts.items)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 9, 20, 9),
                      child: Text(
                        fact.label,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Text(
                        fact.value,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 15,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    ],
  );
}

/// A comparison table: a header row, then one row per compared thing with
/// its label in the first column. Every cell sits on the shared column and
/// row grid; a table wider than the column scrolls sideways instead of
/// squeezing its cells. Cells with [SiteTable.cellSpans] carry their inline
/// links, reachable from the keyboard like any paragraph's.
class SiteTableView extends StatelessWidget {
  const SiteTableView({super.key, required this.table, required this.onLink});

  final SiteTable table;
  final SiteHrefHandler onLink;

  static const double _labelMinWidth = 180;
  static const double _cellMinWidth = 140;

  /// Header and rows padded to one width, so a missing cell holds its slot.
  ({List<String> header, List<List<String>> rows}) _normalized() {
    var width = table.columns.length;
    for (final row in table.rows) {
      width = math.max(width, row.length);
    }
    final header = [
      // The header may name only the compared columns.
      if (table.columns.length == width - 1) '',
      ...table.columns,
    ];
    List<String> pad(List<String> cells) => [
      ...cells,
      for (var i = cells.length; i < width; i++) '',
    ];
    return (header: pad(header), rows: [for (final r in table.rows) pad(r)]);
  }

  @override
  Widget build(BuildContext context) {
    final data = _normalized();
    final columnCount = data.header.length;
    if (columnCount == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (table.title case final String title) _BlockTitle(title),
        LayoutBuilder(
          builder: (context, constraints) {
            final minWidth = _labelMinWidth + _cellMinWidth * (columnCount - 1);
            final fits = minWidth <= constraints.maxWidth;
            final grid = Table(
              key: const ValueKey('site_table_grid'),
              columnWidths: {
                for (var c = 0; c < columnCount; c++)
                  c:
                      fits
                          ? FlexColumnWidth(c == 0 ? 1.35 : 1)
                          : FixedColumnWidth(
                            c == 0 ? _labelMinWidth : _cellMinWidth,
                          ),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              children: [
                TableRow(
                  children: [
                    for (final cell in data.header)
                      _TableCell(
                        cell,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                  ],
                ),
                for (var r = 0; r < data.rows.length; r++)
                  TableRow(
                    decoration:
                        r.isEven
                            ? BoxDecoration(
                              color: context.chessColors.panel,
                              borderRadius: BorderRadius.circular(6),
                            )
                            : null,
                    children: [
                      for (var c = 0; c < columnCount; c++)
                        _TableCell(
                          data.rows[r][c],
                          spans: table.cellSpans[(r, c)],
                          onLink: onLink,
                          style: TextStyle(
                            color:
                                c == 0
                                    ? context.chessColors.foreground
                                    : context.chessColors.foreground.withValues(
                                      alpha: 0.86,
                                    ),
                            fontSize: 14,
                            fontWeight:
                                c == 0 ? FontWeight.w600 : FontWeight.w400,
                            height: 1.45,
                          ),
                        ),
                    ],
                  ),
              ],
            );
            if (fits) return grid;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              primary: false,
              child: SizedBox(width: minWidth, child: grid),
            );
          },
        ),
      ],
    );
  }
}

class _TableCell extends StatelessWidget {
  const _TableCell(this.text, {required this.style, this.spans, this.onLink});

  final String text;
  final TextStyle style;

  /// The cell's runs when it carries links; drawn instead of [text].
  final List<SiteSpan>? spans;
  final SiteHrefHandler? onLink;

  @override
  Widget build(BuildContext context) {
    final spans = this.spans;
    final onLink = this.onLink;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child:
          spans != null && onLink != null
              ? SiteRichText(spans: spans, onLink: onLink, style: style)
              : Text(text, style: style),
    );
  }
}

/// Whether [uri] leaves ChessEver (gets the outward arrow).
bool _external(Uri? uri) {
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return true;
  final host = uri.host.toLowerCase();
  return host != 'chessever.com' &&
      host != 'www.chessever.com' &&
      host != 'app.chessever.com';
}

/// One row of a [SiteLinks] block: the page's name as a link and its line
/// of description underneath.
class SiteLinkRow extends StatelessWidget {
  const SiteLinkRow({
    super.key,
    required this.link,
    required this.resolved,
    required this.onLink,
  });

  final SiteLink link;

  /// [link]'s href resolved against chessever.com (null if it is not a URL).
  final Uri? resolved;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: NewsLinkSurface(
      label: link.label,
      onPress: () => onLink(link.href),
      builder: (hovered) {
        final color =
            hovered
                ? (context.chessColors.isLight
                    ? context.chessColors.foreground
                    : kSiteLinkHoverColor)
                : context.chessColors.accent;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LinkLabel(
                label: link.label,
                external: _external(resolved),
                color: color,
              ),
              if (link.description case final String description)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    description,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 14,
                      height: 1.5,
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

/// A [SiteLinks] block whose links carry no description (social links,
/// related pages): one row of names that wraps when the column is narrow.
class SiteInlineLinks extends StatelessWidget {
  const SiteInlineLinks({
    super.key,
    required this.links,
    required this.resolve,
    required this.onLink,
  });

  final List<SiteLink> links;

  /// Resolves a link's href against chessever.com (null if not a URL).
  final Uri? Function(String href) resolve;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 22,
    runSpacing: 2,
    children: [
      for (final link in links)
        NewsLinkSurface(
          label: link.label,
          onPress: () => onLink(link.href),
          builder:
              (hovered) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _LinkLabel(
                  label: link.label,
                  external: _external(resolve(link.href)),
                  color:
                      hovered
                          ? (context.chessColors.isLight
                              ? context.chessColors.foreground
                              : kSiteLinkHoverColor)
                          : context.chessColors.accent,
                ),
              ),
        ),
    ],
  );
}

class _LinkLabel extends StatelessWidget {
  const _LinkLabel({
    required this.label,
    required this.external,
    required this.color,
  });

  final String label;
  final bool external;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            height: 1.45,
          ),
        ),
      ),
      if (external) ...[
        const SizedBox(width: 6),
        NewsOutArrow(color: color, size: 12),
      ],
    ],
  );
}

/// A run of calls to action (the website's button row), in the shell's
/// toolbar-pill vocabulary with the brand tint a selected sidebar item
/// wears. They sit in one row and wrap when the column is narrow.
class SiteCallToActionRow extends StatelessWidget {
  const SiteCallToActionRow({
    super.key,
    required this.actions,
    required this.onLink,
  });

  final List<SiteCallToAction> actions;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final action in actions)
          SiteCallToActionButton(action: action, onLink: onLink),
      ],
    ),
  );
}

/// One call to action. A link to a section of the same page points down;
/// every other one points out.
class SiteCallToActionButton extends StatelessWidget {
  const SiteCallToActionButton({
    super.key,
    required this.action,
    required this.onLink,
  });

  final SiteCallToAction action;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    void press() => onLink(action.href);
    return DesktopKeyboardAction(
      label: action.label,
      onPress: press,
      focusRingRadius: _radius,
      child: DesktopToolbarPillButton(
        label: action.label,
        icon:
            action.href.startsWith('#')
                ? Icons.south_rounded
                : Icons.north_east_rounded,
        tone: DesktopToolbarPillTone.primary,
        height: 38,
        onPress: press,
      ),
    );
  }
}
