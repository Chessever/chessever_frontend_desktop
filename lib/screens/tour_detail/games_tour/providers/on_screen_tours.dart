import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The tours that a surface on screen shows right now, when the app keeps
/// hidden surfaces mounted.
///
/// Desktop and web keep every tab mounted, hidden ones included, and a
/// mounted widget keeps its tour's providers alive. Before this registry, a
/// Board or event tab left behind Home re-read its tour's whole game catalog
/// every 5 s (every 45 s when the tour was not live), and its roster every
/// minute. One catalog read and parse is about 120 ms on the main thread on
/// an M4 Max, so the reader saw a stall every few seconds while scrolling
/// For You.
///
/// The shell's surfaces (Board panes, event tabs, score cards) list their
/// tours here while they are on screen. While the registry exists, a tour's
/// safety-net poll and roster refresh run only while a surface lists it.
/// When the registry is null (phone code and tests), anything alive polls,
/// as before.
final onScreenTourRegistryProvider = Provider<OnScreenTourRegistry?>(
  (ref) => null,
);

class OnScreenTourRegistry {
  final Map<String, Set<String>> _toursByConsumer = <String, Set<String>>{};
  final Map<String, int> _consumerCounts = <String, int>{};
  final Map<String, List<VoidCallback>> _listeners =
      <String, List<VoidCallback>>{};

  /// Whether any surface on screen lists [tourId].
  bool contains(String tourId) => (_consumerCounts[tourId.trim()] ?? 0) > 0;

  /// Sets the tours [consumerId] shows. An empty list removes it.
  void show(String consumerId, Iterable<String> tourIds) {
    final next = <String>{
      for (final id in tourIds)
        if (id.trim().isNotEmpty) id.trim(),
    };
    final previous = _toursByConsumer[consumerId] ?? const <String>{};
    if (setEquals(previous, next)) return;
    if (next.isEmpty) {
      _toursByConsumer.remove(consumerId);
    } else {
      _toursByConsumer[consumerId] = next;
    }

    final changed = <String>[];
    for (final id in previous.difference(next)) {
      final count = (_consumerCounts[id] ?? 1) - 1;
      if (count <= 0) {
        _consumerCounts.remove(id);
        changed.add(id);
      } else {
        _consumerCounts[id] = count;
      }
    }
    for (final id in next.difference(previous)) {
      final count = (_consumerCounts[id] ?? 0) + 1;
      _consumerCounts[id] = count;
      if (count == 1) changed.add(id);
    }
    if (changed.isEmpty) return;

    // Surfaces register while the widget tree builds. Listeners start timers
    // and requests, so they hear of the change once the build is over.
    scheduleMicrotask(() {
      for (final id in changed) {
        final listeners = _listeners[id];
        if (listeners == null) continue;
        for (final listener in List<VoidCallback>.of(listeners)) {
          // A listener removed by an earlier one in this loop stays quiet.
          if (listeners.contains(listener)) listener();
        }
      }
    });
  }

  void hide(String consumerId) => show(consumerId, const <String>[]);

  /// Calls [onChanged] when [tourId] comes on screen or leaves it. Returns
  /// the function that stops it.
  VoidCallback listen(String tourId, VoidCallback onChanged) {
    final id = tourId.trim();
    final listeners = _listeners.putIfAbsent(id, () => <VoidCallback>[]);
    listeners.add(onChanged);
    return () {
      listeners.remove(onChanged);
      if (listeners.isEmpty && identical(_listeners[id], listeners)) {
        _listeners.remove(id);
      }
    };
  }
}
