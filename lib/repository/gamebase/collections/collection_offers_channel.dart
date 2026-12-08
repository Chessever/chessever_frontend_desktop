import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/repository/gamebase/collections/collection_offer.dart';
import 'package:chessever/utils/host_platform.dart';

/// The `offers` channel this build sends on every collections read:
/// `stripe` in the browser and the website downloads, `mac_app_store` in the
/// Mac App Store edition, which therefore never sees a paid collection.
///
/// `kIsWeb` is asked before `isMacAppStore`, so native builds take the same
/// branch as before (AGENTS.md, Desktop distribution editions).
String currentCollectionOffersChannel() => collectionOffersChannelFor(
  isWeb: kIsWeb,
  isMacAppStore: !kIsWeb && isMacAppStore,
  isIOS: hostIsIOS,
  isAndroid: hostIsAndroid,
);
