import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/state/smart_event_keep.dart';
import 'package:chessever/desktop/state/smart_event_space_pins.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_card_face.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_plate.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// A smart event card's size: one plate tall, and wide enough that a name
/// such as "Classical Games" keeps to one line beside its star.
const double kSmartEventCardWidth = 320;
const double kSmartEventCardHeight = 104;
const double _kPadding = 8;
const double _kPlateHeight = kSmartEventCardHeight - _kPadding * 2;
const double _kPlateWidth = _kPlateHeight * 5 / 4;

/// What [request]'s card shows: its face from today's members, and whether
/// one of them is live. An opening reads no members: its card counts none.
SmartEventCardFace watchSmartEventCardFace(
  WidgetRef ref,
  SmartEventRequest request,
) {
  final members =
      request.eco.isAll
          ? ref
              .watch(smartEventResolvedEventsProvider(request.criteria))
              .valueOrNull
          : null;
  return smartEventCardFace(request, members);
}

/// A smart event (the games of every current event that matches a set of
/// criteria) drawn as an event card: the event card's surface, edge, hover
/// and star, with a plate where an event keeps its cover (a window onto a
/// real board, see [SmartEventPlate]).
///
/// Title and star, then Live while a member event is live (else the
/// criteria in a sentence), then "27 events · Ø 2712" at the foot. The
/// phone's smart event card says the same things in the same order of
/// weight.
///
/// [draft] is the card the applied event filter makes before the reader
/// keeps it: an accent edge and a Hide button ([onDismiss]).
class DesktopSmartEventCard extends ConsumerWidget {
  const DesktopSmartEventCard({
    super.key,
    required this.request,
    required this.onOpen,
    this.draft = false,
    this.onDismiss,
    this.syncFailed = false,
    this.onRetrySync,
    this.width = kSmartEventCardWidth,
  });

  final SmartEventRequest request;
  final ValueChanged<SmartEventRequest> onOpen;
  final bool draft;
  final VoidCallback? onDismiss;

  /// The starred row could not be brought in step with the server.
  final bool syncFailed;
  final VoidCallback? onRetrySync;
  final double width;

