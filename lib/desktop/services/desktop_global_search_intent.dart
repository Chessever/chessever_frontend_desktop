import 'package:flutter/widgets.dart';

/// Shell search action, also forwarded by chrome shown on the root navigator.
class DesktopGlobalSearchIntent extends Intent {
  const DesktopGlobalSearchIntent({this.initialQuery = ''});

  final String initialQuery;
}
