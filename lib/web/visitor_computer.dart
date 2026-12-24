import 'package:chessever/web/visitor_computer_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/visitor_computer_web.dart';
import 'package:flutter/foundation.dart';

/// The desktop download that suits this visitor's computer: `windows`,
/// `macos` or `linux`, the names `/download?platform=` takes. Null on phones
/// and tablets, for crawlers, and in the installed app.
String? visitorComputer() {
  final browser = visitorBrowser();
  return browser == null
      ? null
      : computerFor(
        platform: defaultTargetPlatform,
        userAgent: browser.userAgent,
        touchFirst: browser.touchFirst,
      );
}

/// Tablets often ask for the desktop site and call themselves Linux or a Mac,
/// so the finger decides before the name does. ChromeOS calls itself Linux
/// too, but does not open a .deb by itself.
@visibleForTesting
String? computerFor({
  required TargetPlatform platform,
  required String userAgent,
  required bool touchFirst,
}) {
  if (touchFirst || _notAComputer.hasMatch(userAgent)) return null;
  return switch (platform) {
    TargetPlatform.windows => 'windows',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.linux => 'linux',
    _ => null,
  };
}

final _notAComputer = RegExp(
  r'CrOS|bot|crawl|spider|slurp|facebookexternalhit|Lighthouse|Google-InspectionTool',
  caseSensitive: false,
);
