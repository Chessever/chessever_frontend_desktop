import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the wide catalog shows covers (true, the default) or the sortable
/// list with its preview. Kept on this device.
final collectionsCoversProvider = NotifierProvider<CollectionsCovers, bool>(
  CollectionsCovers.new,
);

class CollectionsCovers extends Notifier<bool> {
  static const String storageKey = 'desktop.collections.covers.v1';

  bool _chosen = false;
  bool _disposed = false;

  @override
  bool build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_restore());
    return true;
  }

  Future<void> _restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(storageKey);
      if (_disposed || _chosen || saved == null) return;
      state = saved;
    } catch (error) {
      debugPrint('Collections view restore failed: $error');
    }
  }

  Future<void> choose(bool covers) async {
    _chosen = true;
    state = covers;
    try {
      await (await SharedPreferences.getInstance()).setBool(storageKey, covers);
    } catch (error) {
      debugPrint('Collections view save failed: $error');
    }
  }
}
