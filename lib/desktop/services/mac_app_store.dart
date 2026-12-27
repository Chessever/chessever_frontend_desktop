import 'dart:io' show File, Platform;
import 'package:chessever/utils/host_platform.dart';
import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;

/// Opt-in distribution channel. Website and Windows builds keep their existing
/// update, billing, and engine behavior.
const bool macAppStoreBuild = bool.fromEnvironment('MAC_APP_STORE');

bool get isMacAppStore =>
    (kReleaseMode ? null : debugIsMacAppStoreOverride) ??
    (hostIsMacOS && macAppStoreBuild);

/// Lets a test show the store edition. Release builds never read it.
@visibleForTesting
bool? debugIsMacAppStoreOverride;

const Set<String> _websitePurchasePaths = {'/premium', '/gift', '/pricing'};

/// A chessever.com page that sells Premium at the website's own prices. The
/// Mac App Store edition never sends anyone there (App Review 3.1.1).
bool isWebsitePurchasePage(Uri uri) {
  if (!isChesseverHost(uri.host)) return false;
  var path = uri.path.toLowerCase();
  // Both mounts of the app on the website.
  for (final mount in const ['/webapp', '/app']) {
    if (path.startsWith('$mount/')) path = path.substring(mount.length);
  }
  return _websitePurchasePaths.any(
    (page) => path == page || path.startsWith('$page/'),
  );
}

/// chessever.com itself or one of its subdomains.
bool isChesseverHost(String host) {
  host = host.toLowerCase();
  return host == 'chessever.com' || host.endsWith('.chessever.com');
}

/// A ChessEver installer, or an app in another platform's store. The Mac App
/// Store edition offers neither (App Review 2.3.10 and 2.4.5).
bool isOtherEditionDownload(Uri uri) =>
    isChesseverHost(uri.host)
        ? uri.path.startsWith('/updates/desktop/downloads/')
        : const {
              'play.google.com',
              'chromewebstore.google.com',
            }.contains(uri.host.toLowerCase()) &&
            !uri.path.startsWith('/store/account');

/// Addresses the Mac App Store edition never opens. Every chessever.com page
/// can carry a sale of Premium at the website's prices (App Review 3.1.1), so
/// the app shows its own copy of a page or leaves the link out.
bool isBlockedInStoreEdition(Uri uri) =>
    isChesseverHost(uri.host) ||
    isOtherEditionDownload(uri) ||
    _isStripePayment(uri);

/// The website's payment pages; Apple sells everything in this edition. The
/// Privacy Policy still links to Stripe's own.
bool _isStripePayment(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host == 'stripe.com' && uri.path == '/privacy') return false;
  return host == 'stripe.com' || host.endsWith('.stripe.com');
}

/// Sealed files installed by the Mac App Store release lane.
String macAppStoreBundledPath(String directory, String filename) =>
    '${File(Platform.resolvedExecutable).parent.parent.path}/$directory/$filename';
