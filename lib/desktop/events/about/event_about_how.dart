import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_plan.dart';
import 'package:chessever/desktop/events/about/event_rules.dart';
import 'package:chessever/desktop/events/about/event_rules_source.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How the event works, in one row over its picture: the stages with the one
/// on now marked, what happens when it is level, and the clock. The rest of
/// the rules opens under it.
class EventHowItWorks extends ConsumerStatefulWidget {
  const EventHowItWorks({super.key, required this.plan, required this.about});

  final EventPlan plan;
  final ({String? event, String tour}) about;

  @override
  ConsumerState<EventHowItWorks> createState() => _EventHowItWorksState();
}

class _Cell {
  const _Cell({
    required this.title,
    required this.text,
    this.icon,
    this.state,
    this.status = '',
  });

  final String title;
  final String text;
  final IconData? icon;
  final PlanState? state;
  final String status;
}

class _EventHowItWorksState extends ConsumerState<EventHowItWorks> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final written =
        ref.watch(eventRulesProvider(widget.about)).valueOrNull ?? '';
    final plan = widget.plan;
    final (:stages, :rules) = plan.explained(written);
    if (stages.isEmpty && rules.isEmpty) return const SizedBox.shrink();

    final at = plan.current.clamp(0, math.max(0, stages.length - 1));
    final from =
        stages.length <= 3 ? 0 : (at - 1).clamp(0, stages.length - 3).toInt();
    final around = stages.skip(from).take(3).toList();
    final level =
        rules.where((rule) => rule.topic == RuleTopic.level).firstOrNull;
    final clock =
        rules.where((rule) => rule.topic == RuleTopic.clock).firstOrNull;
    final (clockTitle, clockText) = _clockWords(plan.clock, clock?.text ?? '');
    final all = [
      for (final stage in around)
        _Cell(
          title: stage.name,
          text: stage.text,
          state: stage.state,
          status: stage.status,
        ),
      if (level != null)
        _Cell(
          title: level.title,
          text: level.text,
          icon: Icons.drag_handle_rounded,
        ),
      if (clockTitle.isNotEmpty)
        _Cell(title: clockTitle, text: clockText, icon: Icons.schedule_rounded),
    ];
    final points = [
      if (stages.length > around.length)
        for (final stage in stages)
          if (stage.text.isNotEmpty) (stage.name, stage.text),
      for (final rule in rules) (rule.title, rule.text),
    ];
    final hasRules = written.isNotEmpty && points.isNotEmpty;

    return LayoutBuilder(
      builder: (context, box) {
        final colors = context.chessColors;
        final wide = box.maxWidth >= 1080;
        final columns =
            wide
                ? all.length
                : math.max(
                  1,
                  math.min(all.length, (box.maxWidth / 196).floor()),
                );
        // One under the other they would push the event itself off a phone's
        // screen: there the stage on now and the clock stand, the rest opens.
        final folds = columns == 1 && all.length > 2;
        final cells =
            folds && !_open
                ? [
                  for (final (i, cell) in all.indexed)
                    if (i == at - from || i == all.length - 1) cell,
                ]
                : all;
        final more = hasRules || stages.length > around.length || folds;
        final heading = Text(
          'How it works',
          style: aboutText(
            context,
            size: wide ? 15 : 16,
            weight: FontWeight.w700,
            height: 1.3,
          ),
        );
        final link =
            more
                ? _More(
                  open: _open,
                  onTap: () => setState(() => _open = !_open),
                )
                : null;
        final rows = [
          for (var i = 0; i < cells.length; i += columns)
            cells.skip(i).take(columns).toList(),
        ];
        final strip = ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0) const SizedBox(height: 2),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) ...[
                        Container(
                          width: 136,
                          color: colors.panel,
                          padding: const EdgeInsets.fromLTRB(14, 9, 10, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [heading, if (link != null) link],
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                      for (final (j, cell) in row.indexed) ...[
                        if (j > 0) const SizedBox(width: 2),
                        Expanded(
                          child: _HowCell(
                            cell,
                            text: _brief(
                              cell.text,
                              (box.maxWidth - (wide ? 138 : 0)) / columns,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!wide)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    heading,
                    const SizedBox(width: 14),
                    if (link != null) link,
                  ],
                ),
              ),
            if (cells.isNotEmpty) strip,
            if (_open && (hasRules || stages.length > around.length)) ...[
              const SizedBox(height: 2),
              _Rules(points, width: box.maxWidth),
            ],
          ],
        );
      },
    );
  }

  /// The whole sentences a cell of [width] has room for in three lines; all
  /// of them are in the rules under the row.
  static String _brief(String text, double width) {
    if (text.isEmpty) return text;
    final room = ((width - 51) / 6.9).floor() * 3 - 10;
    final sentences = text.split(RegExp(r'(?<=[.!?])\s+(?=[A-Z0-9])'));
    var shown = '';
    for (final sentence in sentences) {
      if (shown.length + sentence.length >= room) continue;
      shown = shown.isEmpty ? sentence : '$shown $sentence';
    }
    if (shown.isNotEmpty) return shown;
    // One long sentence: what stands before its colon says the main thing.
    final first = sentences.first;
    final colon = first.indexOf(': ');
    return colon > 0 && first.length >= room
        ? '${first.substring(0, colon)}.'
        : first;
  }

  /// "90 min for 40 moves" and what comes after it, for the row.
  static (String, String) _clockWords(String clock, String written) {
    if (clock.isEmpty) return ('', '');
    final lines = clock.split('\n');
    // "Rounds 1-11: 90+30 classical" is the clock of the event itself.
    final first = lines.first
        .replaceFirst(RegExp(r'^Rounds? [\d–-]+:\s*'), '')
        .replaceFirstMapped(
          RegExp(r'^(\d+)\+(\d+)( classical| rapid| blitz)?(?=,|$)'),
          (m) => '${m[1]} min + ${m[2]} sec a move',
        );
    final whole = RegExp(
      r'^\d+ min \+ \d+ sec a move( from (move \d+|the start))?',
    ).firstMatch(first)?.group(0);
    final cut =
        whole != null
            ? whole.length
            // "G:110 + 10 sec" has no words to be told in: it stays whole.
            : first.contains(RegExp(r'\bmin')) &&
                first.contains(RegExp(r'\s\+\s|,\s'))
            ? first.indexOf(RegExp(r'\s\+\s|,\s'))
            : first.length;
    var rest = first.substring(cut).replaceFirst(RegExp(r'^\s*[+,]\s*'), '');
    if (rest.isNotEmpty) {
      rest =
          whole == null && RegExp(r'^\d').hasMatch(rest)
              ? 'Then ${rest.replaceFirst(' + ', ', and ')}'
              : '${rest[0].toUpperCase()}${rest.substring(1)}';
    }
    final text = [
      if (rest.isNotEmpty) rest,
      ...lines.skip(1),
    ].map((line) => line.endsWith('.') ? line : '$line.').join(' ');
    return (
      first.substring(0, cut),
      text.isEmpty && written != clock ? written : text,
    );
  }
}

