import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/live_first_mark.dart';
import 'package:chessever/desktop/widgets/player_form_marks.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/federation_flag.dart';

/// One-click "Live first" toggle for every list of events or games.
///
/// The same control as the web's `RailLiveFirst`: the mark and the words, ink
/// for the state. Pressed, it wears the primary tone; the caller owns the
/// state and what pressing does.
class DesktopLiveFirstButton extends StatelessWidget {
  const DesktopLiveFirstButton({
    super.key,
    required this.pressed,
    required this.onPress,
    this.subject = 'games',
    this.height = desktopToolbarControlHeight,
    this.pillKey,
    this.segment = false,
  });

  final bool pressed;

  /// Drawn as a [DesktopSegmentButton], for a page toolbar row whose other
  /// controls are segmented tabs: one kind of control on the row.
  final bool segment;

  /// `null` renders the muted, disabled pill.
  final VoidCallback? onPress;

  /// What the list holds, for the tooltip: `events` or `games`.
  final String subject;
  final double height;

  /// Key for the inner [DesktopToolbarPillButton], for callers whose tests
  /// already look the pill up by key.
  final Key? pillKey;

  @override
  Widget build(BuildContext context) {
    if (segment) {
      return DesktopSegmentButton(
        key: pillKey,
        label: 'Live first',
        mark: const LiveFirstMark(),
        selected: pressed,
        toggle: true,
        height: height,
        tooltip:
            pressed
                ? 'Live $subject are shown first'
                : 'Show live $subject first',
        onPress: onPress,
      );
    }
    return _QuickToggleChrome(
      pressed: pressed,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        key: pillKey,
        label: 'Live first',
        leading: const LiveFirstMark(),
        height: height,
        tone:
            pressed
                ? DesktopToolbarPillTone.primary
                : DesktopToolbarPillTone.neutral,
        tooltip:
            pressed
                ? 'Live $subject are shown first'
                : 'Show live $subject first',
        onPress: onPress,
      ),
    );
  }
}

/// Filter the tournament instead of reordering all its games.
class DesktopLiveGamesButton extends StatelessWidget {
  const DesktopLiveGamesButton({
    super.key,
    required this.pressed,
    required this.onPress,
    this.height = desktopToolbarControlHeight,
  });

  final bool pressed;
  final VoidCallback onPress;
  final double height;

  @override
  Widget build(BuildContext context) => _QuickToggleChrome(
    pressed: pressed,
    onPress: onPress,
    child: DesktopToolbarPillButton(
      label: 'Live',
      leading: const LiveFirstMark(),
      height: height,
      tone:
          pressed
              ? DesktopToolbarPillTone.primary
              : DesktopToolbarPillTone.neutral,
      tooltip: pressed ? 'Show all games' : 'Show live games only',
      onPress: onPress,
    ),
  );
}

/// Narrows a round to the boards that match one [WatchFilter], with how many
/// do right now. Every filter is a mark; its name and meaning are in the
/// tooltip, and beside the row once it is picked.
class DesktopWatchFilterButton extends StatelessWidget {
  const DesktopWatchFilterButton({
    super.key,
    required this.filter,
    required this.meaning,
    required this.count,
    required this.pressed,
    required this.onPress,
    this.country = '',
    this.height = desktopToolbarControlHeight,
    this.horizontalPadding = DesktopButtonMetrics.horizontalPadding,
  });

  final WatchFilter filter;

  /// What the filter shows, for the tooltip.
  final String meaning;

  /// Null for a filter that opens something instead of counting games.
  final int? count;
  final bool pressed;
  final VoidCallback onPress;

