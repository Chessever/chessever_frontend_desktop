import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The three ways to look at an event on its About page.
enum EventAboutView {
  /// Who leads, who is left, who comes.
  race,

  /// The whole event at once: the table, the bracket, everyone.
  whole,

  /// One player's event.
  players,
}

/// The way the reader chose last. It holds for every event on this device;
/// null until they chose one, and each kind of event opens with its own.
class EventAboutViewNotifier extends AsyncNotifier<EventAboutView?> {
  static const storageKey = 'ce-event-about-view.v1';

  /// Chosen before the stored choice was read, which then no longer counts.
  EventAboutView? _chosen;

  @override
  Future<EventAboutView?> build() async {
    String? stored;
    try {
      final preferences = await SharedPreferences.getInstance();
      stored = preferences.getString(storageKey);
    } catch (_) {
      // Storage is optional.
    }
    return _chosen ??
        EventAboutView.values.where((view) => view.name == stored).firstOrNull;
  }

  Future<void> choose(EventAboutView view) async {
    _chosen = view;
    state = AsyncData(view);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(storageKey, view.name);
    } catch (_) {
      // The choice still holds while the app is open.
    }
  }
}

final eventAboutViewProvider =
    AsyncNotifierProvider<EventAboutViewNotifier, EventAboutView?>(
      EventAboutViewNotifier.new,
    );
