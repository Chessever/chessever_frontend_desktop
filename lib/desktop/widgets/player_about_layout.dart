import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

// The About page of a player profile, shared by Memorial and regular players:
// the life story, with the dates beside it. Results are on Overview.

class PlayerAboutLayout extends StatelessWidget {
  const PlayerAboutLayout({super.key, required this.story, this.facts});

  final Widget story;

  /// "At a glance". Left out when nothing is known.
  final Widget? facts;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final gap = phone ? 12.0 : 14.0;
    return DesktopScrollHost(
      child: SingleChildScrollView(
        padding:
            phone
                ? const EdgeInsets.fromLTRB(12, 12, 12, 76)
                : PageGrid.sides(context, top: 16, bottom: 24, phone: 20),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final facts = this.facts;
                if (constraints.maxWidth >= 900 && facts != null) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 62, child: story),
                      SizedBox(width: gap),
                      Expanded(flex: 38, child: facts),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [if (facts != null) facts, story],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerAboutPanel extends StatelessWidget {
  const PlayerAboutPanel({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    return Container(
      padding: EdgeInsets.all(phone ? 16 : 20),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

typedef PlayerAboutHighlight = ({String? year, String label});

/// The life story with its career timeline, and what follows it.
class PlayerAboutStory extends StatelessWidget {
  const PlayerAboutStory({
    super.key,
    required this.summary,
    required this.highlights,
    this.footer,
  });

  final List<String> summary;
  final List<PlayerAboutHighlight> highlights;

  /// Stands under the timeline, such as the regular profile's sources.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final years = highlights.map((item) => item.year?.length ?? 0);
    // Some entries span years ("1950s–1970s").
    final yearWidth =
        years.any((length) => length > 5)
            ? 92.0
            : years.any((length) => length > 0)
            ? 48.0
            : 0.0;
    return PlayerAboutPanel(
      title: 'Life & career',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, paragraph) in summary.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
              child: ConstrainedBox(
                // Longer lines are hard to follow.
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  paragraph,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 15,
                    height: 1.65,
                  ),
                ),
              ),
            ),
          if (highlights.isNotEmpty) ...[
            const SizedBox(height: 28),
            const PlayerAboutHeading('Career highlights'),
            const SizedBox(height: 14),
            for (final (index, highlight) in highlights.indexed)
              _CareerHighlight(
                highlight: highlight,
                yearWidth: yearWidth,
                last: index == highlights.length - 1,
              ),
          ],
          if (footer case final footer?) ...[
            const SizedBox(height: 28),
            footer,
          ],
        ],
      ),
    );
  }
}

/// A heading inside a panel, below the panel's own title.
class PlayerAboutHeading extends StatelessWidget {
  const PlayerAboutHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: context.chessColors.foreground,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// One fact: its name on the left, its value on the right.
class PlayerAboutFact extends StatelessWidget {
  const PlayerAboutFact({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.first = false,
    this.last = false,
  });

  final String label;
  final String value;
  final String? detail;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(top: first ? 0 : 10, bottom: last ? 0 : 10),
      decoration:
          last
              ? null
              : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: context.chessColors.divider),
                ),
              ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: context.chessColors.metadata,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (detail?.isNotEmpty == true) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One step on the career timeline. The line runs from dot to dot.
class _CareerHighlight extends StatelessWidget {
  const _CareerHighlight({
    required this.highlight,
    required this.yearWidth,
    required this.last,
  });

  final PlayerAboutHighlight highlight;
  final double yearWidth;
  final bool last;

  static const _dotTop = 6.0;
  static const _dot = 8.0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        if (!last)
          Positioned(
            left: _dot / 2 - 0.5,
            top: _dotTop + _dot + 3,
            bottom: 3 - _dotTop,
            width: 1,
            child: ColoredBox(
              color: context.chessColors.foreground.withValues(alpha: 0.2),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: _dot,
                height: _dot,
                margin: const EdgeInsets.only(top: _dotTop),
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width:
                    yearWidth *
                    math.max(
                      1,
                      MediaQuery.textScalerOf(context).scale(14) / 14,
                    ),
                child: Text(
                  highlight.year ?? '',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  highlight.label,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 14,
                    height: 1.45,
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
