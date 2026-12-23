import 'dart:math' as math;

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// The one-line bar a [CollapsibleHeader] folds into: what the page is
/// (optional artwork and a title), its tabs, the one or two controls that
/// matter while reading, and a control that brings the full header back.
///
/// Every page uses this, so a folded header reads the same everywhere.
/// The title and [leading] also reveal the header when clicked.
class CollapsedHeaderBar extends StatelessWidget {
  const CollapsedHeaderBar({
    super.key,
    required this.title,
    this.leading,
    this.navigation,
    this.trailing = const [],
    this.searchFocus,
    this.searchTooltip = 'Search',
    this.height = defaultHeight,
    this.horizontalPadding,
    this.titleMaxWidth = 320,
    this.trailingMinWidth = 0,
    this.revealLabel = 'Show full header',
    this.scrollNavigation = true,
    this.color,
  });

  static const double defaultHeight = 56;

  /// The bar's fill, when the page's header has one of its own.
  final Color? color;

  final String title;

  /// Small artwork or an icon before the title.
  final Widget? leading;

  /// The page's tabs, scrolled sideways when the bar is narrow.
  final Widget? navigation;

  /// Controls kept while folded (a picker, a toggle). Keep it to one or two.
  final List<Widget> trailing;

  /// A search field that lives in the full header. Given, the bar shows a
  /// search button that brings the header back with the field focused.
  final FocusNode? searchFocus;
  final String searchTooltip;

  final double height;

  /// The page's side inset; by default the page grid's.
  final double? horizontalPadding;
  final double titleMaxWidth;

  /// Below this bar width [trailing] is left to the full header.
  final double trailingMinWidth;

  /// Tooltip and screen-reader label of the controls that bring the full
  /// header back.
  final String revealLabel;

  /// False lays [navigation] out in the remaining width as is (it brings its
  /// own overflow handling); true scrolls it sideways when it does not fit.
  final bool scrollNavigation;

  @override
  Widget build(BuildContext context) {
    final fold = CollapsingHeaderController.maybeOf(context);
    void reveal() => fold?.reveal();
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    final search = searchFocus;
    // A phone's toolbar already names the page, and its width belongs to
    // the tabs: the identity keeps only its artwork there (nothing, on a
    // page without artwork), so the name is not cut to a few letters and the
    // last tab stays in view. The reveal button still brings the header back.
    final phoneTabs = navigation != null && isCompactWebLayout(context);
    final artworkOnly = phoneTabs && leading != null;
    final phone = isCompactWebLayout(context);
    final side = horizontalPadding ?? (phone ? 24.0 : PageGrid.gutter);
    // The title's button pads it by 4; the title itself sits on the grid.
    final start = phone ? side : math.max(0.0, side - 4);
    return Container(
      height: height,
      padding: EdgeInsets.fromLTRB(start, 0, side, 0),
      decoration: BoxDecoration(
        color: color ?? context.chessColors.background,
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final identity = DesktopTappable(
            key: const ValueKey('collapsed-header-title'),
            onPress: reveal,
            semanticsLabel: revealLabel,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (artworkOnly)
                    leading!
                  else ...[
                    if (leading case final leading?) ...[
                      leading,
                      const SizedBox(width: 10),
                    ],
                    Flexible(child: titleText),
                  ],
                ],
              ),
            ),
          );
          return Row(
            children: [
              if (phoneTabs && leading == null)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child:
                        !scrollNavigation
                            ? navigation!
                            : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: navigation,
                            ),
                  ),
                )
              else if (navigation == null)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: identity,
                  ),
                )
              else ...[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth:
                        bounds.maxWidth >= 900
                            ? titleMaxWidth
                            : bounds.maxWidth * .32,
                  ),
                  child: identity,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child:
                      !scrollNavigation
                          ? navigation!
                          : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: ScrollEdgeArrows(
                              axis: Axis.horizontal,
                              shrinkWrap: true,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: navigation,
                              ),
                            ),
                          ),
                ),
              ],
              if (bounds.maxWidth >= trailingMinWidth)
                for (final control in trailing) ...[
                  const SizedBox(width: 8),
                  control,
                ],
              if (search != null) ...[
                const SizedBox(width: 8),
                DesktopDialogIconButton(
                  key: const ValueKey('collapsed-header-search'),
                  icon: Icons.search,
                  tooltip: searchTooltip,
                  onPress: () => fold?.reveal(focus: search),
                ),
              ],
              const SizedBox(width: 4),
              DesktopDialogIconButton(
                key: const ValueKey('collapsed-header-reveal'),
                icon: Icons.unfold_more_rounded,
                tooltip: revealLabel,
                onPress: reveal,
              ),
            ],
          );
        },
      ),
    );
  }
}
