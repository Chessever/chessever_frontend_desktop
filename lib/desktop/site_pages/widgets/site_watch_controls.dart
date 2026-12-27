import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';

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
        Text(message, style: kSiteBodyStyle(context)),
        if (detail case final text?) Text(text, style: kSiteBodyStyle(context)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            DesktopDialogButton(label: 'Retry', onPress: onRetry),
            if (!kIsWeb && !isMacAppStore)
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
