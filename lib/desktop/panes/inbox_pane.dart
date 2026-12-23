import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/editorial/inbox_message.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_reader.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_image.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_unread_anchor.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

String inboxDate(BuildContext context, DateTime date) => DateFormat.yMMMd(
  Localizations.localeOf(context).toString(),
).format(date.toLocal());

/// Inbox belongs to the desktop workspace. Wide panes keep the list beside
/// the reader; compact panes switch between them without opening a dialog.
class InboxPane extends ConsumerStatefulWidget {
  const InboxPane({super.key, this.tabId, this.embedded = false});

  final String? tabId;

  /// The profile already supplies the title and space above the list.
  final bool embedded;

  @override
  ConsumerState<InboxPane> createState() => _InboxPaneState();
}

class _InboxPaneState extends ConsumerState<InboxPane> {
  StateProvider<(String?, String)?> get _selection =>
      desktopInboxSelectionProvider(widget.tabId ?? 'inbox');
  (String?, String)? get _selected => ref.read(_selection);
  (String?, String, DateTime)? _rendered;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(inboxProvider.notifier).refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inboxProvider);
    final controller = ref.read(inboxProvider.notifier);
    final selection = ref.watch(_selection);
    final pending =
        selection != null && selection.$1 == null && state.ownerId != null;
    final selected =
        pending || selection?.$1 == state.ownerId ? selection?.$2 : null;
    if (pending) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref.read(_selection) == selection &&
            ref.read(inboxProvider).ownerId == state.ownerId) {
          ref.read(_selection.notifier).state = (state.ownerId, selection.$2);
        }
      });
    }
    final message = selected == null ? null : state.message(selected);
    final active =
        widget.tabId == null ||
        ref.watch(desktopTabsProvider.select((tabs) => tabs.activeId)) ==
            widget.tabId;
    if (message != null && active) {
      final edition = (state.ownerId, message.id, message.publishedAt);
      if (_rendered != edition) {
        _rendered = edition;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _selected != (edition.$1, edition.$2)) return;
          if (widget.tabId != null &&
              ref.read(desktopTabsProvider).activeId != widget.tabId) {
            return;
          }
          final current = ref.read(inboxProvider);
          if (current.ownerId == edition.$1 &&
              current.message(edition.$2)?.publishedAt == edition.$3) {
            unawaited(controller.markOpened(edition.$2));
          }
        });
      }
    }

    if (!active) _rendered = null;
    final phone = isCompactWebLayout(context);
    final unread = state.messages.where((m) => m.isUnread).length;
    final errors = [state.syncError, state.cacheError].whereType<String>();
    return FTheme(
      data: context.chessColors.forui,
      child: ColoredBox(
        color: context.chessColors.background,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final split =
                width >= PageGrid.stackTabsBelow &&
                (selected != null || state.messages.isNotEmpty);
            final reading = !split && selected != null;
            final inset = PageGrid.inset(width);
            final top =
                widget.embedded
                    ? 0.0
                    : phone
                    ? PageGrid.space4
                    : PageGrid.titleRowTop;
            // Keep the count, refresh action and notices with the list. Its
            // selection fill extends just beyond the text on both sides.
            final contentWidth = width - 2 * inset;
            final listWidth =
                split ? (contentWidth * .34).clamp(288.0, 424.0) : contentWidth;
            final right = split ? PageGrid.space6 : inset;
            final refresh =
                state.refreshing ? null : () => unawaited(controller.refresh());
            final refreshLabel = state.refreshing ? 'Refreshing…' : 'Refresh';
            // Leave room for the unread count at larger text sizes.
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final compactRefresh = phone || listWidth < 320 * textScale;
            final count = state.messages.length;
            final summary =
                state.loading
                    ? 'Loading messages…'
                    : '$count ${count == 1 ? 'message' : 'messages'}'
                        '${unread > 0 ? ' · $unread unread' : ''}';
            final header = PageTitleRow(
              title: reading || phone || widget.embedded ? null : 'Inbox',
              leading:
                  reading
                      ? _InboxPill(
                        label: widget.embedded ? 'Messages' : 'Inbox',
                        icon: Icons.arrow_back_rounded,
                        onPress:
                            () => ref.read(_selection.notifier).state = null,
                      )
                      : null,
              subtitle: reading ? null : summary,
              actions: [
                if (compactRefresh)
                  Semantics(
                    label: refreshLabel,
                    child: DesktopHeaderIconButton(
                      tooltip: refreshLabel,
                      icon: Icons.refresh_rounded,
                      onPress: refresh,
                    ),
                  )
                else
                  _InboxPill(
                    label: refreshLabel,
                    icon: Icons.refresh_rounded,
                    onPress: refresh,
                  ),
              ],
              stackBelow: 0,
            );
            final column = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    top,
                    right,
                    phone ? PageGrid.space4 : PageGrid.headerBottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (errors.isNotEmpty) ...[
                        const SizedBox(height: PageGrid.space3),
                        _InboxNotice(errors.join('\n')),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child:
                      reading
                          ? _reader(state, message, selected)
                          : _list(
                            state,
                            selected,
                            EdgeInsets.fromLTRB(
                              inset - _kInboxRowPadding,
                              0,
                              right - _kInboxRowPadding,
                              PageGrid.space6,
                            ),
                          ),
                ),
              ],
            );
            if (!split) return column;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: inset + listWidth + right, child: column),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: PageGrid.space2,
                      top: top,
                      right: inset,
                    ),
                    child: _reader(state, message, selected, framed: true),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _reader(
    InboxState state,
    InboxMessage? message,
    String? selected, {
    bool framed = false,
  }) {
    if (message == null &&
        selected != null &&
        (state.loading || state.refreshing)) {
      return const Center(child: DesktopSpinner());
    }
    if (message == null) {
      return _InboxEmpty(
        title: selected != null ? 'Message unavailable' : 'Choose a message',
        message:
            selected != null
                ? 'This message has been taken back or removed.'
                : 'Read tips and updates from the ChessEver team.',
      );
    }
    return InboxReader(
      key: ValueKey((state.ownerId, message.id)),
      message: message,
      framed: framed,
      readError: state.markErrors[message.id],
      onRetryRead:
          () => unawaited(
            ref.read(inboxProvider.notifier).markOpened(message.id),
          ),
    );
  }

  Widget _list(InboxState state, String? selected, EdgeInsets padding) =>
      state.loading
          ? Center(
            child: SizedBox.square(
              dimension: 18,
              child: DesktopSpinner(
                strokeWidth: 2,
                color: context.chessColors.accent,
              ),
            ),
          )
          : state.messages.isEmpty
          ? const _InboxEmpty(
            title: 'No messages yet',
            message:
                'Updates and chess tips from the ChessEver team arrive here.',
          )
          : DesktopScrollHost(
            child: ListView.separated(
              key: PageStorageKey(('inbox-list', widget.tabId, state.ownerId)),
              padding: padding,
              itemCount: state.messages.length,
              separatorBuilder:
                  (_, index) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _kInboxRowPadding,
                      vertical: 2,
                    ),
                    child: SizedBox(
                      height: 1,
                      child:
                          state.messages[index].id == selected ||
                                  state.messages[index + 1].id == selected
                              ? null
                              : ColoredBox(color: context.chessColors.divider),
                    ),
                  ),
              itemBuilder: (context, index) {
                final message = state.messages[index];
                return _InboxRow(
                  message: message,
                  selected: message.id == selected,
                  onOpen:
                      () => setState(() {
                        ref.read(_selection.notifier).state = (
                          state.ownerId,
                          message.id,
                        );
                        _rendered = null;
                      }),
                );
              },
            ),
          );
}

