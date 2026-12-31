import 'package:chessever/desktop/services/stream_sound.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A stream playing in a tab, and how to mute or unmute it from outside.
typedef TabStream = ({StreamSound sound, VoidCallback toggle});

/// The playing stream of each tab, by tab id. A tab shows one at a time.
class TabStreamSoundNotifier extends StateNotifier<Map<String, TabStream>> {
  TabStreamSoundNotifier() : super(const {});

  final _owners = <String, Object>{};
  final _sounding = <Object, VoidCallback>{};

  /// One stream has sound at a time: when [owner] starts, the others are
  /// quieted through the callback they gave here.
  void soundStarted(Object owner, VoidCallback quiet) {
    final others = [
      for (final other in _sounding.entries)
        if (!identical(other.key, owner)) other.value,
    ];
    _sounding[owner] = quiet;
    for (final quietOther in others) {
      quietOther();
    }
  }

  void soundStopped(Object owner) => _sounding.remove(owner);

  /// [owner] is the player reporting: one that has just been replaced in its
  /// tab cannot take away what its successor reported.
  void report(String tabId, Object owner, TabStream? stream) {
    if (!mounted) return;
    if (stream == null) {
      if (!identical(_owners[tabId], owner)) return;
      _owners.remove(tabId);
      state = {...state}..remove(tabId);
      return;
    }
    _owners[tabId] = owner;
    if (state[tabId]?.sound == stream.sound &&
        state[tabId]?.toggle == stream.toggle) {
      return;
    }
    state = {...state, tabId: stream};
  }
}

final tabStreamSoundProvider =
    StateNotifierProvider<TabStreamSoundNotifier, Map<String, TabStream>>(
      (ref) => TabStreamSoundNotifier(),
    );

/// The tab a page is shown in.
class DesktopTabScope extends InheritedWidget {
  const DesktopTabScope({super.key, required this.tabId, required super.child});

  final String tabId;

  static String? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopTabScope>()?.tabId;

  @override
  bool updateShouldNotify(DesktopTabScope oldWidget) =>
      tabId != oldWidget.tabId;
}

/// How a stream was when its page left the screen, so that going back goes on
/// from there. [muted] is null when the player never said.
typedef StreamLeft = ({String streamId, bool playing, bool? muted});

/// The streams left behind, by tab and event. Read when a player loads, so
/// nothing rebuilds for it. A closed tab leaves none: one that was playing
/// would hold back the website's own updates (web_auto_update_browser.dart).
final streamsLeftProvider = Provider<Map<String, StreamLeft>>((ref) {
  final left = <String, StreamLeft>{};
  ref.listen(desktopTabsProvider, (before, now) {
    if (before == null || before.tabs.length <= now.tabs.length) return;
    final open = {for (final tab in now.tabs) tab.id};
    for (final tab in before.tabs) {
      if (open.contains(tab.id)) continue;
      left.removeWhere((key, _) => key.startsWith('${tab.id}|'));
    }
  });
  return left;
});
