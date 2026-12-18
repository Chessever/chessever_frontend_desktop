import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/news/news_rich_blocks.dart'
    show NewsLinkSurface;
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// The headings of a long page beside its reading column.
///
/// It sits outside the page's scroll view, so it stays put while the page
/// moves. It is only as tall as its entries, so the space under it belongs
/// to the page; the list scrolls on its own only when the entries overflow
/// the pane. Only this list listens to [current]: following the reader's
/// section rebuilds the few visible entries here, never the page.
class SitePageToc extends StatelessWidget {
  const SitePageToc({
    super.key,
    required this.headings,
    required this.current,
    required this.onSelect,
  });

  final List<SiteHeading> headings;

  /// Index into [headings] of the section being read; -1 before the first.
  final ValueListenable<int> current;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Semantics(
      container: true,
      label: 'On this page',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              'On this page',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          // The list holds a few dozen headings at most, so it can size to
          // them; it scrolls only when they overflow the pane.
          Flexible(
            child: ValueListenableBuilder<int>(
              valueListenable: current,
              builder:
                  (context, active, _) => ListView.builder(
                    primary: false,
                    shrinkWrap: true,
                    physics: const DesktopScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: headings.length,
                    itemBuilder:
                        (context, index) => _TocEntry(
                          key: ValueKey('site_toc_$index'),
                          heading: headings[index],
                          active: index == active,
                          onPress: () => onSelect(index),
                        ),
                  ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _TocEntry extends StatelessWidget {
  const _TocEntry({
    super.key,
    required this.heading,
    required this.active,
    required this.onPress,
  });

  final SiteHeading heading;
  final bool active;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    child: NewsLinkSurface(
      label: heading.text,
      onPress: onPress,
      builder:
          (hovered) => Padding(
            padding: EdgeInsets.fromLTRB(heading.level > 2 ? 22 : 10, 5, 10, 5),
            child: Text(
              heading.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color:
                    active
                        ? context.chessColors.accent
                        : hovered
                        ? context.chessColors.foreground
                        : context.chessColors.secondary,
                fontSize: heading.level > 2 ? 12.5 : 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                height: 1.4,
              ),
            ),
          ),
    ),
  );
}
