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
  const InboxPane({super.key, this.tabId});

  final String? tabId;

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
      data: FThemes.zinc.dark,
      child: ColoredBox(
        color: kBackgroundColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 760;
            final reading = compact && selected != null;
            final inset = PageGrid.inset(constraints.maxWidth);
            // The page's title row on the page grid. Reading on a narrow
            // pane, the way back takes the title's place; on phone widths
            // the shell's bar already names the page.
            final header = Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                phone ? PageGrid.space4 : PageGrid.headerTop,
                inset,
                phone ? PageGrid.space4 : PageGrid.headerBottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  PageTitleRow(
                    title: reading || phone ? null : 'Inbox',
                    leading:
                        reading
                            ? _InboxPill(
                              label: 'Inbox',
                              icon: Icons.arrow_back,
                              onPress:
                                  () =>
                                      ref.read(_selection.notifier).state =
                                          null,
                            )
                            : null,
                    subtitle:
                        state.loading
                            ? 'Loading messages…'
                            : '${state.messages.length} ${state.messages.length == 1 ? 'message' : 'messages'}'
                                '${state.hasUnread ? ' · $unread unread' : ''}',
                    actions: [
                      _InboxPill(
                        label: state.refreshing ? 'Refreshing…' : 'Refresh',
                        icon: Icons.refresh,
                        onPress:
                            state.refreshing
                                ? null
                                : () => unawaited(controller.refresh()),
                      ),
                    ],
                    // One short control never squeezes the title.
                    stackBelow: 0,
                  ),
                  if (errors.isNotEmpty) ...[
                    const SizedBox(height: PageGrid.space3),
                    _InboxNotice(errors.join('\n')),
                  ],
                ],
              ),
            );
            // Messages start on the title's edge; a row's selection fill
            // reaches just past them.
            final listPadding = EdgeInsets.fromLTRB(
              inset - _kInboxRowPadding,
              0,
              compact ? inset - _kInboxRowPadding : PageGrid.space3,
              PageGrid.space6,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Expanded(
                  child:
                      compact
                          ? reading
                              ? _reader(state, message, selected)
                              : _list(state, selected, listPadding)
                          : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width:
                                    inset -
                                    _kInboxRowPadding +
                                    (constraints.maxWidth * .30).clamp(
                                      260.0,
                                      340.0,
                                    ) +
                                    PageGrid.space3,
                                child: _list(state, selected, listPadding),
                              ),
                              const SizedBox(
                                width: 1,
                                child: ColoredBox(color: kDividerColor),
                              ),
                              Expanded(
                                // The reader centres its column inside the
                                // page's width on the widest panes.
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right:
                                        inset -
                                        PageGrid.gutterFor(
                                          constraints.maxWidth,
                                        ),
                                  ),
                                  child: _reader(state, message, selected),
                                ),
                              ),
                            ],
                          ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _reader(InboxState state, InboxMessage? message, String? selected) {
    if (message == null &&
        selected != null &&
        (state.loading || state.refreshing)) {
      return const Center(child: DesktopSpinner());
    }
    if (message == null) {
      return _InboxEmpty(
        title:
            selected != null
                ? 'Message unavailable'
                : state.messages.isEmpty
                ? 'Your Inbox'
                : 'Choose a message',
        message:
            selected != null
                ? 'This message has been taken back or removed.'
                : 'Updates and chess tips from the ChessEver team arrive here.',
      );
    }
    return InboxReader(
      key: ValueKey((state.ownerId, message.id)),
      message: message,
      readError: state.markErrors[message.id],
      onRetryRead:
          () => unawaited(
            ref.read(inboxProvider.notifier).markOpened(message.id),
          ),
    );
  }

  Widget _list(InboxState state, String? selected, EdgeInsets padding) =>
      state.loading
          ? const Center(
            child: SizedBox.square(
              dimension: 18,
              child: DesktopSpinner(strokeWidth: 2, color: kPrimaryColor),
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
              padding: padding,
              itemCount: state.messages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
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
        height: 38,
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
      const Padding(
        padding: EdgeInsets.only(top: 2),
        child: Icon(Icons.error_outline, size: 16, color: kWhiteColor70),
      ),
      const SizedBox(width: PageGrid.space2),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            color: kWhiteColor70,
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
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    label: message.isUnread ? 'Unread message' : 'Read message',
    child: FButton.raw(
      key: ValueKey('inbox-row-${message.id}'),
      style: FButtonStyle.ghost(),
      onPress: onOpen,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(_kInboxRowPadding),
        decoration: BoxDecoration(
          color: selected ? kBlack3Color : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    inboxDate(context, message.publishedAt),
                    style: const TextStyle(
                      color: kWhiteColor70,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                // The slot stays present after acknowledgement so text never shifts.
                SizedBox.square(
                  dimension: 8,
                  child:
                      message.isUnread
                          ? const Center(child: DesktopInboxDot())
                          : null,
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              message.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kWhiteColor,
                fontSize: 14,
                height: 1.4,
                fontWeight:
                    message.isUnread ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    message.previewText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kWhiteColor70,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
                if (editorialImage(message.imageUrl) case final image?) ...[
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: InboxImage(
                      uri: image,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  );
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
            const Icon(Icons.inbox_outlined, size: 32, color: kWhiteColor70),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kWhiteColor,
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
                style: const TextStyle(
                  color: kWhiteColor70,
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
