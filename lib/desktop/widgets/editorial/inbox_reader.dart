import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:intl/intl.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/editorial/editorial_links.dart';
import 'package:chessever/desktop/services/editorial/inbox_message.dart';
import 'package:chessever/desktop/widgets/editorial/inbox_image.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

/// The same plain-text / Markdown, image and action contract as mobile,
/// typeset at reading width with the desktop toolbar's existing controls.
class InboxReader extends ConsumerWidget {
  const InboxReader({
    super.key,
    required this.message,
    this.readError,
    this.framed = false,
    required this.onRetryRead,
  });
  final InboxMessage message;
  final String? readError;

  /// In a split pane, the message has its own surface beside the list.
  final bool framed;
  final VoidCallback onRetryRead;

  static TextStyle _bodyStyle(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 16,
    height: 1.6,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Uri uri) =>
        unawaited(ref.read(desktopEditorialLinkOpenerProvider)(context, uri));
    Widget image(Uri uri) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: InboxImage(uri: uri),
    );

    final action = editorialLink(message.actionUrl);
    Widget letter({required bool narrow}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Sender(date: message.publishedAt),
        const SizedBox(height: PageGrid.space4),
        SizedBox(
          height: 1,
          child: ColoredBox(color: context.chessColors.divider),
        ),
        const SizedBox(height: PageGrid.space6),
        Semantics(
          header: true,
          child: Text(
            message.title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: narrow ? 21 : 24,
              letterSpacing: -.3,
              height: 1.28,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: PageGrid.space4),
        if (editorialImage(message.imageUrl) case final uri?) ...[
          image(uri),
          const SizedBox(height: 24),
        ],
        if (message.isMarkdown)
          MarkdownBody(
            key: const ValueKey('inbox-full-text'),
            data: message.body,
            softLineBreak: true,
            styleSheet: _markdownStyle(context),
            imageBuilder: (uri, title, alt) {
              final allowed = editorialImage(uri.toString());
              return allowed == null ? const SizedBox.shrink() : image(allowed);
            },
            onTapLink: (_, href, _) {
              final uri = editorialLink(href);
              if (uri != null) open(uri);
            },
          )
        else
          Text(
            message.body,
            key: const ValueKey('inbox-full-text'),
            style: _bodyStyle(context),
          ),
        if (message.actionLabel case final label? when action != null)
          Padding(
            padding: const EdgeInsets.only(top: PageGrid.space6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: IntrinsicWidth(
                child: DesktopDialogButton(
                  key: const ValueKey('inbox-action'),
                  fillWidth: true,
                  tooltip: label,
                  label: label,
                  icon: Icons.north_east_rounded,
                  tone: DesktopDialogButtonTone.primary,
                  onPress: () => open(action),
                ),
              ),
            ),
          ),
        if (readError != null)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  readError!,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 8),
                DesktopDialogButton(
                  label: 'Retry read',
                  icon: Icons.refresh,
                  onPress: onRetryRead,
                ),
              ],
            ),
          ),
      ],
    );

    return SelectionArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < PageGrid.compactBelow;
          final inset =
              framed
                  ? narrow
                      ? PageGrid.space5
                      : PageGrid.space8
                  : PageGrid.gutterFor(constraints.maxWidth);
          return DesktopScrollHost(
            child: SingleChildScrollView(
              key: PageStorageKey('inbox-reader-${message.id}'),
              // Leave the last action clear of the floating chat button.
              padding: const EdgeInsets.only(bottom: 88),
              child: Align(
                // Beside the list, not adrift in a wide pane.
                alignment: AlignmentDirectional.topStart,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 816),
                  padding: EdgeInsets.all(inset),
                  decoration:
                      framed
                          ? BoxDecoration(
                            color: context.chessColors.panel,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.chessColors.divider,
                            ),
                          )
                          : null,
                  child: letter(narrow: narrow),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  MarkdownStyleSheet _markdownStyle(BuildContext context) =>
      MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: _bodyStyle(context),
        h1: _bodyStyle(
          context,
        ).copyWith(fontSize: 24, fontWeight: FontWeight.w600, height: 1.3),
        h2: _bodyStyle(
          context,
        ).copyWith(fontSize: 21, fontWeight: FontWeight.w600, height: 1.4),
        h3: _bodyStyle(
          context,
        ).copyWith(fontSize: 18, fontWeight: FontWeight.w600, height: 1.4),
        h4: _bodyStyle(context).copyWith(fontWeight: FontWeight.w600),
        h5: _bodyStyle(context).copyWith(fontWeight: FontWeight.w600),
        h6: _bodyStyle(context).copyWith(fontWeight: FontWeight.w600),
        a: _bodyStyle(context).copyWith(color: context.chessColors.accent),
        listBullet: _bodyStyle(context),
        blockquote: _bodyStyle(
          context,
        ).copyWith(color: context.chessColors.secondary),
        blockquoteDecoration: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(8),
        ),
        code: _bodyStyle(context).copyWith(
          fontFamily: 'monospace',
          fontSize: 13,
          backgroundColor: context.chessColors.hover,
        ),
        codeblockDecoration: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(8),
        ),
        tableBody: _bodyStyle(context).copyWith(fontSize: 13),
        tableHead: _bodyStyle(
          context,
        ).copyWith(fontSize: 13, fontWeight: FontWeight.w600),
        tableBorder: TableBorder.all(color: context.chessColors.divider),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.chessColors.divider),
          ),
        ),
      );
}

class _Sender extends StatelessWidget {
  const _Sender({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Image.asset(
        'assets/pngs/chessever-logo-mark.png',
        width: 28,
        height: 28,
        cacheWidth: 96,
        excludeFromSemantics: true,
      ),
      const SizedBox(width: PageGrid.space3),
      Expanded(
        child: Wrap(
          spacing: PageGrid.space3,
          runSpacing: PageGrid.space1,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'ChessEver Team',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              DateFormat.yMMMd(
                Localizations.localeOf(context).toString(),
              ).format(date.toLocal()),
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
