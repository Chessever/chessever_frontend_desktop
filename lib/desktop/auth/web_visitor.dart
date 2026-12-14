import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_account_identity.dart';

/// Identifies browser visitors without a permanent account.
final webVisitorProvider = Provider<bool>(
  (ref) =>
      kIsWeb &&
      !ref.watch(desktopAccountIdentityProvider.select((a) => a.isPermanent)),
);
