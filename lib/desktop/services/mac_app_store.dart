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
  final host = uri.host.toLowerCase();
  if (host != 'chessever.com' && !host.endsWith('.chessever.com')) {
    return false;
  }
  var path = uri.path.toLowerCase();
  // Both mounts of the app on the website.
  for (final mount in const ['/webapp', '/app']) {
    if (path.startsWith('$mount/')) path = path.substring(mount.length);
  }
  return _websitePurchasePaths.any(
    (page) => path == page || path.startsWith('$page/'),
  );
}

/// Sealed files installed by the Mac App Store release lane.
String macAppStoreBundledPath(String directory, String filename) =>
    '${File(Platform.resolvedExecutable).parent.parent.path}/$directory/$filename';
