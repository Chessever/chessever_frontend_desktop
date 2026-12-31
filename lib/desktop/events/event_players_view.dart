import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/events/event_players.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';

/// A published roster can range from a few invitations to an entire Olympiad.
/// Build only the visible rows and preserve each section's published order.
class EventPlayersView extends StatelessWidget {
  const EventPlayersView({
    super.key,
    required this.players,
    required this.onOpen,
    this.pending,
  });

  final EventPlayers players;
  final void Function(EventPlayerSection, EventPlayer) onOpen;
  final EventPlayer? pending;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final count = players.count;
    final countLabel =
        count == null
            ? null
            : '${NumberFormat.decimalPattern('en_US').format(count)} '
                '${count == 1 ? 'player' : 'players'}'
                '${players.hasCountBySection ? ' in this section' : ''}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final margin = phone ? 12.0 : PageGrid.gutter;
        // A name and its rating stay close: a wide page lists the players in
        // columns instead of stretching one.
        final columns = math.max(
          1,
          (constraints.maxWidth - 2 * margin) ~/ _columnWidth,
        );
        return CustomScrollView(
          slivers: [
            const CollapsingHeaderSpacer(),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, phone ? 14 : 20, margin, 36),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: _Heading(
                      title: players.heading,
                      subtitle: countLabel,
                    ),
                  ),
                  if (players.sections.isEmpty && players.named != null)
                    SliverToBoxAdapter(
                      child: Text(players.named!, style: _nameStyle(context)),
                    ),
                  for (final section in players.sections)
                    _PlayerSection(
                      columns: columns,
                      section: section,
                      pending: pending,
                      onOpen: (player) => onOpen(section, player),
                    ),
                  if (players.note case final note?)
                    SliverToBoxAdapter(
                      child: Text(note, style: _detailStyle(context)),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, this.subtitle, this.subsection = false});
  final String title;
  final String? subtitle;
  final bool subsection;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: subsection ? 8 : 14),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: subsection ? 15 : 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (subtitle != null) Text(subtitle!, style: _detailStyle(context)),
      ],
    ),
  );
}

/// The least width of a column of players.
const double _columnWidth = 420;

class _PlayerSection extends StatelessWidget {
  const _PlayerSection({
    required this.columns,
    required this.section,
    required this.onOpen,
    required this.pending,
  });
  final int columns;
  final EventPlayerSection section;
  final ValueChanged<EventPlayer> onOpen;
  final EventPlayer? pending;

  @override
  Widget build(BuildContext context) {
    final players = section.players;
    final total = section.totalPlayers;
    final partial = total != null && total > players.length;
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: 18),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (section.name case final name?)
            SliverToBoxAdapter(
              child: _Heading(
                title: name,
                subtitle: partial ? '${players.length}/$total announced' : null,
                subsection: true,
              ),
            ),
          if (players.isNotEmpty)
            DecoratedSliver(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(12),
              ),
              sliver: SliverList.separated(
                itemCount: (players.length / columns).ceil(),
                itemBuilder: (_, line) {
                  Widget row(int index) => _PlayerRow(
                    player: players[index],
                    onOpen: onOpen,
                    loading: identical(pending, players[index]),
                  );
                  if (columns == 1) return row(line);
                  // Read across, so the seeding stays in order.
                  return Row(
                    spacing: PageGrid.space6,
                    children: [
                      for (var c = 0; c < columns; c++)
                        Expanded(
                          child:
                              line * columns + c < players.length
                                  ? row(line * columns + c)
                                  : const SizedBox.shrink(),
                        ),
                    ],
                  );
                },
                separatorBuilder:
                    (_, _) => Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: ColoredBox(
                        color: context.chessColors.divider,
                        child: SizedBox(height: 1),
                      ),
                    ),
              ),
            ),
          if (section.averageRating case final average?)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${partial ? 'Announced players average' : 'Average rating'} $average',
                  style: _detailStyle(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

TextStyle _nameStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 14,
  fontWeight: FontWeight.w600,
  height: 1.3,
);
TextStyle _detailStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 13, height: 1.45);

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.player,
    required this.onOpen,
    required this.loading,
  });
  final EventPlayer player;
  final ValueChanged<EventPlayer> onOpen;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final href = player.href;
    final row = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        spacing: 8,
        children: [
          if (player.federation case final federation?)
            FederationFlag(
              federation: federation,
              width: 24,
              height: 16,
              borderRadius: BorderRadius.circular(3),
            ),
          if (player.title case final title?)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 54),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Expanded(child: Text(player.name, style: _nameStyle(context))),
          if (player.rating case final rating?)
            Text(
              '$rating',
              style: _nameStyle(
                context,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          SizedBox(
            width: 14,
            child:
                href == null
                    ? null
                    : loading
                    ? Icon(
                      FIcons.ellipsis,
                      size: 14,
                      color: context.chessColors.accent,
                    )
                    : Icon(
                      FIcons.chevronRight,
                      size: 14,
                      color: context.chessColors.secondary,
                    ),
          ),
        ],
      ),
    );
    final label = [
      if (player.title != null) player.title,
      player.name,
      if (player.federation != null) player.federation,
      if (player.rating != null) 'Rating ${player.rating}',
    ].join(', ');
    if (href == null) {
      return Semantics(label: label, excludeSemantics: true, child: row);
    }
    return DesktopTappable(
      semanticsLabel: 'Open player, $label',
      onPress: () => onOpen(player),
      borderRadius: BorderRadius.circular(8),
      hoverColor: context.chessColors.hover,
      child: ExcludeSemantics(
        child: Builder(
          builder:
              (context) => DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border:
                      Focus.of(context).hasPrimaryFocus
                          ? Border.all(color: context.chessColors.accent)
                          : null,
                ),
                child: row,
              ),
        ),
      ),
    );
  }
}