  /// The reader's country, for the flag of [WatchFilter.countrymen].
  final String country;
  final double height;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final (name, mark) = switch (filter) {
      WatchFilter.favorites => (
        'Favorites',
        Icon(
          Icons.favorite_rounded,
          color: context.chessColors.error,
          semanticLabel: 'Favorites',
        ),
      ),
      WatchFilter.countrymen => (
        'Countrymen',
        Semantics(
          label: 'Countrymen',
          child: FederationFlag(
            federation: country,
            width: 20,
            height: 14,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      WatchFilter.onFire => ('On fire', const OnFireMark(size: 18)),
      WatchFilter.unbeaten => ('Unbeaten', const UnbeatenMark(size: 18)),
      WatchFilter.timeTrouble => (
        'Time trouble',
        // The red a low clock has on the boards.
        Icon(
          Icons.timer_rounded,
          size: 18,
          color: context.chessColors.error,
          semanticLabel: 'Time trouble',
        ),
      ),
      WatchFilter.upsets => (
        'Upsets',
        Semantics(
          label: 'Upsets',
          child: const CustomPaint(
            size: Size.square(18),
            painter: _UpsetMarkPainter(),
          ),
        ),
      ),
    };
    return _QuickToggleChrome(
      pressed: pressed,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        label: count == null ? '' : '$count',
        leading: mark,
        height: height,
        horizontalPadding: horizontalPadding,
        tabularFigures: true,
        tone:
            pressed
                ? DesktopToolbarPillTone.primary
                : DesktopToolbarPillTone.neutral,
        tooltip: '$name: $meaning',
        onPress: onPress,
      ),
    );
  }
}

/// A crown with a crack through it: the favorite fell.
class _UpsetMarkPainter extends CustomPainter {
  const _UpsetMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final crown =
        Path()
          ..moveTo(2.2, 6.5)
          ..lineTo(7.5, 10.8)
          ..lineTo(12, 3.5)
          ..lineTo(16.5, 10.8)
          ..lineTo(21.8, 6.5)
          ..lineTo(19.5, 20.5)
          ..lineTo(4.5, 20.5)
          ..close();
    final crack =
        Path()
          ..moveTo(12.6, 2)
          ..lineTo(10.3, 9)
          ..lineTo(13.7, 12.3)
          ..lineTo(10.4, 16)
          ..lineTo(12.2, 22.5);
    final gold = Paint()..color = const Color(0xFFF7C23C);
    // The crack is cut out, so it shows whatever the button stands on.
    canvas
      ..saveLayer(Offset.zero & size, Paint())
      ..scale(size.width / 24)
      ..drawPath(crown, gold)
      ..drawPath(
        crown,
        gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawPath(
        crack,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_UpsetMarkPainter oldDelegate) => false;
}

/// One-click Classical-only filter, wearing the classical time-control mark
/// the event cards and chessever.com use.
class DesktopClassicalOnlyButton extends StatelessWidget {
  const DesktopClassicalOnlyButton({
    super.key,
    required this.pressed,
    required this.onPress,
    this.height = desktopToolbarControlHeight,
  });

  final bool pressed;
  final VoidCallback? onPress;
  final double height;

  @override
  Widget build(BuildContext context) {
    return _QuickToggleChrome(
      pressed: pressed,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        label: 'Classical',
        leading: Image.asset(
          PngAsset.classicalIcon,
          width: 16,
          height: 16,
          filterQuality: FilterQuality.medium,
        ),
        height: height,
        tone:
            pressed
                ? DesktopToolbarPillTone.primary
                : DesktopToolbarPillTone.neutral,
        tooltip:
            pressed
                ? 'Showing classical games only'
                : 'Show classical games only',
        onPress: onPress,
      ),
    );
  }
}

/// Keyboard reach and toggle semantics for a quick-toggle pill.
///
/// The pill itself only answers the pointer. This adds the pill's single tab
/// stop, which Enter and Space activate, a focus ring drawn on the pill's own
/// radius, and a `toggled` semantics flag so assistive tech reads the state.
class _QuickToggleChrome extends StatefulWidget {
  const _QuickToggleChrome({
    required this.pressed,
    required this.onPress,
    required this.child,
  });

  final bool pressed;
  final VoidCallback? onPress;
  final Widget child;

  @override
  State<_QuickToggleChrome> createState() => _QuickToggleChromeState();
}

class _QuickToggleChromeState extends State<_QuickToggleChrome> {
  bool _focusHighlight = false;

  @override
  Widget build(BuildContext context) {
    final onPress = widget.onPress;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onPress != null,
        toggled: widget.pressed,
        child: FocusableActionDetector(
          enabled: onPress != null,
          onShowFocusHighlight:
              (value) => setState(() => _focusHighlight = value),
          // Bound here, not left to the app's defaults: the browser build maps
          // Enter to ButtonActivateIntent, which the actions below answer too.
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onPress?.call();
                return null;
              },
            ),
            ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
              onInvoke: (_) {
                onPress?.call();
                return null;
              },
            ),
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    _focusHighlight
                        ? context.chessColors.accent.withValues(alpha: 0.75)
                        : const Color(0x00000000),
              ),
            ),
            // The pill's tooltip has its own focus node; this detector is
            // the one Tab stop.
            child: ExcludeFocus(child: widget.child),
          ),
        ),
      ),
    );
  }
}
