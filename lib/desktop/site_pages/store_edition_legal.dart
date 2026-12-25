import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_view.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';

/// Our Privacy policy or Terms of use over the screen that asks for them. The
/// Mac App Store edition reads them in the app: the website sells Premium at
/// its own prices beside every page.
Future<void> showLegalPage(BuildContext context, SitePage page) =>
    showDesktopModal<void>(
      context,
      title: page.label,
      maxWidth: 860,
      maxHeight: 760,
      builder: (_) => SitePageView(document: sitePageDocument(page)),
    );
