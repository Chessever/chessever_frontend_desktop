import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';

// The phone's rich article blocks (`news_rich_blocks.dart`) set in the
// desktop reader's type: markdown prose, section headings, YouTube frames and
// the official team results and pairings tables.

/// Opens a resolved article link; the reader decides in-app or browser.
typedef NewsLinkHandler = void Function(Uri uri);

const double _radius = 8;

/// Widest an inline article picture is drawn: the reading column.
const double kNewsInlineImageMaxWidth = 848;

/// The reader's body text, shared by prose and the blocks around it.
const TextStyle kNewsBodyStyle = TextStyle(
  color: Color(0xFFF0F0F3),
  fontSize: 16,
  height: 1.62,
);

TextStyle _smallStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 13,
  height: 1.45,
);

// -----------------------------------------------------------------------------
// Markdown prose
// -----------------------------------------------------------------------------

/// One run of article prose, rendered as markdown at reading size.
class NewsMarkdown extends StatelessWidget {
  const NewsMarkdown({
    super.key,
    required this.markdown,
    required NewsLinkHandler this.onLink,
  }) : onMove = null,
       _lead = false;

  /// Prose told over a board: its moves (`newsMovesMarkdown`) stand out from
  /// the names, and a tap passes on what the link says as well.
  const NewsMarkdown.story({
    super.key,
    required this.markdown,
    required void Function(Uri uri, String text) this.onMove,
  }) : onLink = null,
       _lead = false;

  /// The quieter line under a story's headline.
  const NewsMarkdown.lead({
    super.key,
    required this.markdown,
    required NewsLinkHandler this.onLink,
  }) : onMove = null,
       _lead = true;

  final String markdown;
  final NewsLinkHandler? onLink;
  final void Function(Uri uri, String text)? onMove;
  final bool _lead;

  void _open(Uri uri, [String text = '']) =>
      onMove == null ? onLink!(uri) : onMove!(uri, text);