class _HowCell extends StatelessWidget {
  const _HowCell(this.cell, {required this.text});

  final _Cell cell;

  /// What of the cell's text there is room for.
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final now = cell.state == PlanState.now;
    return ColoredBox(
      color: now ? Color.lerp(colors.panel, colors.accent, .13)! : colors.panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 13, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              height: 20,
              child: Center(child: _mark(colors)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cell.title,
                    style: aboutText(
                      context,
                      size: 15,
                      weight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  if (text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: aboutText(
                          context,
                          height: 1.4,
                          color: colors.secondary,
                        ),
                      ),
                    ),
                  if (cell.status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        cell.status,
                        style: aboutText(
                          context,
                          weight: FontWeight.w700,
                          color: colors.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mark(ChessColors colors) {
    if (cell.icon case final icon?) {
      return Icon(icon, size: 18, color: colors.metadata);
    }
    return switch (cell.state) {
      PlanState.done => Icon(
        Icons.check_rounded,
        size: 18,
        color: colors.foreground,
      ),
      PlanState.now => Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.accent.withValues(alpha: .28),
        ),
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.accent,
          ),
        ),
      ),
      _ => Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.metadata, width: 2),
        ),
      ),
    };
  }
}

class _More extends StatelessWidget {
  const _More({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = context.chessColors.accent;
    return AboutTap(
      onTap: onTap,
      radius: 4,
      label: open ? 'Hide the rules' : 'All the rules',
      builder:
          (context, hot) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  open ? 'Hide' : 'All the rules',
                  style: aboutText(
                    context,
                    weight: FontWeight.w600,
                    color: accent,
                  ).copyWith(
                    decoration: hot ? TextDecoration.underline : null,
                    decorationColor: accent,
                  ),
                ),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

/// The rules as titled points, side by side where there is room.
class _Rules extends StatelessWidget {
  const _Rules(this.points, {required this.width});

  final List<(String, String)> points;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final columns = math.max(
      1,
      math.min(math.min(points.length, 4), ((width - 32) / 250).floor()),
    );
    final rows = [
      for (var i = 0; i < points.length; i += columns)
        points.skip(i).take(columns).toList(),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = 0; j < columns; j++) ...[
                    if (j > 0) const SizedBox(width: 34),
                    Expanded(
                      child:
                          j >= row.length
                              ? const SizedBox.shrink()
                              : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row[j].$1,
                                    style: aboutText(
                                      context,
                                      size: 15,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SelectableText(
                                    row[j].$2,
                                    style: aboutText(
                                      context,
                                      size: 15,
                                      height: 1.5,
                                      color: colors.secondary,
                                    ),
                                  ),
                                ],
                              ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
