import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;
import 'package:path/path.dart' as p;

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/utils/host_platform.dart';

/// The Microsoft Store edition of the Windows app. Only
/// `scripts/build_microsoft_store.ps1` sets it; the website's Windows
/// installer never does. The Store installs and updates this edition, and its
/// program folder is read-only.
const bool microsoftStoreBuild = bool.fromEnvironment('MICROSOFT_STORE');

bool get isMicrosoftStore =>
    (kReleaseMode ? null : debugIsMicrosoftStoreOverride) ??
    (hostIsWindows && microsoftStoreBuild);

/// Lets a test show the Store edition. Release builds never read it.
@visibleForTesting
bool? debugIsMicrosoftStoreOverride;

/// Whether this edition leaves out a link to [uri]: an installer of ours, or
/// our app in another store. Products a Store app offers must come through the
/// Store (Store Policies 10.1.5).
bool microsoftStoreHides(Uri uri) {
  if (isOtherEditionDownload(uri)) return true;
  return uri.host.toLowerCase() == 'apps.apple.com' &&
      uri.path.contains('/app/');
}

/// An engine file inside the package. The Store edition starts engines from
/// the read-only package and never writes a program to disk.
String microsoftStoreBundledPath(List<String> segments, {String? executable}) =>
    p.joinAll([
      File(executable ?? Platform.resolvedExecutable).parent.path,
      ...segments,
    ]);