  static MarkdownStyleSheet _styleSheet(BuildContext context) {
    final body =
        context.chessColors.isLight
            ? kNewsBodyStyle.copyWith(color: context.chessColors.foreground)
            : kNewsBodyStyle;
    final link =
        context.chessColors.isLight
            ? context.chessColors.active
            : context.chessColors.accent;
    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      a: body.copyWith(
        color: link,
        decoration: TextDecoration.underline,
        decorationColor: link.withValues(alpha: 0.45),
      ),
      strong: body.copyWith(fontWeight: FontWeight.w700),
      em: body.copyWith(fontStyle: FontStyle.italic),
      del: body.copyWith(decoration: TextDecoration.lineThrough),
      h1: body.copyWith(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3),
      h2: body.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      h3: body.copyWith(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      h4: body.copyWith(fontWeight: FontWeight.w600),
      h5: body.copyWith(fontWeight: FontWeight.w600),
      h6: body.copyWith(fontWeight: FontWeight.w600),
      h1Padding: const EdgeInsets.only(top: 12),
      h2Padding: const EdgeInsets.only(top: 10),
      h3Padding: const EdgeInsets.only(top: 8),
      blockSpacing: 10,
      pPadding: const EdgeInsets.only(bottom: 8),
      listIndent: 22,
      listBullet: body.copyWith(color: context.chessColors.secondary),
      blockquote: body.copyWith(
        color: context.chessColors.foreground,
        fontWeight: FontWeight.w500,
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(24, 20, 22, 20),
      blockquoteDecoration: BoxDecoration(
        color:
            context.chessColors.isLight
                ? context.chessColors.hover
                : const Color(0xFF1A2023),
        border: Border(
          left: BorderSide(color: context.chessColors.accent, width: 3),
        ),
        borderRadius: BorderRadius.horizontal(right: Radius.circular(_radius)),
      ),
      code: _smallStyle(context).copyWith(
        fontFamily: 'monospace',
        backgroundColor: context.chessColors.panel,
      ),
      codeblockPadding: const EdgeInsets.all(14),
      codeblockDecoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(_radius),
      ),
      tableHead: _smallStyle(context).copyWith(fontWeight: FontWeight.w600),
      tableBody: _smallStyle(context),
      tableHeadAlign: TextAlign.left,
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableHeadCellsDecoration: BoxDecoration(color: context.chessColors.panel),
      tableBorder: TableBorder(
        horizontalInside: BorderSide(color: context.chessColors.divider),
        bottom: BorderSide(color: context.chessColors.divider),
      ),
      tableScrollbarThumbVisibility: false,
      horizontalRuleDecoration: BoxDecoration(
        color: context.chessColors.divider,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MarkdownBody(
    data: markdown,
    softLineBreak: true,
    onTapLink: (text, href, title) {
      final uri = resolveNewsHref(href);
      if (uri != null) _open(uri, text);
    },
    imageBuilder:
        (uri, title, alt) => _MarkdownImage(uri: uri, alt: alt, onLink: _open),
    styleSheet:
        onMove == null && !_lead
            ? _styleSheet(context)
            : _storySheet(context, _styleSheet(context)),
  );

  MarkdownStyleSheet _storySheet(
    BuildContext context,
    MarkdownStyleSheet sheet,
  ) {
    final colors = context.chessColors;
    final body = sheet.p!.copyWith(
      fontSize: 17,
      color: _lead ? colors.secondary : null,
      height: _lead ? 1.5 : null,
    );
    final figures = body.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return sheet.copyWith(
      p: body,
      a: body.copyWith(
        color:
            _lead
                ? colors.foreground
                : colors.isLight
                ? colors.active
                : colors.accent,
        decoration: TextDecoration.none,
      ),
      strong: figures.copyWith(
        color: colors.foreground,
        decoration: TextDecoration.underline,
        decorationColor: colors.accent.withValues(alpha: 0.6),
      ),
      code: figures.copyWith(
        color: colors.isLight ? Colors.white : const Color(0xFF0C0C0E),
        backgroundColor: colors.isLight ? colors.active : colors.accent,
        decoration: TextDecoration.none,
        // Named, or the package's own monospace shows through.
        fontFamily:
            body.fontFamily ??
            Theme.of(context).textTheme.bodyMedium?.fontFamily,
      ),
    );
  }
}

/// Whether an inline picture at [uri] may load on its own: the desktop's
/// editorial image hosts (chessever.com, the production Storage bucket,
/// YouTube's thumbnails) plus a partner's own picture hosts. A picture
/// anywhere else would hand each reader's address to that host the moment
/// the article opens, so it shows as a link instead.
bool isNewsImageSourceAllowed(Uri uri) {
  if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (NewsPublisher.values.any((p) => p.imageHosts.contains(host))) {
    return true;
  }
  return editorialImage(uri.toString()) != null;
}

class _MarkdownImage extends StatelessWidget {
  const _MarkdownImage({
    required this.uri,
    required this.alt,
    required this.onLink,
  });

  final Uri uri;
  final String? alt;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context) {
    final resolved = resolveNewsHref(uri.toString());
    if (resolved == null) return const SizedBox.shrink();
    if (!isNewsImageSourceAllowed(resolved)) {
      return _ImageLink(uri: resolved, alt: alt, onLink: onLink);
    }
    // No LayoutBuilder (so not InboxImage): a markdown table sizes its
    // columns from each cell's intrinsic width, which a LayoutBuilder cannot
    // report. The decode width comes from the reading column instead.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = (kNewsInlineImageMaxWidth * dpr).ceil().clamp(1, 2048);
    return Semantics(
      image: true,
      label: alt,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: Image(
          // Width only: the height follows the image's own aspect ratio.
          image: ResizeImage.resizeIfNeeded(
            decodeWidth,
            null,
            CachedNetworkImageProvider(
              resolved.toString(),
              imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
            ),
          ),
          fit: BoxFit.fitWidth,
          frameBuilder:
              (_, child, frame, synchronous) =>
                  frame != null || synchronous
                      ? child
                      : SizedBox(
                        width: 240,
                        height: 135,
                        child: ColoredBox(color: context.chessColors.panel),
                      ),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// A picture from a host outside the allowed set: nothing is fetched until
/// the reader clicks, which opens it in the browser.
class _ImageLink extends StatelessWidget {
  const _ImageLink({
    required this.uri,
    required this.alt,
    required this.onLink,
  });

  final Uri uri;
  final String? alt;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context) {
    final caption = alt?.trim() ?? '';
    final label = caption.isEmpty ? 'Image' : caption;
    return NewsLinkSurface(
      label: '$label, image on ${uri.host}',
      onPress: () => onLink(uri),
      builder:
          (hovered) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: label,
                          style: TextStyle(
                            color:
                                hovered
                                    ? context.chessColors.foreground
                                    : context.chessColors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: '  ${uri.host}',
                          style: TextStyle(color: context.chessColors.hint),
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 6),
                NewsOutArrow(
                  color:
                      hovered
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                  size: 12,
                ),
              ],
            ),
          ),
    );
  }
}

// -----------------------------------------------------------------------------
// Section heading, YouTube
// -----------------------------------------------------------------------------

class NewsSectionHeading extends StatelessWidget {
  const NewsSectionHeading({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 21,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      ),
    ),
  );
}

/// The web embeds the video; the desktop shows its frame and hands the
/// click to YouTube in the browser.
class NewsYoutubeCard extends StatelessWidget {
  const NewsYoutubeCard({
    super.key,
    required this.videoId,
    required this.onLink,
    required this.width,
  });

