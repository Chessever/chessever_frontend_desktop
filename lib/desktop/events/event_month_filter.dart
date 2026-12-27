import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/theme/app_theme.dart';

/// The directory owns the selected UTC month, including shared links.
class EventMonthFilter extends StatelessWidget {
  const EventMonthFilter({
    super.key,
    required this.month,
    required this.today,
    required this.past,
    required this.onChanged,
    required this.compact,
  });

  final String? month;
  final String today;
  final bool past;
  final ValueChanged<String?> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final selected = month == null ? null : DateTime.parse('$month-01');
    final label =
        selected == null ? 'Month' : DateFormat.yMMM('en_US').format(selected);
    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        semanticsLabel: 'Filter events by month',
        autofocus: true,
        popoverAnchor: Alignment.topRight,
        childAnchor: Alignment.bottomRight,
        popoverBuilder:
            (_, popover) => _MonthPicker(
              key: ValueKey((month, past)),
              selected: selected,
              today: DateTime.parse(today),
              past: past,
              onChanged: (value) {
                popover.hide();
                onChanged(value);
              },
            ),
        builder:
            (context, popover, _) => EventFilterButton(
              label: label,
              semanticsLabel:
                  selected == null
                      ? 'Filter events by month'
                      : 'Filter events by month, $label',
              active: selected != null,
              compact: compact,
              width: compact ? (selected == null ? 78 : 98) : null,
              onPress: popover.toggle,
            ),
      ),
    );
  }
}

/// A filter that opens a menu, on the events toolbar. On a page toolbar it
/// is one of the row's segments: white when set, like a selected tab. The
/// phone row marks a set filter in the accent.
class EventFilterButton extends StatelessWidget {
  const EventFilterButton({
    super.key,
    required this.label,
    required this.semanticsLabel,
    required this.active,
    required this.compact,
    required this.onPress,
    this.width,
  });

  final String label;
  final String semanticsLabel;
  final bool active;
  final bool compact;
  final double? width;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final color =
        !active
            ? context.chessColors.secondary
            : compact
            ? context.chessColors.accent
            : context.chessColors.foreground;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
    );
    final button = FButton.raw(
      selected: active,
      style:
          compact
              ? desktopDialogButtonStyle(
                context,
                tone:
                    active
                        ? DesktopDialogButtonTone.primary
                        : DesktopDialogButtonTone.secondary,
              )
              : desktopSegmentButtonStyle(context, selected: active),
      onPress: () {
        FocusScope.of(context).unfocus();
        onPress();
      },
      child: Semantics(
        label: semanticsLabel,
        excludeSemantics: true,
        child: Container(
          height: compact ? 42 : 36,
          width: width,
          padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child:
                    width == null
                        ? text
                        : FittedBox(fit: BoxFit.scaleDown, child: text),
              ),
              const SizedBox(width: 4),
              Icon(FIcons.chevronDown, size: 15, color: color),
            ],
          ),
        ),
      ),
    );
    return compact ? button : DesktopSegmentFrame(child: button);
  }
}

class _MonthPicker extends HookWidget {
  const _MonthPicker({
    super.key,
    required this.selected,
    required this.today,
    required this.past,
    required this.onChanged,
  });

  final DateTime? selected;
  final DateTime today;
  final bool past;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final firstYear = past ? 1000 : today.year;
    final lastYear = past ? today.year : 9999;
    final year = useState(
      (selected?.year ?? today.year).clamp(firstYear, lastYear),
    );
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.viewPaddingOf(context);
    final short = DateFormat.MMM('en_US');
    final full = DateFormat.yMMMM('en_US');

    Widget monthButton(int number) {
      final date = DateTime.utc(year.value, number);
      final selectedMonth =
          selected?.year == date.year && selected?.month == number;
      // Both periods can contain events in the current month.
      final enabled =
          date.year != today.year ||
          (past ? number <= today.month : number >= today.month);
      final value = date.toIso8601String().substring(0, 7);
      return Expanded(
        child: FButton.raw(
          selected: selectedMonth,
          style: desktopDialogButtonStyle(
            context,
            tone:
                selectedMonth
                    ? DesktopDialogButtonTone.primary
                    : DesktopDialogButtonTone.ghost,
          ),
          onPress: enabled ? () => onChanged(value) : null,
          child: SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  short.format(date),
                  semanticsLabel: full.format(date),
                  style: TextStyle(
                    color:
                        !enabled
                            ? context.chessColors.foreground.withValues(
                              alpha: .32,
                            )
                            : selectedMonth
                            ? context.chessColors.accent
                            : context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: math.min(292, size.width - safe.horizontal - 16),
      constraints: BoxConstraints(
        maxHeight: math.max(0, size.height - safe.vertical - 16),
      ),
      padding: const EdgeInsets.all(10),
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                DesktopDialogIconButton(
                  icon: FIcons.chevronLeft,
                  tooltip: 'Previous year',
                  onPress: year.value > firstYear ? () => year.value-- : null,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${year.value}',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                DesktopDialogIconButton(
                  icon: FIcons.chevronRight,
                  tooltip: 'Next year',
                  onPress: year.value < lastYear ? () => year.value++ : null,
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (var first = 1; first <= 12; first += 4)
              Row(
                children: [
                  for (var n = first; n < first + 4; n++) monthButton(n),
                ],
              ),
            const SizedBox(height: 8),
            DesktopDialogButton(
              label: 'All months',
              fillWidth: true,
              onPress: () => onChanged(null),
            ),
          ],
        ),
      ),
    );
  }
}
