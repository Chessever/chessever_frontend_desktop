import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/local_game_videos.dart'
    show isLocalGameVideoId;
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/pressable_scale.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

typedef StreamPreviewBuilder =
    Widget? Function(
      BroadcastVideoStream stream,
      ValueChanged<bool> onFrameHover,
    );

/// In-board stream language rail. Visual and grouping contract is the web
/// `VideoStreamToolbar`: an unboxed camera at the far left, circular 34px
/// flags in 38px slots, unboxed count numerals, a full cyan ring on the
/// selected flag, and FIDE commentary / numbered cameras as their own
/// controls. Right-clicking a channel offers a local Pin / Unpin action.
class BroadcastVideoToolbar extends StatefulWidget {
  const BroadcastVideoToolbar({
    super.key,
    required this.streams,
    required this.selectedId,
    required this.visible,
    required this.pins,
    required this.onSelect,
    required this.onToggle,
    required this.onPin,
    this.onAddVideo,
    this.onRemoveLocalVideo,
    this.followedAuthors = const {},
    this.onFollowAuthor,
    this.onMenuVisibilityChanged,
    this.previewBuilder,
    this.openMenusBelow = false,
    this.leadingInset,
    this.groupLikeBoard = false,
  });

  final StreamPreviewBuilder? previewBuilder;

  /// True groups the streams by language as soon as the board page would,
  /// also on a line with room for every one of them.
  final bool groupLikeBoard;

  /// About what the board page's own line holds.
  static const int boardSlots = 8;

  /// Non-null keeps this much room free at the start of the line and stands
  /// the streams at its end.
  final double? leadingInset;

  final List<BroadcastVideoStream> streams;
  final String selectedId;
  final bool visible;
  final List<String> pins;
  final ValueChanged<BroadcastVideoStream> onSelect;
  final VoidCallback onToggle;
  final ValueChanged<String> onPin;

  /// When non-null, places a circular "+" button at the leftmost corner of the
  /// stream circles row so readers can attach a local stream or analysis video.
  final VoidCallback? onAddVideo;

  /// Removes a reader-added local video from this device (right-click menu).
  final ValueChanged<String>? onRemoveLocalVideo;
  final Map<String, bool> followedAuthors;
  final ValueChanged<String>? onFollowAuthor;
  final bool openMenusBelow;

  /// Reports when the first stream menu opens and when the last one closes.
  /// The web player is a DOM iframe, which owns its rectangle even where a
  /// Flutter menu is painted above it; the panel uses this to let the menu
  /// receive clicks instead of the player underneath.
  final ValueChanged<bool>? onMenuVisibilityChanged;

  static const double slot = 38;
  static const double gap = 8;
  static const double button = 34;

  @override
  State<BroadcastVideoToolbar> createState() => _BroadcastVideoToolbarState();
}

class _BroadcastVideoToolbarState extends State<BroadcastVideoToolbar> {
  /// Every child reports each open exactly once and each close exactly once,
  /// so a simple balanced count cannot get stuck on a reordered group list.
  int _openMenus = 0;
  bool _reportedOpen = false;
  final _languageScroll = DesktopScrollController(keepScrollOffset: false);
  bool _channelMenuOpen = false;

