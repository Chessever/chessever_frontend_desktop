import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

class SiteWatchUnavailable extends StatelessWidget {
  const SiteWatchUnavailable({
    super.key,
    required this.message,
    this.detail,
    required this.onRetry,
    required this.onOpenWebsite,
  });

  final String message;
  final String? detail;
  final VoidCallback onRetry;
  final VoidCallback onOpenWebsite;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(message, style: kSiteBodyStyle),
        if (detail case final text?) Text(text, style: kSiteBodyStyle),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            DesktopDialogButton(label: 'Retry', onPress: onRetry),
            DesktopDialogButton(
              label: 'Open on chessever.com',
              onPress: onOpenWebsite,
              icon: FIcons.arrowUpRight,
            ),
          ],
        ),
      ],
    ),
  );
}

class SiteWatchField extends StatelessWidget {
  const SiteWatchField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: kWhiteColor70,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: .45,
          ),
        ),
        child,
      ],
    ),
  );
}