/// A message row's inner padding: its selection fill reaches this far past
/// the text.
const double _kInboxRowPadding = 12;

/// A title-row control: the app's toolbar pill at the segmented tabs'
/// height, pressable with Tab, Enter and Space and by screen readers.
class _InboxPill extends StatelessWidget {
  const _InboxPill({
    required this.label,
    required this.icon,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPress != null,
    label: label,
    onTap: onPress,
    excludeSemantics: true,
    child: DesktopKeyboardAction(
      focusRingRadius: 8,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        label: label,
        icon: icon,
        height: PageGrid.controlHeight,
        onPress: onPress,
      ),
    ),
  );
}

/// A sync or cache problem, inline under the title row: the saved messages
/// below stay usable.
class _InboxNotice extends StatelessWidget {
  const _InboxNotice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: EdgeInsets.only(top: 2),
        child: Icon(
          Icons.error_outline,
          size: 16,
          color: context.chessColors.secondary,
        ),
      ),
      const SizedBox(width: PageGrid.space2),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ),
    ],
  );
}

class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.message,
    required this.selected,
    required this.onOpen,
  });

  final InboxMessage message;
  final bool selected;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    BoxDecoration surface({bool hover = false}) => BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: hover ? .16 : .10)
              : hover
              ? context.chessColors.hover
              : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      border:
          selected
              ? Border.all(
                color: context.chessColors.accent.withValues(alpha: .45),
              )
              : null,
    );

    return Semantics(
      selected: selected,
      label: message.isUnread ? 'Unread message' : 'Read message',
      child: FButton.raw(
        key: ValueKey('inbox-row-${message.id}'),
        style: FButtonStyle.ghost(
          (style) => style.copyWith(
            decoration: FWidgetStateMap({
              WidgetState.hovered | WidgetState.pressed: surface(hover: true),
              WidgetState.any: surface(),
            }),
          ),
        ),
        onPress: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(_kInboxRowPadding),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        height: 1.35,
                        fontWeight:
                            message.isUnread
                                ? FontWeight.w700
                                : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: PageGrid.space1),
                    Text(
                      message.previewText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            inboxDate(context, message.publishedAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:
                                  selected
                                      ? context.chessColors.accent
                                      : context.chessColors.secondary,
                              fontSize: 12,
                              height: 1.25,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        if (message.isUnread) ...[
                          const SizedBox(width: PageGrid.space2),
                          const ExcludeSemantics(child: DesktopInboxDot()),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (editorialImage(message.imageUrl) case final image?) ...[
                const SizedBox(width: PageGrid.space3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: InboxImage(
                    uri: image,
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _InboxEmpty extends StatelessWidget {
  const _InboxEmpty({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: DesktopScrollHost(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.accent.withValues(alpha: .1),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: EdgeInsets.all(PageGrid.space4),
                child: Icon(
                  Icons.mail_outline_rounded,
                  size: 28,
                  color: context.chessColors.accent,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