  final String videoId;
  final NewsLinkHandler onLink;

  /// The reading column's width; the frame is drawn 16:9 across it.
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = width * 9 / 16;
    return NewsLinkSurface(
      label: 'Play video on YouTube',
      onPress: () => onLink(Uri.parse('https://youtu.be/$videoId')),
      builder:
          (hovered) => DecoratedBox(
            decoration: BoxDecoration(
              color:
                  hovered
                      ? context.chessColors.hover
                      : context.chessColors.panel,
              borderRadius: BorderRadius.circular(_radius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(_radius),
                  ),
                  child: NewsCoverImage(
                    url: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
                    width: width,
                    height: height,
                    alignment: Alignment.center,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Play on YouTube',
                          style: TextStyle(
                            color:
                                hovered
                                    ? context.chessColors.foreground
                                    : context.chessColors.secondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      NewsOutArrow(
                        color:
                            hovered
                                ? context.chessColors.foreground
                                : context.chessColors.secondary,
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

/// The up-and-out arrow on every link that leaves the app (the phone's).
class NewsOutArrow extends StatelessWidget {
  const NewsOutArrow({super.key, required this.color, this.size = 14});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _OutArrowPainter(color));
}

class _OutArrowPainter extends CustomPainter {
  _OutArrowPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.12
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    // Shaft, then a head whose arms are a touch longer than usual.
    canvas.drawLine(Offset(s * 0.2, s * 0.8), Offset(s * 0.8, s * 0.2), paint);
    canvas.drawPath(
      Path()
        ..moveTo(s * 0.3, s * 0.2)
        ..lineTo(s * 0.8, s * 0.2)
        ..lineTo(s * 0.8, s * 0.7),
      paint,
    );
  }

  @override
  bool shouldRepaint(_OutArrowPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// A click target for a link or a toggle in the article: pointer cursor,
/// a tonal hover passed to [builder], and Tab / Enter / Space reach.
class NewsLinkSurface extends StatefulWidget {
  const NewsLinkSurface({
    super.key,
    required this.label,
    required this.onPress,
    required this.builder,
  });

  final String label;
  final VoidCallback onPress;
  final Widget Function(bool hovered) builder;

  @override
  State<NewsLinkSurface> createState() => _NewsLinkSurfaceState();
}

class _NewsLinkSurfaceState extends State<NewsLinkSurface> {
  bool _hovered = false;

  void _hover(bool value) {
    if (_hovered != value && mounted) setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) => DesktopKeyboardAction(
    label: widget.label,
    onPress: widget.onPress,
    focusRingRadius: _radius,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!scrollHoverSuppressed) _hover(true);
      },
      onHover: (_) {
        if (!_hovered && !scrollHoverSuppressed) _hover(true);
      },
      onExit: (_) => _hover(false),
      child: widget.builder(_hovered),
    ),
  );
}

// -----------------------------------------------------------------------------
// Team results and pairings
// -----------------------------------------------------------------------------

/// Official team results: one row per match, click for its four boards.
class NewsResultsView extends StatelessWidget {
  const NewsResultsView({
    super.key,
    required this.snapshot,
    required this.onLink,
  });

  final NewsResultsSnapshot snapshot;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context) => _StructuredFrame(
    title: snapshot.title,
    hint: 'Click a match for all four boards.',
    sourceUrl: snapshot.sourceUrl,
    lastUpdate: snapshot.lastUpdate,
    onLink: onLink,
    matches: [
      for (var i = 0; i < snapshot.matches.length; i++)
        _ResultsMatchTile(number: i + 1, match: snapshot.matches[i]),
    ],
    groups: [
      if (snapshot.notPaired.isNotEmpty)
        _TeamGroup(
          title: 'Not paired',
          note: 'No opponent and no match score this round.',
          teams: snapshot.notPaired,
        ),
    ],
  );
}

/// Official team pairings: one row per match, click for its boards.
class NewsPairingsView extends StatelessWidget {
  const NewsPairingsView({
    super.key,
    required this.snapshot,
    required this.onLink,
  });

  final NewsPairingsSnapshot snapshot;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context) => _StructuredFrame(
    title: snapshot.title,
    hint: 'Click a match for its board pairings.',
    sourceUrl: snapshot.sourceUrl,
    lastUpdate: snapshot.lastUpdate,
    onLink: onLink,
    matches: [
      for (var i = 0; i < snapshot.matches.length; i++)
        _PairingsMatchTile(number: i + 1, match: snapshot.matches[i]),
    ],
    groups: [
      if (snapshot.notPaired.isNotEmpty)
        _TeamGroup(
          title: 'Not paired',
          note: 'No opponent this round.',
          teams: snapshot.notPaired,
        ),
      if (snapshot.byes.isNotEmpty)
        _TeamGroup(title: 'Bye', note: null, teams: snapshot.byes),
    ],
  );
}

class _StructuredFrame extends StatelessWidget {
  const _StructuredFrame({
    required this.title,
    required this.hint,
    required this.matches,
    required this.groups,
    required this.sourceUrl,
    required this.lastUpdate,
    required this.onLink,
  });

  final String title;
  final String hint;
  final List<Widget> matches;
  final List<Widget> groups;
  final String? sourceUrl;
  final String? lastUpdate;
  final NewsLinkHandler onLink;

  @override
  Widget build(BuildContext context) {
    final source = sourceUrl == null ? null : Uri.tryParse(sourceUrl!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 17,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          hint,
          style: TextStyle(color: context.chessColors.secondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < matches.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          matches[i],
        ],
        for (final group in groups) ...[const SizedBox(height: 20), group],
        if (source != null) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: NewsLinkSurface(
              label: 'Official data on chess-results.com',
              onPress: () => onLink(source),
              builder:
                  (hovered) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            [
                              'Official data: chess-results.com',
                              if (lastUpdate != null) 'updated $lastUpdate',
                            ].join(', '),
                            style: TextStyle(
                              color:
                                  hovered
                                      ? context.chessColors.foreground
                                      : context.chessColors.secondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        NewsOutArrow(
                          color:
                              hovered
                                  ? context.chessColors.foreground
                                  : context.chessColors.secondary,
                          size: 11,
                        ),
                      ],
                    ),
                  ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A match row that opens to show its boards. The reveal and the chevron
/// share one eased progress, and the boards are built only while open.
class _ExpandableMatch extends StatefulWidget {
  const _ExpandableMatch({
    required this.semanticsLabel,
    required this.header,
    required this.body,
  });

  final String semanticsLabel;
  final Widget header;
  final WidgetBuilder body;

  @override
  State<_ExpandableMatch> createState() => _ExpandableMatchState();
}

// An opened match pins its row so it is still open after scrolling away
// and back in the lazy reader body; closed rows recycle as usual.
class _ExpandableMatchState extends State<_ExpandableMatch>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  @override
  bool get wantKeepAlive => _open;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      expanded: _open,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _open ? 1 : 0),
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder:
            (context, t, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NewsLinkSurface(
                  label: widget.semanticsLabel,
                  onPress: () {
                    setState(() => _open = !_open);
                    updateKeepAlive();
                  },
                  builder:
                      (hovered) => AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        constraints: const BoxConstraints(minHeight: 52),
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        decoration: BoxDecoration(
                          color:
                              hovered || _open
                                  ? context.chessColors.hover
                                  : context.chessColors.panel,
                          borderRadius: BorderRadius.vertical(
                            top: const Radius.circular(_radius),
                            bottom: Radius.circular(t > 0 ? 0 : _radius),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: widget.header),
                            SizedBox(
                              width: 28,
                              child: Center(
                                child: Transform.rotate(
                                  angle: t * 3.141592653589793,
                                  child: CustomPaint(
                                    size: Size(12, 8),
                                    painter: _ChevronPainter(
                                      context.chessColors.secondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                ),
                if (t > 0.001)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.chessColors.hover,
                      borderRadius: BorderRadius.vertical(
                        bottom: Radius.circular(_radius),
                      ),
                    ),
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: t,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: widget.body(context),
                        ),
                      ),
                    ),
                  ),
              ],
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

/// `2.5` → `2½`, `0.5` → `½`: chess scores read in halves.
String newsScoreLabel(String score) {
  final value = double.tryParse(score.startsWith('.') ? '0$score' : score);
  if (value == null) return score;
  final whole = value.floor();
  final half = value - whole >= 0.5;
  if (!half) return '$whole';
  return whole == 0 ? '½' : '$whole½';
}

enum _Outcome { win, loss, draw }

_Outcome _outcome(String mine, String theirs) {
  final a = double.tryParse(mine.startsWith('.') ? '0$mine' : mine) ?? 0;
  final b = double.tryParse(theirs.startsWith('.') ? '0$theirs' : theirs) ?? 0;
  if (a > b) return _Outcome.win;
  if (a < b) return _Outcome.loss;
  return _Outcome.draw;
}

TextStyle _scoreStyle(BuildContext context, _Outcome outcome, double size) =>
    TextStyle(
      fontSize: size,
      height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: switch (outcome) {
        _Outcome.win => context.chessColors.foreground,
        _Outcome.loss => context.chessColors.hint,
        _Outcome.draw => context.chessColors.secondary,
      },
      fontWeight: outcome == _Outcome.win ? FontWeight.w700 : FontWeight.w500,
    );

class _TeamName extends StatelessWidget {
  const _TeamName({required this.team, this.end = false});

  final NewsTeam team;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final name = Flexible(
      child: Text(
        team.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: end ? TextAlign.right : TextAlign.left,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          height: 1.25,
        ),
      ),
    );
    final flag =
        newsFederationHasFlag(team.federation)
            ? FederationFlag(
              federation: team.federation,
              width: 18,
              height: 12,
              borderRadius: BorderRadius.circular(2),
            )
            : null;
    return Row(
      mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        if (!end && flag != null) ...[flag, const SizedBox(width: 8)],
        name,
        if (end && flag != null) ...[const SizedBox(width: 8), flag],
      ],
    );
  }
}

class _MatchNumber extends StatelessWidget {
  const _MatchNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 28,
    child: Text(
      '$number',
      style: TextStyle(
        color: context.chessColors.hint,
        fontSize: 12,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _ResultsMatchTile extends StatelessWidget {
  const _ResultsMatchTile({required this.number, required this.match});

  final int number;
  final NewsResultsMatch match;

  @override
  Widget build(BuildContext context) {
    final parts = match.score.split('-');
    final scoreA = parts.first;
    final scoreB = parts.length > 1 ? parts[1] : '';
    final labelA = newsScoreLabel(scoreA);
    final labelB = newsScoreLabel(scoreB);
    return _ExpandableMatch(
      semanticsLabel:
          'Match $number: ${match.teamA.name} $labelA, '
          '${match.teamB.name} $labelB. Boards',
      header: Row(
        children: [
          _MatchNumber(number),
          Expanded(child: _TeamName(team: match.teamA)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: labelA,
                    style: _scoreStyle(context, _outcome(scoreA, scoreB), 15),
                  ),
                  TextSpan(
                    text: '  –  ',
                    style: _scoreStyle(context, _Outcome.loss, 15),
                  ),
                  TextSpan(
                    text: labelB,
                    style: _scoreStyle(context, _outcome(scoreB, scoreA), 15),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: _TeamName(team: match.teamB, end: true)),
        ],
      ),
      body:
          (context) => Column(
            children: [
              for (final game in match.games) _ResultBoardRow(game: game),
            ],
          ),
    );
  }
}

class _PairingsMatchTile extends StatelessWidget {
  const _PairingsMatchTile({required this.number, required this.match});

  final int number;
  final NewsPairingsMatch match;

  @override
  Widget build(BuildContext context) => _ExpandableMatch(
    semanticsLabel:
        'Match $number: ${match.teamA.name} versus ${match.teamB.name}. '
        '${match.games.isEmpty ? 'Boards pending' : 'Boards'}',
    header: Row(
      children: [
        _MatchNumber(number),
        Expanded(child: _TeamName(team: match.teamA)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'vs',
            style: TextStyle(color: context.chessColors.hint, fontSize: 12),
          ),
        ),
        Expanded(child: _TeamName(team: match.teamB, end: true)),
      ],
    ),
    body:
        (context) =>
            match.games.isEmpty
                ? Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Boards pending',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                    ),
                  ),
                )
                : Column(
                  children: [
                    for (final game in match.games)
                      _PairingBoardRow(game: game),
                  ],
                ),
  );
}

String? _playerDetails(String? color, String? title, int? rating) {
  final parts = [
    if (color == 'w') 'White',
    if (color == 'b') 'Black',
    if (title != null && title.isNotEmpty) title,
    if (rating != null && rating > 0) '$rating',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String? _opposite(String color) => switch (color) {
  'w' => 'b',
  'b' => 'w',
  _ => null,
};

class _PlayerCell extends StatelessWidget {
  const _PlayerCell({
    required this.name,
    required this.details,
    this.end = false,
  });

  final String name;
  final String? details;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final align = end ? TextAlign.right : TextAlign.left;
    return Column(
      crossAxisAlignment:
          end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            height: 1.25,
          ),
        ),
        if (details != null) ...[
          const SizedBox(height: 2),
          Text(
            details!,
            textAlign: align,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 11.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

class _BoardFrame extends StatelessWidget {
  const _BoardFrame({
    required this.board,
    required this.left,
    required this.middle,
    required this.right,
  });

  final int board;
  final Widget left;
  final Widget middle;
  final Widget right;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Board $board',
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.background,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              SizedBox(width: 84, child: middle),
              Expanded(child: right),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ResultBoardRow extends StatelessWidget {
  const _ResultBoardRow({required this.game});

  final NewsResultGame game;

  @override
  Widget build(BuildContext context) {
    final parts = game.result.split('-');
    final a = parts.first;
    final b = parts.length > 1 ? parts[1] : '';
    final notPlayed = game.status == NewsBoardStatus.notPlayed;
    final status = switch (game.status) {
      NewsBoardStatus.forfeit => 'Forfeit',
      NewsBoardStatus.notPlayed => 'Not played',
      NewsBoardStatus.played => null,
    };
    return _BoardFrame(
      board: game.board,
      left: _PlayerCell(
        name: game.playerA,
        details: _playerDetails(game.colorA, game.titleA, game.ratingA),
      ),
      middle: Column(
        children: [
          Text.rich(
            notPlayed
                ? TextSpan(
                  text: '–',
                  style: _scoreStyle(context, _Outcome.draw, 14),
                )
                : TextSpan(
                  children: [
                    TextSpan(
                      text: newsScoreLabel(a),
                      style: _scoreStyle(context, _outcome(a, b), 14),
                    ),
                    TextSpan(
                      text: ' – ',
                      style: _scoreStyle(context, _Outcome.loss, 14),
                    ),
                    TextSpan(
                      text: newsScoreLabel(b),
                      style: _scoreStyle(context, _outcome(b, a), 14),
                    ),
                  ],
                ),
            textAlign: TextAlign.center,
          ),
          if (status != null) ...[
            const SizedBox(height: 2),
            Text(
              status,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 10.5,
              ),
            ),
          ],
        ],
      ),
      right: _PlayerCell(
        name: game.playerB,
        details: _playerDetails(
          _opposite(game.colorA),
          game.titleB,
          game.ratingB,
        ),
        end: true,
      ),
    );
  }
}

class _PairingBoardRow extends StatelessWidget {
  const _PairingBoardRow({required this.game});

  final NewsPairingGame game;

  @override
  Widget build(BuildContext context) => _BoardFrame(
    board: game.board,
    left: _PlayerCell(
      name: game.playerA,
      details: _playerDetails(game.colorA, game.titleA, game.ratingA),
    ),
    middle: Text(
      'vs',
      textAlign: TextAlign.center,
      style: TextStyle(color: context.chessColors.hint, fontSize: 12),
    ),
    right: _PlayerCell(
      name: game.playerB,
      details: _playerDetails(
        _opposite(game.colorA),
        game.titleB,
        game.ratingB,
      ),
      end: true,
    ),
  );
}

class _TeamGroup extends StatelessWidget {
  const _TeamGroup({
    required this.title,
    required this.note,
    required this.teams,
  });

  final String title;
  final String? note;
  final List<NewsTeam> teams;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (note != null) ...[
        const SizedBox(height: 2),
        Text(
          note!,
          style: TextStyle(color: context.chessColors.secondary, fontSize: 12),
        ),
      ],
      const SizedBox(height: 8),
      for (final team in teams)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Expanded(child: _TeamName(team: team)),
              if (team.seed != null)
                Text(
                  'Seed ${team.seed}',
                  style: TextStyle(
                    color: context.chessColors.hint,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}
