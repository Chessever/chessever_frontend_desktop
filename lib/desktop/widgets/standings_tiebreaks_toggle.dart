import 'dart:async';

import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the standings tables show their tiebreak columns. Folded until the
/// viewer opens them; the choice then holds for every event on this device.
final standingsTiebreaksOpenProvider =
    NotifierProvider<StandingsTiebreaksOpen, bool>(StandingsTiebreaksOpen.new);

class StandingsTiebreaksOpen extends Notifier<bool> {
  static const String storageKey = 'ce-standings-tiebreaks.v1';

  bool _chosen = false;
  bool _disposed = false;

  @override
  bool build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(storageKey);
      if (_disposed || _chosen || saved == null) return;
      state = saved;
    } catch (error) {
      debugPrint('Standings tiebreaks restore failed: $error');
    }
  }

  Future<void> choose(bool open) async {
    _chosen = true;
    state = open;
    try {
      await (await SharedPreferences.getInstance()).setBool(storageKey, open);
    } catch (error) {
      debugPrint('Standings tiebreaks save failed: $error');
    }
  }
}

/// The header button that folds and opens a table's tiebreak columns.
class StandingsTiebreaksToggle extends ConsumerWidget {
  const StandingsTiebreaksToggle({super.key});

  static const double width = 58;

  /// A single column takes hardly more room than the button would.
  static bool worthFolding(int columns) => columns > 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(standingsTiebreaksOpenProvider);
    final colors = context.chessColors;
    final ink = open ? colors.accent : colors.secondary;
    final message = open ? 'Hide tiebreaks' : 'Show tiebreaks';
    final radius = BorderRadius.circular(6);
    return SizedBox(
      width: width,
      child: Center(
        child: DesktopTooltip(
          message: message,
          child: Semantics(
            expanded: open,
            child: DesktopTappable(
              key: const Key('standings-tiebreaks-toggle'),
              semanticsLabel: message,
              borderRadius: radius,
              hoverColor: colors.hover,
              onPress:
                  () => unawaited(
                    ref
                        .read(standingsTiebreaksOpenProvider.notifier)
                        .choose(!open),
                  ),
              child: Container(
                height: 26,
                padding: const EdgeInsets.only(left: 8, right: 4),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: open ? colors.accent : colors.divider,
                  ),
                ),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'TB',
                        style: TextStyle(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                      Icon(
                        open
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        size: 16,
                        color: ink,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