  @override
  void didUpdateWidget(covariant BroadcastVideoToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final firstPin = widget.pins.firstOrNull;
    final newPinAdded = firstPin != null && !oldWidget.pins.contains(firstPin);
    final newestLocal =
        widget.streams
            .where((stream) => isLocalGameVideoId(stream.id))
            .firstOrNull
            ?.id;
    final previousNewestLocal =
        oldWidget.streams
            .where((stream) => isLocalGameVideoId(stream.id))
            .firstOrNull
            ?.id;
    final newLocalAdded =
        newestLocal != null && newestLocal != previousNewestLocal;
    if (!newPinAdded && !newLocalAdded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_languageScroll.hasClients) return;
      _languageScroll.jumpTo(_languageScroll.position.minScrollExtent);
    });
  }

  Future<void> _openChannelMenu(
    Offset position,
    BroadcastVideoStream stream,
  ) async {
    if (_channelMenuOpen) return;
    _channelMenuOpen = true;
    _reportMenuVisibility(true);
    try {
      final pinned = widget.pins.contains(stream.id);
      final followed = widget.followedAuthors[stream.id];
      final removable =
          isLocalGameVideoId(stream.id) && widget.onRemoveLocalVideo != null;
      final action = await showDesktopContextMenu<_ChannelMenuAction>(
        context: context,
        position: position,
        width: 170,
        entries: [
          DesktopContextMenuItem(
            value: _ChannelMenuAction.pin,
            icon: pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
            label: pinned ? 'Unpin' : 'Pin',
          ),
          if (followed != null)
            DesktopContextMenuItem(
              value: _ChannelMenuAction.follow,
              icon:
                  followed
                      ? Icons.person_remove_outlined
                      : Icons.person_add_outlined,
              label: followed ? 'Unfollow author' : 'Follow author',
            ),
          if (removable)
            const DesktopContextMenuItem(
              value: _ChannelMenuAction.remove,
              icon: Icons.delete_outline_rounded,
              label: 'Remove',
            ),
        ],
      );
      if (!mounted ||
          action == null ||
          !widget.streams.any((candidate) => candidate.id == stream.id)) {
        return;
      }
      switch (action) {
        case _ChannelMenuAction.pin:
          widget.onPin(stream.id);
        case _ChannelMenuAction.follow:
          widget.onFollowAuthor?.call(stream.id);
        case _ChannelMenuAction.remove:
          widget.onRemoveLocalVideo?.call(stream.id);
      }
    } finally {
      _channelMenuOpen = false;
      if (mounted) _reportMenuVisibility(false);
    }
  }

  List<BroadcastToolbarVideoGroup> _orderGroups(
    List<BroadcastToolbarVideoGroup> groups,
  ) {
    // Reader-added local videos lead immediately beside the "+" circle, newest
    // first (in the order widget.streams supplies them).
    final localOrder = <String, int>{};
    for (var i = 0; i < widget.streams.length; i++) {
      final id = widget.streams[i].id;
      if (isLocalGameVideoId(id)) localOrder[id] = i;
    }
    final localAdded = <BroadcastToolbarVideoGroup>[];
    final rest = <BroadcastToolbarVideoGroup>[];
    for (final group in groups) {
      if (group.streams.length == 1 &&
          localOrder.containsKey(group.streams.first.id)) {
        localAdded.add(group);
      } else {
        rest.add(group);
      }
    }
    localAdded.sort(
      (a, b) => localOrder[a.streams.first.id]!.compareTo(
        localOrder[b.streams.first.id]!,
      ),
    );
    final byId = {
      for (final group in rest)
        if (group.streams.length == 1) group.streams.first.id: group,
    };
    final pinned = <BroadcastToolbarVideoGroup>{
      for (final id in widget.pins)
        if (byId[id] case final BroadcastToolbarVideoGroup group) group,
    };
    final unpinned = rest.where((group) => !pinned.contains(group));
    final analysis = unpinned.where((group) => group.streams.first.isAnalysis);
    final broadcasts = unpinned.where(
      (group) => !group.streams.first.isAnalysis,
    );
    final firstNonLocal =
        widget.streams
            .where((stream) => !isLocalGameVideoId(stream.id))
            .firstOrNull;
    final analysisFirst = firstNonLocal?.isAnalysis == true;
    return [
      ...localAdded,
      ...pinned,
      if (analysisFirst) ...analysis,
      ...broadcasts,
      if (!analysisFirst) ...analysis,
    ];
  }

  void _pageLanguages(int direction) {
    if (!_languageScroll.hasClients) return;
    final position = _languageScroll.position;
    final stride = BroadcastVideoToolbar.slot + BroadcastVideoToolbar.gap;
    final visibleSlots = math.max(
      1,
      (position.viewportDimension / stride).floor(),
    );
    final target =
        (position.pixels + direction * visibleSlots * stride)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _languageScroll.jumpTo(target);
    } else {
      unawaited(
        _languageScroll.animateTo(
          target,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  Widget _overflowControls(double maxScroll) => ListenableBuilder(
    listenable: _languageScroll,
    builder: (context, _) {
      // While the row swaps to its version with arrows, the old and the new
      // list are both attached for a moment.
      final position = _languageScroll.positions.lastOrNull;
      final pixels =
          position != null && position.hasPixels ? position.pixels : 0.0;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StreamPageButton(
            key: const ValueKey('desktop-broadcast-video-previous'),
            icon: Icons.chevron_left_rounded,
            label: 'Previous streams',
            onPress: pixels > 0.5 ? () => _pageLanguages(-1) : null,
          ),
          _StreamPageButton(
            key: const ValueKey('desktop-broadcast-video-next'),
            icon: Icons.chevron_right_rounded,
            label: 'More streams',
            onPress: pixels < maxScroll - 0.5 ? () => _pageLanguages(1) : null,
          ),
        ],
      );
    },
  );

  void _reportMenuVisibility(bool open) {
    _openMenus += open ? 1 : -1;
    if (_openMenus < 0) _openMenus = 0;
    final anyOpen = _openMenus > 0;
    if (anyOpen == _reportedOpen) return;
    _reportedOpen = anyOpen;
    widget.onMenuVisibilityChanged?.call(anyOpen);
  }

  @override
  void dispose() {
    if (_reportedOpen) {
      _reportedOpen = false;
      widget.onMenuVisibilityChanged?.call(false);
    }
    _languageScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasStreams = widget.streams.isNotEmpty;
    final onAddVideo = widget.onAddVideo;
    final leadingInset = widget.leadingInset;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: SizedBox(
        height: BroadcastVideoToolbar.slot + 12,
        child: Padding(
          padding:
              leadingInset == null
                  ? const EdgeInsets.symmetric(horizontal: 8)
                  : EdgeInsets.only(left: leadingInset + 16),
          child: Row(
            mainAxisAlignment:
                leadingInset == null
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
            children: [
              // Web `.ce-video__toolbar > .ce-video__icon-action`: the camera
              // owns a full 38px slot on the flags' rhythm, unboxed, at 28px
              // so it never reads as a second, smaller flag badge.
              if (hasStreams) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _VideoToggleAction(
                    key: const ValueKey<String>(
                      'desktop-broadcast-video-toggle',
                    ),
                    visible: widget.visible,
                    onPress: widget.onToggle,
                  ),
                ),
                const SizedBox(width: BroadcastVideoToolbar.gap),
              ],
              Flexible(
                fit: leadingInset == null ? FlexFit.tight : FlexFit.loose,
                child: ClipRect(
                  key: const ValueKey<String>(
                    'desktop-broadcast-video-languages',
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final capacity =
                          constraints.maxWidth <= 0
                              ? 0
                              : ((constraints.maxWidth +
                                          BroadcastVideoToolbar.gap) /
                                      (BroadcastVideoToolbar.slot +
                                          BroadcastVideoToolbar.gap))
                                  .floor();
                      final addLead = onAddVideo == null ? 0 : 1;
                      final slots = math.max(0, capacity - addLead);
                      final groupCapacity =
                          widget.groupLikeBoard
                              ? math.min(
                                slots,
                                BroadcastVideoToolbar.boardSlots,
                              )
                              : slots;
                      final grouped =
                          hasStreams
                              ? toolbarBroadcastVideoGroups(
                                widget.streams,
                                widget.pins,
                                groupCapacity,
                                selectedId: widget.selectedId,
                              )
                              : const <BroadcastToolbarVideoGroup>[];
                      final groups = _orderGroups(grouped);
                      final totalItems = groups.length + addLead;
                      final flags = DesktopScrollHost(
                        child: SingleChildScrollView(
                          controller: _languageScroll,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.hardEdge,
                          padding: const EdgeInsets.only(right: 6),
                          child: Row(
                            children: [
                              if (onAddVideo != null)
                                _AddVideoButton(
                                  key: const ValueKey<String>(
                                    'desktop-broadcast-video-add',
                                  ),
                                  onPress: onAddVideo,
                                  labelled: !hasStreams,
                                ),
                              for (
                                var index = 0;
                                index < groups.length;
                                index++
                              ) ...[
                                if (index > 0 || onAddVideo != null)
                                  const SizedBox(
                                    width: BroadcastVideoToolbar.gap,
                                  ),
                                _LanguageGroupButton(
                                  key: ValueKey(groups[index].key),
                                  previewBuilder: widget.previewBuilder,
                                  group: groups[index],
                                  selectedId: widget.selectedId,
                                  pinned: widget.pins.contains(
                                    groups[index].streams.first.id,
                                  ),
                                  onSelect: widget.onSelect,
                                  onToggle: widget.onToggle,
                                  onChannelMenu: _openChannelMenu,
                                  onPin: widget.onPin,
                                  followedAuthors: widget.followedAuthors,
                                  onFollowAuthor: widget.onFollowAuthor,
                                  openMenuBelow: widget.openMenusBelow,
                                  onMenuVisibilityChanged:
                                      _reportMenuVisibility,
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                      if (totalItems <= capacity) return flags;
                      final groupWidth =
                          totalItems * BroadcastVideoToolbar.slot +
                          (totalItems - 1) * BroadcastVideoToolbar.gap +
                          6;
                      final arrowWidth = _StreamPageButton.width * 2;
                      return Row(
                        children: [
                          Expanded(child: flags),
                          _overflowControls(
                            groupWidth - constraints.maxWidth + arrowWidth,
                          ),
                        ],
                      );
                    },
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

/// The stream's source on one line. A press lists the event's other sources.
class BroadcastVideoSourceBar extends StatelessWidget {
  const BroadcastVideoSourceBar({
    super.key,
    required this.streams,
    required this.selectedId,
    required this.onSelect,
    required this.onClose,
    required this.onMenuVisibilityChanged,
  });

  /// Marks its buttons with [MetaData]: a finger that rests on one presses it,
  /// and beside them it takes hold of the stream.
  static const button = #broadcastVideoSourceBarButton;

  final List<BroadcastVideoStream> streams;
  final String selectedId;
  final ValueChanged<BroadcastVideoStream> onSelect;
  final VoidCallback onClose;
  final ValueChanged<bool> onMenuVisibilityChanged;

  Future<void> _choose(
    BuildContext context,
    List<BroadcastToolbarVideoGroup> groups,
    BroadcastToolbarVideoGroup? current,
  ) async {
    final box = context.findRenderObject();
    if (box is! RenderBox) return;
    onMenuVisibilityChanged(true);
    try {
      final picked = await showDesktopContextMenu<BroadcastVideoStream>(
        context: context,
        position: box.localToGlobal(Offset(0, box.size.height + 2)),
        entries: [
          // Every channel of the language that plays, then one line for each
          // other language.
          for (final stream in current?.streams ?? const [])
            DesktopContextMenuItem(
              value: stream,
              icon:
                  stream.id == selectedId
                      ? Icons.check_rounded
                      : Icons.play_arrow_rounded,
              label: broadcastToolbarStreamName(stream),
            ),
          if (current != null && groups.length > 1)
            const DesktopContextMenuDivider(),
          for (final group in groups)
            if (group.key != current?.key)
              DesktopContextMenuItem(
                value: group.streams.first,
                icon: Icons.language_rounded,
                label: group.label,
              ),
        ],
      );
      if (picked != null && picked.id != selectedId) onSelect(picked);
    } finally {
      onMenuVisibilityChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final groups = toolbarBroadcastVideoGroups(
      streams,
      const <String>[],
      // No room for single streams: one group for each language.
      0,
      selectedId: selectedId,
    );
    final current =
        groups
            .where((group) => group.streams.any((s) => s.id == selectedId))
            .firstOrNull;
    final stream =
        current?.streams.where((s) => s.id == selectedId).firstOrNull;
    // Beside a long name a finger still finds a free place.
    final touch = !RendererBinding.instance.mouseTracker.mouseIsConnected;
    return MouseRegion(
      // The bar moves the stream (side_stream_pull.dart).
      cursor: SystemMouseCursors.grab,
      child: SizedBox(
        height: 36,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Builder(
                    builder:
                        (context) => MetaData(
                          metaData: button,
                          child: DesktopTappable(
                            semanticsLabel: 'Choose the stream',
                            hoverColor: colors.hover,
                            borderRadius: BorderRadius.circular(6),
                            onPress:
                                () => unawaited(
                                  _choose(context, groups, current),
                                ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 8,
                                children: [
                                  if (current != null)
                                    _StreamMark(group: current),
                                  Flexible(
                                    child: Text(
                                      stream == null
                                          ? 'Stream'
                                          : broadcastToolbarStreamName(stream),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.foreground,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.expand_more_rounded,
                                    size: 18,
                                    color: colors.secondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
              ),
              if (touch) const SizedBox(width: 32),
              MetaData(
                metaData: button,
                child: DesktopHeaderIconButton(
                  icon: Icons.close_rounded,
                  message: 'Close video',
                  unboxed: true,
                  onPress: onClose,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _ChannelMenuAction { pin, follow, remove }

/// Circular "+" button placed at the leftmost corner of the stream circles row,
/// sharing the exact slot size, circle geometry, border and hover ink.
class _AddVideoButton extends StatelessWidget {
  const _AddVideoButton({
    super.key,
    required this.onPress,
    this.labelled = false,
  });

  final VoidCallback onPress;

  /// Alone on the line, with no streams to explain it, the button says what
  /// it adds.
  final bool labelled;

  static const String _label = 'Add stream or analysis video';

  @override
  Widget build(BuildContext context) {
    return DesktopTooltip(
      message: _label,
      child: SizedBox(
        width: labelled ? null : BroadcastVideoToolbar.slot,
        height: BroadcastVideoToolbar.slot,
        child: Center(
          widthFactor: labelled ? 1 : null,
          child: FTheme(
            data: context.chessColors.forui,
            child: FTappable(
              style: _withoutForuiBounce,
              onPress: onPress,
              semanticsLabel: _label,
              builder: (context, states, _) {
                final hovered = states.contains(WidgetState.hovered);
                final focused = states.contains(WidgetState.focused);
                final lit = hovered || focused;
                if (labelled) {
                  final ink =
                      lit
                          ? context.chessColors.foreground
                          : context.chessColors.metadata;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      spacing: 8,
                      children: [
                        Icon(FIcons.video, size: 17, color: ink),
                        Text(
                          'Add video',
                          style: TextStyle(
                            color: ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return _PressScale(
                  child: SizedBox(
                    width: BroadcastVideoToolbar.button,
                    height: BroadcastVideoToolbar.button,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            lit
                                ? context.chessColors.accent.withValues(
                                  alpha: 0.12,
                                )
                                : null,
                        border: Border.all(
                          color:
                              lit
                                  ? context.chessColors.accent
                                  : context.chessColors.divider,
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color:
                              lit
                                  ? context.chessColors.accent
                                  : context.chessColors.secondary,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _StreamPageButton extends StatelessWidget {
  const _StreamPageButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPress,
  });

  static const width = 24.0;
  final IconData icon;
  final String label;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => DesktopTooltip(
    message: label,
    child: FTheme(
      data: context.chessColors.forui,
      child: FTappable(
        style: _withoutForuiBounce,
        onPress: onPress,
        semanticsLabel: label,
        builder:
            (context, states, _) => SizedBox(
              width: width,
              height: BroadcastVideoToolbar.slot,
              child: Icon(
                icon,
                size: 20,
                color:
                    onPress == null
                        ? context.chessColors.secondary.withValues(alpha: 0.22)
                        : (states.contains(WidgetState.hovered) ||
                            states.contains(WidgetState.focused))
                        ? context.chessColors.accent
                        : context.chessColors.secondary,
              ),
            ),
      ),
    ),
  );
}

class _VideoToggleAction extends StatelessWidget {
  const _VideoToggleAction({
    super.key,
    required this.visible,
    required this.onPress,
  });

  final bool visible;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final label = visible ? 'Hide video' : 'Show video';
    return DesktopTooltip(
      message: label,
      child: FTheme(
        data: context.chessColors.forui,
        child: FTappable(
          style: _withoutForuiBounce,
          onPress: onPress,
          semanticsLabel: label,
          builder: (context, states, _) {
            final hovered = states.contains(WidgetState.hovered);
            final focused = states.contains(WidgetState.focused);
            // Web `.ce-video__icon-action`: unboxed, 28px ink that turns
            // primary on hover/focus and stays primary while the video shows.
            final foreground =
                visible || hovered || focused
                    ? context.chessColors.accent
                    : context.chessColors.secondary;
            return _PressScale(
              child: SizedBox(
                width: BroadcastVideoToolbar.slot,
                height: BroadcastVideoToolbar.slot,
                child: Center(
                  child: Icon(
                    visible
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                    size: 28,
                    color: foreground,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

typedef _OpenChannelMenu = void Function(Offset, BroadcastVideoStream);

/// The poster and its trigger form one hover region, including the small
/// gap between them. Only entering the poster mounts a player.
class _StreamHover extends StatefulWidget {
  const _StreamHover({
    super.key,
    required this.stream,
    required this.label,
    required this.player,
    required this.onSelect,
    required this.anchor,
    required this.child,
    this.onVisibility,
    this.onCardHover,
  });

  final BroadcastVideoStream stream;
  final String label;
  final StreamPreviewBuilder? player;
  final ValueChanged<BroadcastVideoStream> onSelect;
  final Alignment anchor;
  final Widget child;
  final ValueChanged<bool>? onVisibility;
  final ValueChanged<bool>? onCardHover;

  @override
  State<_StreamHover> createState() => _StreamHoverState();
}

class _StreamHoverState extends State<_StreamHover> {
  final _portal = OverlayPortalController();
  Timer? _timer;
  bool _onCard = false;
  bool _inFrame = false;

  void _enter() {
    _timer?.cancel();
    if (_onCard) {
      _inFrame = false;
      widget.onCardHover?.call(false);
      setState(() => _onCard = false);
    }
    if (_portal.isShowing) return;
    _timer = Timer(const Duration(milliseconds: 300), () {
      _portal.show();
      widget.onVisibility?.call(true);
    });
  }

  void _leave() {
    _timer?.cancel();
    if (!_portal.isShowing || _inFrame) return;
    _timer = Timer(const Duration(milliseconds: 180), _hide);
  }

  void _hide() {
    _timer?.cancel();
    if (!_portal.isShowing) return;
    _portal.hide();
    if (_onCard) widget.onCardHover?.call(false);
    _onCard = _inFrame = false;
    widget.onVisibility?.call(false);
  }

  void _enterCard() {
    _timer?.cancel();
    if (_onCard || !_portal.isShowing) return;
    widget.onCardHover?.call(true);
    setState(() => _onCard = true);
  }

  // The browser hands the pointer to the iframe while over its controls.
  void _frameHover(bool inside) {
    if (!mounted || !_portal.isShowing || !_onCard) return;
    _inFrame = inside;
    inside ? _enterCard() : _leave();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_onCard) widget.onCardHover?.call(false);
    if (_portal.isShowing) widget.onVisibility?.call(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stream = widget.stream;
    final width = math.max(356.0, stream.provider.minWidth);
    final height = math.max(width * 9 / 16, stream.provider.minHeight);
    final screen = MediaQuery.sizeOf(context);
    final fits = screen.width >= width + 24 && screen.height >= height + 110;
    return FPortal(
      controller: _portal,
      childAnchor: widget.anchor,
      portalAnchor: -widget.anchor,
      // Near a corner, flipping both axes can put the preview back on
      // top of its own trigger. Choose the side and clamp independently.
      shift: (view, child, card) {
        final origin = child.offset;
        final size = card.size;
        final roomLeft = origin.dx;
        final roomRight = view.width - origin.dx - child.size.width;
        final roomBelow = view.height - origin.dy - child.size.height;
        final beside =
            widget.anchor == Alignment.centerLeft &&
            math.max(roomLeft, roomRight) >= size.width + 4;
        final left = roomLeft >= size.width + 4 || roomLeft >= roomRight;
        final below =
            widget.anchor == Alignment.bottomCenter
                ? roomBelow >= size.height + 4 || roomBelow >= origin.dy
                : origin.dy < size.height + 4 && roomBelow > origin.dy;
        final x =
            beside
                ? (left ? -size.width - 4 : child.size.width + 4)
                : (child.size.width - size.width) / 2;
        final y =
            beside
                ? (child.size.height - size.height) / 2
                : (below ? child.size.height + 4 : -size.height - 4);
        return Offset(
          (origin.dx + x)
                  .clamp(0.0, math.max(0.0, view.width - size.width))
                  .toDouble() -
              origin.dx,
          (origin.dy + y)
                  .clamp(0.0, math.max(0.0, view.height - size.height))
                  .toDouble() -
              origin.dy,
        );
      },
      portalBuilder:
          (context, _) => MouseRegion(
            onEnter: (_) => _enterCard(),
            onHover: (_) => _enterCard(),
            onExit: (_) => _leave(),
            child: Container(
              key: ValueKey('preview-${stream.id}'),
              width: (fits ? width : 240) + 18,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                border: Border.all(color: context.chessColors.divider),
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(color: Color(0x50000000), blurRadius: 16),
                ],
              ),
              child: DefaultTextStyle(
                style: TextStyle(
                  fontSize: 13,
                  color: context.chessColors.foreground,
                ),
                child: _StreamPreview(
                  stream: stream,
                  label: widget.label,
                  height: fits ? height : 135,
                  onWatch: () {
                    _hide();
                    widget.onSelect(stream);
                  },
                  player:
                      _onCard && fits
                          ? widget.player?.call(stream, _frameHover)
                          : null,
                ),
              ),
            ),
          ),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) {
          if (!focused) {
            _leave();
          } else if (FocusManager.instance.highlightMode ==
              FocusHighlightMode.traditional) {
            _enter();
          }
        },
        onKeyEvent: (_, event) {
          if (event.logicalKey != LogicalKeyboardKey.escape ||
              !_portal.isShowing) {
            return KeyEventResult.ignored;
          }
          _hide();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          hitTestBehavior: HitTestBehavior.opaque,
          onEnter: (_) => _enter(),
          onExit: (_) => _leave(),
          child: Listener(onPointerDown: (_) => _hide(), child: widget.child),
        ),
      ),
    );
  }
}

class _StreamPreview extends StatelessWidget {
  const _StreamPreview({
    required this.stream,
    required this.label,
    required this.height,
    required this.onWatch,
    required this.player,
  });
  final double height;
  final Widget? player;
  final VoidCallback onWatch;

  final BroadcastVideoStream stream;
  final String label;

  static const _placeholder = Center(
    child: Icon(Icons.play_circle_outline, size: 42, color: Colors.white70),
  );

  String? get _poster {
    final thumbnail = Uri.tryParse(
      stream.publication?.thumbnailUrl?.trim() ?? '',
    );
    if (thumbnail != null &&
        thumbnail.scheme == 'https' &&
        thumbnail.host.isNotEmpty) {
      return thumbnail.toString();
    }
    final id = Uri.encodeComponent(stream.sourceId);
    return switch (stream.provider) {
      BroadcastVideoProvider.youtube =>
        'https://i.ytimg.com/vi/$id/mqdefault.jpg',
      BroadcastVideoProvider.twitch =>
        'https://static-cdn.jtvnw.net/previews-ttv/live_user_${id.toLowerCase()}-320x180.jpg',
      BroadcastVideoProvider.kick => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final poster = _poster;
    final title = stream.publication?.title?.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: height,
          child:
              player ??
              ColoredBox(
                color: Colors.black,
                child:
                    poster == null
                        ? _placeholder
                        : Image.network(
                          poster,
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                          webHtmlElementStrategy:
                              WebHtmlElementStrategy.fallback,
                          errorBuilder: (_, _, _) => _placeholder,
                        ),
              ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (title != null && title.isNotEmpty && title != label)
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: DesktopTappable(
                  key: ValueKey('watch-preview-${stream.id}'),
                  onPress: onWatch,
                  borderRadius: BorderRadius.circular(6),
                  hoverColor: context.chessColors.accent.withValues(
                    alpha: 0.14,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: context.chessColors.accent,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Watch this',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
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

class _LanguageGroupButton extends StatefulWidget {
  const _LanguageGroupButton({
    super.key,
    required this.group,
    required this.selectedId,
    required this.pinned,
    required this.onSelect,
    required this.onToggle,
    required this.onChannelMenu,
    required this.onPin,
    required this.followedAuthors,
    required this.onFollowAuthor,
    required this.previewBuilder,
    required this.openMenuBelow,
    this.onMenuVisibilityChanged,
  });

  final BroadcastToolbarVideoGroup group;
  final String selectedId;
  final bool pinned;
  final ValueChanged<BroadcastVideoStream> onSelect;

  /// Hide/show the player. A tap on the already-selected flag routes here,
  /// so the highlighted circle closes the video it opened.
  final VoidCallback onToggle;
  final _OpenChannelMenu onChannelMenu;
  final ValueChanged<String> onPin;
  final Map<String, bool> followedAuthors;
  final ValueChanged<String>? onFollowAuthor;
  final StreamPreviewBuilder? previewBuilder;
  final bool openMenuBelow;
  final ValueChanged<bool>? onMenuVisibilityChanged;

  @override
  State<_LanguageGroupButton> createState() => _LanguageGroupButtonState();
}

class _LanguageGroupButtonState extends State<_LanguageGroupButton>
    with SingleTickerProviderStateMixin {
  static const Duration _closeGrace = Duration(milliseconds: 220);

  late final FPopoverController _menuController = FPopoverController(
    vsync: this,
  );
  Timer? _closeTimer;
  bool _menuReportedOpen = false;
  bool _overPreview = false;
  bool _overMenu = false;

  bool get _isCameraGroup =>
      widget.group.kind == BroadcastToolbarVideoKind.cameras;

  bool get _multiple => _isCameraGroup || widget.group.streams.length > 1;

  @override
  void initState() {
    super.initState();
    _menuController.addListener(_syncMenuVisibility);
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _menuController.removeListener(_syncMenuVisibility);
    _reportMenuOpen(false);
    _menuController.dispose();
    super.dispose();
  }

  /// The popover can also close itself (tap outside, another menu opening):
  /// the listener keeps the toolbar's report in step with the real state.
  void _syncMenuVisibility() {
    final status = _menuController.status;
    _reportMenuOpen(
      status == AnimationStatus.forward || status == AnimationStatus.completed,
    );
  }

  void _reportMenuOpen(bool open) {
    if (_menuReportedOpen == open) return;
    if (!open) _overMenu = _overPreview = false;
    _menuReportedOpen = open;
    widget.onMenuVisibilityChanged?.call(open);
  }

  void _cancelClose() {
    _closeTimer?.cancel();
    _closeTimer = null;
  }

  void _openMenu() {
    if (!_multiple) return;
    _cancelClose();
    final status = _menuController.status;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.forward) {
      return;
    }
    // The overlay is on screen from the first frame of the entrance; report
    // it before the animation ends so clicks over the player already reach
    // the menu.
    _reportMenuOpen(true);
    unawaited(_menuController.show());
  }

  void _closeMenu() {
    _cancelClose();
    // Single-stream flags render no FPopover, so the controller is never
    // attached to an overlay and `hide()` would assert.
    if (!_multiple) return;
    unawaited(_menuController.hide());
  }

  void _toggleMenu() {
    _cancelClose();
    final status = _menuController.status;
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.reverse) {
      _reportMenuOpen(true);
    }
    unawaited(_menuController.toggle());
  }

  void _closeMenuSoon() {
    if (!_multiple) return;
    _cancelClose();
    _closeTimer = Timer(_closeGrace, () {
      _closeTimer = null;
      if (mounted) unawaited(_menuController.hide());
    });
  }

  void _onTrigger() {
    if (_isCameraGroup) {
      _openMenu();
      return;
    }
    _closeMenu();
    final selected = widget.group.streams.any(
      (stream) => stream.id == widget.selectedId,
    );
    if (selected) {
      widget.onToggle();
      return;
    }
    widget.onSelect(widget.group.streams.first);
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final selected = group.streams.any(
      (stream) => stream.id == widget.selectedId,
    );
    final cameraLabel =
        group.cameraNumber == null ? null : 'Camera ${group.cameraNumber}';
    final firstName = broadcastToolbarStreamName(group.streams.first);
    final singleTooltip =
        group.label == firstName
            ? '$firstName · ${group.streams.first.provider.displayName}'
            : '${group.label} · $firstName';
    final tooltip =
        _isCameraGroup
            ? 'Choose among ${group.streams.length} cameras'
            : cameraLabel ??
                (_multiple
                    ? '${group.label} · ${group.streams.length} streams'
                    : singleTooltip);
    final mark = SizedBox(
      width: BroadcastVideoToolbar.slot,
      height: BroadcastVideoToolbar.slot,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Align(
            child: _StreamMarkButton(
              key: ValueKey<String>(
                'desktop-broadcast-video-language-${group.key}',
              ),
              group: group,
              selected: selected,
              pinned: widget.pinned,
              semanticsLabel: tooltip,
              onPress: _onTrigger,
            ),
          ),
          if (_multiple)
            Positioned(
              top: -2,
              right: -3,
              child: _StreamCountBadge(
                count: group.streams.length,
                semanticsLabel:
                    _isCameraGroup
                        ? 'Choose among ${group.streams.length} cameras'
                        : 'Choose among ${group.streams.length} ${group.label} streams',
                onPress: _toggleMenu,
              ),
            ),
        ],
      ),
    );
    final trigger = MouseRegion(
      onEnter: (_) => _openMenu(),
      onExit: (_) => _closeMenuSoon(),
      child: GestureDetector(
        onSecondaryTapUp: (details) {
          final stream = group.streams.firstWhere(
            (stream) => stream.id == widget.selectedId,
            orElse: () => group.streams.first,
          );
          widget.onChannelMenu(details.globalPosition, stream);
          _closeMenu();
        },
        child:
            _multiple
                ? mark
                : _StreamHover(
                  key: ValueKey(group.streams.first.id),
                  stream: group.streams.first,
                  label: tooltip,
                  player: widget.previewBuilder,
                  onSelect: widget.onSelect,
                  onVisibility: widget.onMenuVisibilityChanged,
                  anchor:
                      widget.openMenuBelow
                          ? Alignment.bottomCenter
                          : Alignment.topCenter,
                  child: mark,
                ),
      ),
    );
    if (!_multiple) return trigger;
    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _menuController,
        popoverAnchor:
            widget.openMenuBelow ? Alignment.topLeft : Alignment.bottomLeft,
        childAnchor:
            widget.openMenuBelow ? Alignment.bottomLeft : Alignment.topLeft,
        spacing: const FPortalSpacing(6),
        popoverBuilder:
            (context, _) => MouseRegion(
              onEnter: (_) {
                _overMenu = true;
                _cancelClose();
              },
              onExit: (_) {
                _overMenu = false;
                if (!_overPreview) _closeMenuSoon();
              },
              child: _GroupStreamMenu(
                previewBuilder: widget.previewBuilder,
                onCardHover: (inside) {
                  if (!mounted || !_menuReportedOpen) return;
                  _overPreview = inside;
                  if (inside) {
                    _cancelClose();
                  } else if (!_overMenu) {
                    _closeMenuSoon();
                  }
                },
                group: group,
                selectedId: widget.selectedId,
                onSelect: (stream) {
                  _closeMenu();
                  widget.onSelect(stream);
                },
                onPin: (id) {
                  _closeMenu();
                  widget.onPin(id);
                },
                followedAuthors: widget.followedAuthors,
                onFollowAuthor:
                    widget.onFollowAuthor == null
                        ? null
                        : (id) {
                          _closeMenu();
                          widget.onFollowAuthor?.call(id);
                        },
              ),
            ),
        child: trigger,
      ),
    );
  }
}

class _StreamMarkButton extends StatelessWidget {
  const _StreamMarkButton({
    super.key,
    required this.group,
    required this.selected,
    required this.pinned,
    required this.onPress,
    required this.semanticsLabel,
  });

  final BroadcastToolbarVideoGroup group;
  final bool selected;
  final bool pinned;
  final VoidCallback onPress;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: FTappable(
        style: _withoutForuiBounce,
        onPress: onPress,
        semanticsLabel: semanticsLabel,
        builder: (context, states, child) {
          final hovered = states.contains(WidgetState.hovered);
          final focused = states.contains(WidgetState.focused);
          final lit = selected || focused || hovered;
          final rim =
              lit ? context.chessColors.accent : context.chessColors.divider;
          // Web unboxed flag: one full cyan ring for the selected stream, no
          // fill and no second inset ring, so the flag itself stays legible.
          final circle = SizedBox(
            width: BroadcastVideoToolbar.button,
            height: BroadcastVideoToolbar.button,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: pinned ? null : Border.all(color: rim),
              ),
              child: Center(child: _StreamMark(group: group, highlighted: lit)),
            ),
          );
          if (!pinned) return _PressScale(child: circle);
          return _PressScale(
            child: CustomPaint(
              painter: _DashedCirclePainter(color: rim, strokeWidth: 1),
              child: circle,
            ),
          );
        },
      ),
    );
  }
}

class _StreamMark extends StatelessWidget {
  const _StreamMark({required this.group, this.highlighted = false});

  final BroadcastToolbarVideoGroup group;

  /// Web `.ce-video__language:hover { color: var(--primary-ink) }`: only the
  /// glyph marks (camera, cameras, globe) shift ink; flag artwork does not.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    switch (group.kind) {
      case BroadcastToolbarVideoKind.fide:
        return ClipOval(
          child: ColoredBox(
            color: const Color(0xFF1C2B5E),
            child: Image.asset(
              PngAsset.fideFlag,
              width: 22,
              height: 22,
              fit: BoxFit.contain,
            ),
          ),
        );
      case BroadcastToolbarVideoKind.camera:
        return _CameraMark(number: group.cameraNumber);
      case BroadcastToolbarVideoKind.cameras:
        return Icon(
          Icons.videocam_rounded,
          size: 22,
          color:
              highlighted
                  ? context.chessColors.accent
                  : context.chessColors.secondary,
        );
      case BroadcastToolbarVideoKind.language:
        final code = group.countryCode;
        if (code == null) {
          // Web uses a globe for a stream whose language is unspecified,
          // instead of a camera that would read as a second camera group.
          return Icon(
            Icons.public_rounded,
            size: 22,
            color:
                highlighted
                    ? context.chessColors.accent
                    : context.chessColors.secondary,
          );
        }
        return _CircularLanguageFlag(countryCode: code);
    }
  }
}

/// Web `.ce-video__flag`: a 22px circle that cover-crops a rectangular flag.
///
/// `CountryFlag` circle assets are square SVGs with the flag letterboxed
/// inside, so `shape: Circle()` still reads as a rectangle in a ring. Crop
/// the 3:2 artwork instead, matching `background-size: cover`.
class _CircularLanguageFlag extends StatelessWidget {
  const _CircularLanguageFlag({required this.countryCode});

  final String countryCode;

  static const double size = 22;
  static const double flagWidth = 33;
  static const double flagHeight = 22;

  @override
  Widget build(BuildContext context) {
    final artwork = _rectangularFlagArtwork(countryCode);
    if (artwork == null) {
      return Icon(
        Icons.public_rounded,
        size: 22,
        color: context.chessColors.secondary,
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipOval(child: FittedBox(fit: BoxFit.cover, child: artwork)),
          const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.fromBorderSide(
                BorderSide(color: Color(0x26FFFFFF)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget? _rectangularFlagArtwork(String raw) {
  final code = raw.trim();
  if (code.isEmpty) return null;
  final upper = code.toUpperCase();
  const special = <String>{'ENG', 'SCO', 'WLS', 'WAL'};
  if (special.contains(upper) || CountryUtils.isWithoutCountry(upper)) {
    return FederationFlag(
      federation: upper == 'WAL' ? 'WLS' : upper,
      width: _CircularLanguageFlag.flagWidth,
      height: _CircularLanguageFlag.flagHeight,
      borderRadius: BorderRadius.zero,
    );
  }
  final iso2 = switch (upper.length) {
    2 => upper,
    3 => CountryUtils.toIso2Code(upper),
    _ => CountryUtils.countryNameToIso2(code),
  };
  if (iso2.length != 2 || !RasterCountryFlag.exists(iso2)) return null;
  return RasterCountryFlag(
    iso2,
    width: _CircularLanguageFlag.flagWidth,
    height: _CircularLanguageFlag.flagHeight,
  );
}

class _CameraMark extends StatelessWidget {
  const _CameraMark({this.number});

  final int? number;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.videocam_rounded,
          size: 16,
          color: context.chessColors.secondary,
        ),
        if (number != null)
          Text(
            '$number',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              height: 1,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              color: context.chessColors.foreground,
            ),
          ),
      ],
    );
  }
}

class _StreamCountBadge extends StatelessWidget {
  const _StreamCountBadge({
    required this.count,
    required this.onPress,
    required this.semanticsLabel,
  });

  final int count;
  final VoidCallback onPress;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: FTappable(
        style: _withoutForuiBounce,
        onPress: onPress,
        semanticsLabel: semanticsLabel,
        builder: (context, states, _) {
          final focused = states.contains(WidgetState.focused);
          // Web unboxed count: the pill's edge and fill are gone, so the
          // numeral alone marks the group. Focus still draws a cyan ring.
          return _PressScale(
            child: Container(
              constraints: const BoxConstraints(minWidth: 20),
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              foregroundDecoration:
                  focused
                      ? BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: context.chessColors.accent,
                          width: 2,
                        ),
                      )
                      : null,
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: context.chessColors.accent,
                  height: 1,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GroupStreamMenu extends StatefulWidget {
  const _GroupStreamMenu({
    required this.previewBuilder,
    required this.onCardHover,
    required this.group,
    required this.selectedId,
    required this.onSelect,
    required this.onPin,
    required this.followedAuthors,
    required this.onFollowAuthor,
  });

  final StreamPreviewBuilder? previewBuilder;
  final ValueChanged<bool> onCardHover;
  final BroadcastToolbarVideoGroup group;
  final String selectedId;
  final ValueChanged<BroadcastVideoStream> onSelect;
  final ValueChanged<String> onPin;
  final Map<String, bool> followedAuthors;
  final ValueChanged<String>? onFollowAuthor;

  @override
  State<_GroupStreamMenu> createState() => _GroupStreamMenuState();
}

class _GroupStreamMenuState extends State<_GroupStreamMenu> {
  String? _actionStream;

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final heading =
        group.kind == BroadcastToolbarVideoKind.cameras
            ? 'Cameras'
            : group.label;
    return _MenuSurface(
      width: 260,
      children: [
        _MenuHeader(label: '$heading · ${group.streams.length}'),
        for (final stream in group.streams) _row(stream),
      ],
    );
  }

  Widget _row(BroadcastVideoStream stream) {
    final name = broadcastToolbarStreamName(stream);
    final showActions = _actionStream == stream.id;
    final followed = widget.followedAuthors[stream.id];
    // A pinned stream leaves this list and is unpinned from its own flag.
    // Keep secondary-click actions inside the same popover above the player.
    return _StreamHover(
      key: ValueKey(stream.id),
      stream: stream,
      label: name,
      player: widget.previewBuilder,
      onSelect: widget.onSelect,
      anchor: Alignment.centerLeft,
      onCardHover: widget.onCardHover,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapUp: (_) => setState(() => _actionStream = stream.id),
        child: _MenuRow(
          label: name,
          selected: stream.id == widget.selectedId,
          onTap: () => widget.onSelect(stream),
          actions: [
            if (showActions &&
                followed != null &&
                widget.onFollowAuthor != null)
              _GroupStreamAction(
                label: followed ? 'Unfollow author' : 'Follow author',
                onPress: () => widget.onFollowAuthor!(stream.id),
                child: Icon(
                  followed
                      ? Icons.person_remove_outlined
                      : Icons.person_add_outlined,
                  size: 15,
                ),
              ),
            _GroupStreamAction(
              label: 'Pin $name',
              onPress: () => widget.onPin(stream.id),
              child:
                  showActions
                      ? Text(
                        'Pin',
                        style: TextStyle(
                          fontSize: 14,
                          color: context.chessColors.accent,
                        ),
                      )
                      : Icon(
                        Icons.push_pin_outlined,
                        size: 14,
                        color: context.chessColors.muted,
                      ),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _GroupStreamAction extends StatelessWidget {
  const _GroupStreamAction({
    required this.label,
    required this.onPress,
    required this.child,
  });

  final String label;
  final VoidCallback onPress;
  final Widget child;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: DesktopTooltip(
      message: label,
      child: FTappable(
        style: _withoutForuiBounce,
        onPress: onPress,
        semanticsLabel: label,
        builder:
            (context, states, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color:
                    states.contains(WidgetState.hovered) ||
                            states.contains(WidgetState.focused)
                        ? context.chessColors.accent.withValues(alpha: 0.12)
                        : Colors.transparent,
              ),
              child: Center(child: child),
            ),
      ),
    ),
  );
}

class _MenuSurface extends StatelessWidget {
  const _MenuSurface({required this.width, required this.children});

  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      constraints: const BoxConstraints(maxHeight: 320),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.chessColors.divider),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: context.chessColors.muted,
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.actions,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: FTappable(
        style: _withoutForuiBounce,
        onPress: onTap,
        semanticsLabel: label,
        builder: (context, states, _) {
          final hovered = states.contains(WidgetState.hovered);
          final focused = states.contains(WidgetState.focused);
          return _PressScale(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.only(left: 10),
              color:
                  selected || hovered || focused
                      ? context.chessColors.accent.withValues(alpha: 0.12)
                      : Colors.transparent,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color:
                            selected
                                ? context.chessColors.accent
                                : context.chessColors.foreground,
                      ),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth;
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: radius,
    );
    const dash = 0.28;
    const gap = 0.18;
    var angle = 0.0;
    while (angle < math.pi * 2) {
      canvas.drawArc(rect, angle, dash, false, paint);
      angle += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}

/// forui's stock tappable bounce is an unfiltered 0.97 [ScaleTransition]:
/// Impeller re-shapes the flag, icon and label glyphs at each fractional
/// scale, so a press shudders. [_PressScale] replaces it.
FTappableStyle _withoutForuiBounce(FTappableStyle style) =>
    style.copyWith(motion: (_) => FTappableMotion.none);

/// The same 0.97 press as forui's bounce, but through [PressableScale]'s
/// spring and filtered raster scale, so it eases smoothly. No hover scale:
/// the toolbar's hover is the rim / ink colour change alone.
class _PressScale extends StatelessWidget {
  const _PressScale({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      PressableScale(hoveredScale: 1, child: child);
}
