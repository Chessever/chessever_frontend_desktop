import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/repository/supabase/settings/settings_repository.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:hooks_riverpod/hooks_riverpod.dart';

final liveRoundsIdProvider = AutoDisposeStreamProvider<List<String>>(
  (ref) => keepLiveStream(
    ref,
    ref.read(settingsRepositoryProvider).subscribeToLiveRoundIds,
  ).distinct((a, b) => setEquals(a.toSet(), b.toSet())),
);