  Future<void> _menu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
    SmartEventRequest shown,
  ) async {
    final key = request.criteriaKey;
    final visitor = ref.read(webVisitorProvider);
    final starred =
        !visitor && ref.read(smartEventSavedFavoriteProvider(key)) != null;
    final pinned = !visitor && ref.read(smartEventSpacePinnedProvider(key));
    final action = await showDesktopContextMenu<_CardAction>(
      context: context,
      position: position,
      width: 232,
      entries: [
        const DesktopContextMenuItem(
          value: _CardAction.open,
          icon: Icons.open_in_new_rounded,
          label: 'Open smart event',
        ),
        const DesktopContextMenuDivider(),
        DesktopContextMenuItem(
          value: _CardAction.star,
          icon: starred ? Icons.star_rounded : Icons.star_border_rounded,
          label: starred ? 'Unstar smart event' : 'Star smart event',
        ),
        DesktopContextMenuItem(
          value: _CardAction.space,
          icon:
              pinned
                  ? Icons.bookmark_remove_outlined
                  : Icons.bookmark_add_outlined,
          label: pinned ? 'Remove from My Space' : 'Add to My Space',
        ),
        if (onDismiss != null) ...[
          const DesktopContextMenuDivider(),
          const DesktopContextMenuItem(
            value: _CardAction.hide,
            icon: Icons.close_rounded,
            label: 'Hide this card',
          ),
        ],
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _CardAction.open:
        onOpen(shown);
      case _CardAction.star:
        await toggleSmartEventStar(context: context, request: shown);
      case _CardAction.space:
        await toggleSmartEventSpacePin(context: context, request: shown);
      case _CardAction.hide:
        onDismiss?.call();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final face = watchSmartEventCardFace(ref, request);
    final shown = face.shown;
    final key = request.criteriaKey;
    final visitor = ref.watch(webVisitorProvider);
    final starred =
        !visitor && ref.watch(smartEventSavedFavoriteProvider(key)) != null;
    final busy = ref.watch(smartEventKeepBusyProvider);
    final title = shown.displayName;
    final third = face.summary ?? shown.caption;

    return Semantics(
      container: true,
      button: true,
      label:
          '$title, smart event, ${face.metaLine}'
          '${face.live ? ', live' : ''}',
      child: _CardShell(
        width: width,
        draft: draft,
        onOpen: () => onOpen(shown),
        onMenu: (position) => _menu(context, ref, position, shown),
        child: Padding(
          padding: const EdgeInsets.all(_kPadding),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmartEventPlate(
                width: _kPlateWidth,
                height: _kPlateHeight,
                minElo: shown.minElo,
                formatsAndStates: shown.formatsAndStates,
                events: face.deckEvents ?? face.count,
                opening: face.opening,
                seed: smartDeckSeed([
                  shown.tierLabel,
                  shown.titleSuffix,
                  shown.minElo,
                  ...shown.formatsAndStates.toList()..sort(),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: ExcludeSemantics(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.foreground,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        DesktopStarIconButton(
                          selected: starred,
                          tooltip:
                              starred
                                  ? 'Unstar smart event'
                                  : draft
                                  ? 'Star to keep this smart event'
                                  : 'Star smart event',
                          semanticLabel:
                              '${starred ? 'Unstar' : 'Star'} $title',
                          onPress:
                              busy
                                  ? null
                                  : () => toggleSmartEventStar(
                                    context: context,
                                    request: shown,
                                  ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    ExcludeSemantics(
                      child:
                          face.live
                              ? const _LiveLine()
                              : Text(
                                third,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.subduedText(darkAlpha: 0.62),
                                  fontSize: 12,
                                  height: 1.25,
                                ),
                              ),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 22,
                      child: Row(
                        children: [
                          Expanded(
                            child: ExcludeSemantics(
                              child: Text(
                                face.metaLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (syncFailed && onRetrySync != null)
                            _QuietIconButton(
                              icon: Icons.sync_problem_rounded,
                              tooltip: "Couldn't sync this smart event. Retry.",
                              onTap: onRetrySync!,
                            )
                          else if (onDismiss != null)
                            _QuietIconButton(
                              icon: Icons.close_rounded,
                              tooltip: 'Hide this card',
                              onTap: onDismiss!,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _CardAction { open, star, space, hide }

/// The Smart Event a set of event filters makes, in the filter dialog: its
/// plate, its name and its criteria in a sentence, as the phone's builder
/// previews one. Not a button: Apply puts the card on For You.
class SmartEventFilterPreview extends StatelessWidget {
  const SmartEventFilterPreview({super.key, required this.request});

  final SmartEventRequest request;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final face = smartEventCardFace(request, null);
    return Semantics(
      container: true,
      label: 'Smart Event preview: ${request.displayName}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.hover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              SmartEventPlate(
                width: 80,
                height: 64,
                radius: 5,
                minElo: request.minElo,
                formatsAndStates: request.formatsAndStates,
                opening: face.opening,
                seed: smartDeckSeed([
                  request.tierLabel,
                  request.titleSuffix,
                  request.minElo,
                  ...request.formatsAndStates.toList()..sort(),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'SMART EVENT',
                        style: TextStyle(
                          color: colors.subduedText(darkAlpha: 0.55),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        request.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.foreground,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        smartEventCriteriaSentence(request) ?? request.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.subduedText(darkAlpha: 0.62),
                          fontSize: 12,
                          height: 1.25,
                        ),
                      ),
                    ],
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

/// The event card's Live mark: a dot and the word, in the status green.
class _LiveLine extends StatelessWidget {
  const _LiveLine();

  @override
  Widget build(BuildContext context) {
    final green = context.chessColors.success;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(color: green, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          'Live',
          style: TextStyle(
            color: green,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
      ],
    );
  }
}

/// The card's frame, hover, focus ring, tap and menu: the For You event
/// card's own (panel fill easing to the hover fill, a hairline that
/// brightens, the shell's contact shadow).
class _CardShell extends StatefulWidget {
  const _CardShell({
    required this.width,
    required this.draft,
    required this.onOpen,
    required this.onMenu,
    required this.child,
  });

  final double width;
  final bool draft;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onMenu;
  final Widget child;

  @override
  State<_CardShell> createState() => _CardShellState();
}

class _CardShellState extends State<_CardShell> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final accent = colors.accent;
    final restEdge =
        widget.draft ? accent.withValues(alpha: 0.35) : colors.divider;
    final hoverEdge =
        widget.draft
            ? accent.withValues(alpha: 0.6)
            : colors.foreground.withValues(alpha: 0.12);
    final restFill =
        widget.draft
            ? Color.alphaBlend(accent.withValues(alpha: 0.06), colors.panel)
            : colors.panel;
    final hoverFill =
        widget.draft
            ? Color.alphaBlend(accent.withValues(alpha: 0.10), colors.hover)
            : colors.hover;
    return FocusableActionDetector(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onOpen();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          onSecondaryTapUp: (details) => widget.onMenu(details.globalPosition),
          onLongPressStart: (details) => widget.onMenu(details.globalPosition),
          child: SizedBox(
            width: widget.width,
            height: kSmartEventCardHeight,
            child: MotionCard(
              borderRadius: 10,
              hoverBuilder:
                  (context, hover, child) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.lerp(restFill, hoverFill, hover),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              _focused
                                  ? accent.withValues(alpha: 0.96)
                                  : Color.lerp(restEdge, hoverEdge, hover)!,
                          width: _focused ? 2 : 1,
                        ),
                      ),
                      child: child,
                    ),
                  ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A bare icon in the card's foot (Hide, Retry): quiet until hovered.
class _QuietIconButton extends StatefulWidget {
  const _QuietIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_QuietIconButton> createState() => _QuietIconButtonState();
}

class _QuietIconButtonState extends State<_QuietIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DesktopTooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: SizedBox.square(
                dimension: 22,
                child: Center(
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end: _hovered ? colors.foreground : colors.secondary,
                    ),
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOut,
                    builder:
                        (context, color, _) =>
                            Icon(widget.icon, size: 15, color: color),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
