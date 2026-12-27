import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

/// A heading on an event's desktop pages.
class EventReadingHeading extends StatelessWidget {
  const EventReadingHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: PageTitleRow.sectionStyle.copyWith(
        color: context.chessColors.foreground,
      ),
    ),
  );
}

/// The event's text, with its short facts and links beside it. A narrow pane
/// puts the facts under the first thing to read.
class EventReadingColumns extends StatelessWidget {
  const EventReadingColumns({
    super.key,
    required this.lead,
    required this.facts,
    required this.more,
  });

  /// What the page opens with: the overview.
  final List<Widget> lead;
  final List<Widget> facts;

  /// The rest of the text and tables.
  final List<Widget> more;

  static const double _factsWidth = 320;
  static const double _gap = 72;

  /// A comfortable line of text.
  static const double measure = 720;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
      if (facts.isEmpty || lead.isEmpty && more.isEmpty) {
        return column([...lead, ...facts, ...more]);
      }
      if (constraints.maxWidth < 900) {
        return column([...lead, ...facts, ...more]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: measure),
              child: column([...lead, ...more]),
            ),
          ),
          const SizedBox(width: _gap),
          SizedBox(width: _factsWidth, child: column(facts)),
        ],
      );
    },
  );
}

/// One short fact: its name over its value.
class EventReadingFact extends StatelessWidget {
  const EventReadingFact({super.key, required this.label, required this.value});

  final String label;
  final String value;

  /// Longer than this is text to read, not a fact to look up.
  static const int maxLength = 110;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 2),
        SelectableText(
          value,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 15,
            height: 1.4,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}

/// A link out of the event's pages, on a line of its own.
class EventReadingLink extends StatefulWidget {
  const EventReadingLink({
    super.key,
    required this.label,
    required this.onPress,
    this.external = true,
  });

  final String label;
  final VoidCallback onPress;

  /// Opens another website.
  final bool external;

  @override
  State<EventReadingLink> createState() => _EventReadingLinkState();
}

class _EventReadingLinkState extends State<EventReadingLink>
    with DeferredPointerStateMixin<EventReadingLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Align(
      alignment: Alignment.centerLeft,
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: DesktopKeyboardAction(
            label: widget.label,
            focusRingRadius: 6,
            onPress: widget.onPress,
            child: SizedBox(
              height: 34,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.active,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        decoration:
                            _hovered
                                ? TextDecoration.underline
                                : TextDecoration.none,
                        decorationColor: colors.active,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    widget.external ? FIcons.arrowUpRight : FIcons.chevronRight,
                    size: 15,
                    color: colors.active,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of the published schedule. [day] and [time] are read as published
/// when they are not a date and a clock time.
@immutable
class EventProgramRow {
  const EventProgramRow({
    required this.day,
    required this.time,
    required this.title,
    this.open,
  });

  final String day;
  final String time;
  final String title;

  /// Opens the round's games, or the row's own page.
  final VoidCallback? open;
}

/// An event's published schedule: each day once, its rounds beside it.
class EventProgram extends StatelessWidget {
  const EventProgram({super.key, required this.rows, this.now});

  final List<EventProgramRow> rows;
  final DateTime? now;

  static const double _maxWidth = 760;
  static const double _dayWidth = 168;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final days = <(String, List<EventProgramRow>)>[];
    for (final row in rows) {
      if (days.isEmpty || days.last.$1 != row.day) days.add((row.day, []));
      days.last.$2.add(row);
    }
    final today = DateFormat('yyyy-MM-dd').format(now ?? DateTime.now());
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (day, dayRows)) in days.indexed) ...[
              if (index > 0)
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  color: colors.divider,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _dayWidth,
                    height: _ProgramLine.height,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _day(context, day, isToday: day == today),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        for (final row in dayRows) _ProgramLine(row: row),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _day(BuildContext context, String day, {required bool isToday}) {
    final colors = context.chessColors;
    final date = _isoDay.hasMatch(day) ? DateTime.tryParse(day) : null;
    final weekday = isToday ? 'Today' : null;
    return Text.rich(
      TextSpan(
        children: [
          if (date != null) ...[
            TextSpan(
              text: weekday ?? DateFormat.E('en_US').format(date),
              style: TextStyle(
                color: isToday ? colors.active : colors.secondary,
                fontWeight: isToday ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            TextSpan(text: '  ${DateFormat.MMMd('en_US').format(date)}'),
          ] else
            TextSpan(text: day),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.foreground,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  static final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');
}

class _ProgramLine extends StatefulWidget {
  const _ProgramLine({required this.row});

  final EventProgramRow row;

  static const double height = 40;

  @override
  State<_ProgramLine> createState() => _ProgramLineState();
}

class _ProgramLineState extends State<_ProgramLine>
    with DeferredPointerStateMixin<_ProgramLine> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final row = widget.row;
    final line = Container(
      constraints: const BoxConstraints(minHeight: _ProgramLine.height),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _hovered ? colors.hover : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          if (row.time.isNotEmpty) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Text(
                row.time,
                style: TextStyle(
                  color: colors.secondary,
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Text(
              row.title,
              style: TextStyle(
                color: colors.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (row.open != null)
            Icon(
              FIcons.chevronRight,
              size: 16,
              color: _hovered ? colors.foreground : colors.metadata,
            ),
        ],
      ),
    );
    final open = row.open;
    if (open == null) return MergeSemantics(child: line);
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: DesktopKeyboardAction(
          label: '${row.title}, ${row.day} ${row.time}'.trim(),
          focusRingRadius: 6,
          onPress: open,
          child: line,
        ),
      ),
    );
  }
}
