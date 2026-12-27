import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';

const Set<String> _chesseverWebHosts = {'chessever.com', 'www.chessever.com'};

bool isChesseverWebUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  return (scheme == 'https' || scheme == 'http') &&
      _chesseverWebHosts.contains(uri.host.toLowerCase());
}

@visibleForTesting
Uri desktopBrowserSafeUri(Uri uri) {
  if (uri.scheme.toLowerCase() == 'https' && isChesseverWebUri(uri)) {
    // Installer links are direct file downloads. Keep the request secure
    // from the first hop so browsers don't block a mixed-content download.
    if (const {
      '/updates/desktop/downloads/Chessever.dmg',
      '/updates/desktop/downloads/Chessever-intel.dmg',
      '/updates/desktop/downloads/Chessever-Setup.exe',
      '/updates/desktop/downloads/Chessever.deb',
    }.contains(uri.path)) {
      return uri;
    }
    return uri.replace(scheme: 'http');
  }
  return uri;
}

/// Opens a web URL in the user's browser without letting macOS universal-link
/// resolution steal chessever.com account and billing pages back into the app.
Future<bool> launchDesktopWebUrl(Uri uri) async {
  if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) return false;
  BillingReturnWatch.instance.noteOpened(uri);
  final browserSafeUri = desktopBrowserSafeUri(uri);
  final opened = await launchUrl(
    browserSafeUri,
    mode: LaunchMode.externalApplication,
  );
  if (opened) return true;
  if (browserSafeUri == uri) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Opens an address that came with content: a source, a ticket page. Returns
/// false for one the Mac App Store edition never opens.
Future<bool> launchContentUrl(Uri uri) async {
  if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

Uri desktopAccountWebUri({
  String source = 'desktop_app',
  String action = 'manage_subscription',
}) {
  return Uri.https('chessever.com', '/account', {
    'source': source,
    'action': action,
  });
}

Uri desktopPricingWebUri({
  required String interval,
  String source = 'desktop_app',
  String returnTo = 'desktop',
  String action = 'checkout',
}) {
  return Uri.https('chessever.com', '/pricing', {
    'source': source,
    'return_to': returnTo,
    'action': action,
    'interval': interval,
  });
}

/// A mobile handoff needs the same browser tab on web, including cold arrivals
/// where browsers prohibit opening a new window without a user gesture.
Future<bool> launchDesktopAttachmentWebsite(Uri uri) async {
  if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) return false;
  BillingReturnWatch.instance.noteOpened(uri);
  return kIsWeb
      ? launchUrl(uri, webOnlyWindowName: '_self')
      : launchUrl(uri, mode: LaunchMode.externalApplication);
}
