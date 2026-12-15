import 'package:flutter/material.dart' show RangeValues;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';

final eventVideoOnlyProvider = StateProvider<bool>((_) => false);

/// The public calendar's status=past is navigation, not a status filter.
({FilterPopupState filters, bool video})? webEventFilters(Uri uri) {
  if (!const {
    '', // Root after removing the trailing slash.
    '/home',
    '/events',
    '/broadcast',
    '/broadcasts',
    '/event',
  }.contains(uri.path.replaceFirst(RegExp(r'/$'), ''))) {
    return null;
  }
  final query = uri.queryParameters;
  final video = const {'1', 'true'}.contains(query['video']);
  final values = <String>{};
  for (final key in ['format', 'status']) {
    for (final raw in uri.queryParametersAll[key] ?? const <String>[]) {
      for (final word in raw.split(',')) {
        if (key == 'format' &&
            const {'blitz', 'rapid', 'standard', 'classical'}.contains(word)) {
          values.add(word == 'classical' ? 'standard' : word);
        } else if (key == 'status' &&
            const {'live', 'completed'}.contains(word)) {
          values.add(word);
        }
      }
    }
  }
  final range = RegExp(
    r'^(\d{1,5})?(?:-(\d{1,5})?)?$',
  ).firstMatch(query['elo'] ?? '');
  double bound(String? value, double fallback) =>
      value == null
          ? fallback
          : ((int.parse(value) / 50).round() * 50).clamp(1000, 3200).toDouble();
  var low = bound(range?[1], 0);
  var high = bound(range?[2], 3200);
  if (low > high) (low, high) = (high, low);
  final filters = defaultFilterPopupState.copyWith(
    formatsAndStates: values,
    eloRange: RangeValues(low, high),
  );
  return !video && filters == defaultFilterPopupState
      ? null
      : (filters: filters, video: video);
}
