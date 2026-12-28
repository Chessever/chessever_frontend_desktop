import 'dart:math' as math;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/repository/supabase/tour/published_tiebreak.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart'
    show PhoneStandingFrame;
import 'package:chessever/desktop/widgets/player_standing_section_select.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/share/standings_share_button.dart';
import 'package:chessever/desktop/state/active_team.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/standings_tiebreaks_toggle.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/standings/team_standing_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart'
    show selectedBroadcastModelProvider;
import 'package:chessever/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever/desktop/widgets/event_rail_search.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

const _tabular = [FontFeature.tabularFigures()];

enum DesktopTeamStandingsMode { teams, players }

/// Teams / Players choice per tournament-detail tab. Survives segment
/// switches so returning to Standings keeps the user's view.
final teamStandingsModeByTabIdProvider =
    StateProvider.family<DesktopTeamStandingsMode, String>(
      (ref, tabId) => DesktopTeamStandingsMode.teams,
    );

/// Standings segment for team events: ranked team table (match points,
/// then board points, then name) with the individual standings one switch
/// away. Selecting a team opens its score card tab.
class DesktopTeamStandingsSection extends ConsumerWidget {
  const DesktopTeamStandingsSection({
    super.key,
    required this.tabId,
    required this.playersView,
    this.phoneQuery,
  });

  final String tabId;
  final Widget playersView;

  /// The phone header owns search. Null retains the full, scrollable table.
  final String? phoneQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(teamStandingsModeByTabIdProvider(tabId));
    final phone = phoneQuery != null;
    final vm = ref.watch(tourDetailScreenProvider).valueOrNull;
    final tourId = vm?.aboutTourModel.id ?? '';
    final tours = vm?.tours.where((t) => t.tour.id == tourId).toList();
    final sections =
        tours == null || tours.isEmpty
            ? null
            : tours.first.tour.info.playerStandingSections;
    final tabs = DesktopSegmentedTabs<DesktopTeamStandingsMode>(
      expand: phone,
      height: phone ? 44 : 38,
      tabs: const [
        DesktopSegmentedTab(
          value: DesktopTeamStandingsMode.teams,
          label: 'Teams',
        ),
        DesktopSegmentedTab(
          value: DesktopTeamStandingsMode.players,
          label: 'Players',
        ),
      ],
      selected: mode,
      onChanged:
          (next) =>
              ref.read(teamStandingsModeByTabIdProvider(tabId).notifier).state =
                  next,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding:
              phone
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4)
                  : const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Row(
            children: [
              if (phone) Expanded(child: tabs) else tabs,
              if (!phone && mode == DesktopTeamStandingsMode.teams) ...[
                const Spacer(),
                const StandingsShareButton(table: StandingsTable.teams),
              ],
            ],
          ),
        ),
        if (mode == DesktopTeamStandingsMode.teams &&
            sections != null &&
            sections.isNotEmpty)
          PlayerStandingSectionSelect(tourId: tourId, sections: sections),
        Expanded(
          child:
              mode == DesktopTeamStandingsMode.players
                  ? playersView
                  : DesktopTeamStandingsTable(
                    key: phone ? PageStorageKey((tabId, tourId)) : null,
                    phoneQuery: phoneQuery,
                  ),
        ),
      ],
    );
  }
}

class DesktopTeamStandingsTable extends ConsumerWidget {
  const DesktopTeamStandingsTable({super.key, this.phoneQuery});

  final String? phoneQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final standings = ref.watch(teamStandingsProvider);
    final tiebreaksOpen = ref.watch(standingsTiebreaksOpenProvider);
    return standings.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: (teams) {
        if (teams.isEmpty) {
          return Center(
            child: Text(
              'No team results yet.',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
          );
        }
        // Official rows all carry the round the organizer's table was
        // published after; computed rows carry none.
        final officialRound = teams.first.officialRound;
        void openTeam(TeamStandingModel team) {
          openTeamScoreCard(
            ref,
            TeamScoreCardTabArgs(
              teamName: team.teamName,
              selectedBroadcast: ref.read(selectedBroadcastModelProvider),
            ),
          );
        }

        if (phoneQuery case final query?) {
          final filter = EventRailSearch(query);
          final rows = _matchingTeams(teams, filter);
          if (rows.isEmpty) {
            return const EventRailSearchMessage('No matching teams.');
          }
          // Keep the horizontal axis available to the event pager, including
          // drags starting on the team's name or points.
          return ListView.builder(
            key: PageStorageKey(('phone-team-standings', !filter.isEmpty)),
            primary: false,
            padding: const EdgeInsets.only(bottom: 92),
            itemCount: rows.length + (officialRound == null ? 0 : 1),
            itemBuilder: (context, index) {
              if (officialRound != null && index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: _officialLabel(context, officialRound),
                );
              }
              final team = rows[officialRound == null ? index : index - 1];
              return _PhoneTeamRow(team: team, onOpen: () => openTeam(team));
            },
          );
        }
        final lead = officialRound == null ? 1 : 2;
        // Published MP/GP tiebreaks that repeat the MP and GP columns are
        // dropped; derived ones (BH:MP, EMMSB, ...) stay.
        final published = TeamStandingModel.tableTiebreakColumns(teams);
        final tiebreaksToggle = StandingsTiebreaksToggle.worthFolding(
          published.length,
        );
        final tiebreaks =
            tiebreaksToggle && !tiebreaksOpen
                ? const <PublishedTiebreak>[]
                : published;
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = math.max(
              constraints.maxWidth,
              720.0 +
                  (tiebreaksToggle ? StandingsTiebreaksToggle.width : 0) +
                  tiebreaks.length * 80,
            );
            return DesktopScrollHost(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  height: constraints.maxHeight,
                  child: DesktopScrollHost(
                    child: ListView.separated(
                      physics: const DesktopScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                      itemCount: teams.length + lead,
                      separatorBuilder:
                          (_, index) => Divider(
                            color:
                                index < lead
                                    ? Colors.transparent
                                    : context.chessColors.divider,
                            height: 1,
                          ),
                      itemBuilder: (context, index) {
                        if (officialRound != null && index == 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                            child: _officialLabel(context, officialRound),
                          );
                        }
                        if (index == lead - 1) {
                          return _TeamHeaderRow(
                            tiebreaks: tiebreaks,
                            tiebreaksToggle: tiebreaksToggle,
                          );
                        }
                        final team = teams[index - lead];
                        return _TeamRow(
                          team: team,
                          tiebreaks: tiebreaks,
                          tiebreaksToggle: tiebreaksToggle,
                          onOpen: () => openTeam(team),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
      loading:
          () => Center(
            child: SizedBox.square(
              dimension: 18,
              child: DesktopSpinner(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
          ),
      error:
          (_, _) => Center(
            child: Text(
              'Could not load team standings.',
              style: TextStyle(color: context.chessColors.error, fontSize: 12),
            ),
          ),
    );
  }
}

Widget _officialLabel(BuildContext context, int round) => Text(
  'Official standings · after round $round',
  key: const Key('team-standings-official-line'),
  style: TextStyle(color: context.chessColors.secondary, fontSize: 12),
);

List<TeamStandingModel> _matchingTeams(
  List<TeamStandingModel> teams,
  EventRailSearch? filter,
) {
  if (filter == null || filter.isEmpty) return teams;
  return teams
      .where(
        (team) =>
            filter.matches(team.teamName) ||
            team.players.any((player) => filter.matches(player.name)),
      )
      .toList(growable: false);
}

class _PhoneTeamRow extends StatelessWidget {
  const _PhoneTeamRow({required this.team, required this.onOpen});

  final TeamStandingModel team;
  final VoidCallback onOpen;

  Widget _crest(double size) {
    final name = team.teamName.trim();
    final code = CountryUtils.toIso2Code(name);
    if ((code.length == 2 && CountryUtils.getCountryCode(code) != null) ||
        CountryUtils.countryNameToIso2(name).isNotEmpty ||
        CountryUtils.getCountryCode(name) != null) {
      return FederationFlag(
        federation: name,
        width: size,
        height: size,
        borderRadius: BorderRadius.circular(8),
      );
    }
    return MediaQuery.withNoTextScaling(
      child: PlayerInitialsAvatar(
        initials: getPlayerInitials(name),
        size: size,
        borderRadius: 8,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final record = team.matchesPlayed > 0;
    final points =
        team.matchPoints % 1 == 0 ? team.matchPoints.toInt() : team.matchPoints;
    return PhoneStandingFrame(
      rank: team.rank,
      semanticsLabel: [
        'Open ${team.teamName} team card',
        'rank ${team.rank}',
        '$points match points',
        '${team.gamePointsLabel} board points',
        if (record)
          '${team.matchesWon} won, ${team.matchesDrawn} drawn, ${team.matchesLost} lost',
      ].join(', '),
      onOpen: onOpen,
      avatar: _crest,
      identity: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            team.teamName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                text: '${team.gamePointsLabel} pts',
                children: [
                  if (record) ...[
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: '${team.matchesWon}',
                      style: TextStyle(color: context.chessColors.accent),
                    ),
                    TextSpan(text: ' · ${team.matchesDrawn} · '),
                    TextSpan(
                      text: '${team.matchesLost}',
                      style: TextStyle(color: context.chessColors.error),
                    ),
                  ],
                ],
              ),
              style: TextStyle(
                fontSize: 14,
                color: context.chessColors.secondary,
                fontFeatures: _tabular,
              ),
            ),
          ),
        ],
      ),
      score: Text(
        '$points MP',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          fontFeatures: _tabular,
          color: context.chessColors.foreground,
        ),
      ),
    );
  }
}

class _TeamHeaderRow extends StatelessWidget {
  const _TeamHeaderRow({
    required this.tiebreaks,
    required this.tiebreaksToggle,
  });
  final List<PublishedTiebreak> tiebreaks;
  final bool tiebreaksToggle;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: context.chessColors.muted,
      fontSize: 12,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text('#', style: style)),
          Expanded(child: Text('Team', style: style)),
          _Cell('Played', style: style),
          _Cell('MP', style: style),
          _Cell('Board pts', style: style, width: 88),
          _Cell('W · D · L', style: style, width: 96),
          _Cell('Players', style: style),
          if (tiebreaksToggle) const StandingsTiebreaksToggle(),
          for (final value in tiebreaks)
            DesktopTooltip(
              message: value.description,
              child: _Cell(value.label, style: style, width: 80),
            ),
        ],
      ),
    );
  }
}

class _TeamRow extends StatefulWidget {
  const _TeamRow({
    required this.team,
    required this.tiebreaks,
    required this.tiebreaksToggle,
    required this.onOpen,
  });

  final List<PublishedTiebreak> tiebreaks;
  final bool tiebreaksToggle;

  final TeamStandingModel team;
  final VoidCallback onOpen;

  @override
  State<_TeamRow> createState() => _TeamRowState();
}

class _TeamRowState extends State<_TeamRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final team = widget.team;
    final values = {
      for (final value in team.tiebreaks) value.identity: value.formattedPoints,
    };
    final numberStyle = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 13,
      fontFeatures: _tabular,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!scrollHoverSuppressed && !_hovered) {
          setState(() => _hovered = true);
        }
      },
      onHover: (_) {
        if (!scrollHoverSuppressed && !_hovered) {
          setState(() => _hovered = true);
        }
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: ColoredBox(
          color: _hovered ? context.chessColors.hover : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    '${team.rank}',
                    style: TextStyle(
                      color: context.chessColors.muted,
                      fontSize: 13,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    team.teamName,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          _hovered
                              ? context.chessColors.accent
                              : context.chessColors.foreground,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _Cell('${team.matchesPlayed}', style: numberStyle),
                _Cell(
                  '${team.matchPoints}',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    fontFeatures: _tabular,
                  ),
                ),
                _Cell(team.gamePointsLabel, style: numberStyle, width: 88),
                _Cell(team.recordLabel, style: numberStyle, width: 96),
                // An official row only lists players whose roster team name
                // matches the organizer's spelling; no match is unknown, not 0.
                _Cell(
                  team.players.isEmpty ? '—' : '${team.players.length}',
                  style: numberStyle,
                ),
                if (widget.tiebreaksToggle)
                  const SizedBox(width: StandingsTiebreaksToggle.width),
                for (final definition in widget.tiebreaks)
                  _Cell(
                    values[definition.identity] ?? '',
                    style: numberStyle,
                    width: 80,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {required this.style, this.width = 64});

  final String text;
  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Text(text, textAlign: TextAlign.center, style: style),
    );
  }
}

/// In-game event-rail Standings for a team event: one compact row per team
/// (match points, then board points), matching the web rail. Body tap opens
/// the team score card.
class DesktopCompactTeamStandingsView extends ConsumerWidget {
  const DesktopCompactTeamStandingsView({
    super.key,
    required this.tabId,
    required this.tournamentId,
    this.tournamentTitle = '',
    this.eventSearch,
  });

  final String tabId;
  final String tournamentId;
  final String tournamentTitle;
  final EventRailSearch? eventSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tourId = tournamentId.trim();
    if (tourId.isEmpty) {
      return const _CompactTeamEmpty();
    }
    final standings = ref.watch(teamStandingsForTourProvider(tourId));
    return standings.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: (teams) {
        if (teams.isEmpty) return const _CompactTeamEmpty();
        final rows = _matchingTeams(teams, eventSearch);
        if (rows.isEmpty) {
          return const EventRailSearchMessage('No matching teams.');
        }
        return DesktopScrollHost(
          child: ListView.separated(
            key: const PageStorageKey<String>('event-rail-team-standings'),
            physics: const DesktopScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
            itemCount: rows.length,
            separatorBuilder:
                (_, _) =>
                    Divider(color: context.chessColors.divider, height: 1),
            itemBuilder: (context, index) {
              final team = rows[index];
              return _CompactTeamStandingRow(
                team: team,
                onOpen: () => _openTeamCard(ref, team),
              );
            },
          ),
        );
      },
      loading:
          () => Center(
            child: SizedBox.square(
              dimension: 18,
              child: DesktopSpinner(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            ),
          ),
      error:
          (_, _) => Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load team standings.',
                style: TextStyle(
                  color: context.chessColors.error,
                  fontSize: 12,
                ),
              ),
            ),
          ),
    );
  }

  void _openTeamCard(WidgetRef ref, TeamStandingModel team) {
    openTeamScoreCard(
      ref,
      TeamScoreCardTabArgs(
        teamName: team.teamName,
        selectedBroadcast: _broadcastForTeamCard(ref),
      ),
    );
  }

  GroupBroadcast? _broadcastForTeamCard(WidgetRef ref) {
    final selected = ref.read(selectedBroadcastModelProvider);
    if (selected != null) return selected;
    final tournament = ref.read(tournamentByTabIdProvider)[tabId];
    if (tournament == null) return null;
    return GroupBroadcast(
      id: tournament.id,
      createdAt: DateTime.now(),
      name:
          tournament.title.trim().isNotEmpty
              ? tournament.title.trim()
              : tournamentTitle,
      search: const <String>[],
    );
  }
}

class _CompactTeamEmpty extends StatelessWidget {
  const _CompactTeamEmpty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          'Team standings appear here once pairings are published.',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.chessColors.muted, fontSize: 12),
        ),
      ),
    );
  }
}

class _CompactTeamStandingRow extends StatefulWidget {
  const _CompactTeamStandingRow({required this.team, required this.onOpen});

  final TeamStandingModel team;
  final VoidCallback onOpen;

  @override
  State<_CompactTeamStandingRow> createState() =>
      _CompactTeamStandingRowState();
}

class _CompactTeamStandingRowState extends State<_CompactTeamStandingRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final team = widget.team;
    final hasRecord =
        team.matchesWon > 0 || team.matchesDrawn > 0 || team.matchesLost > 0;
    final active = _hovered || _focused;
    final spoken = [
      '#${team.rank} ${team.teamName}',
      '${team.matchPoints} match points',
      '${team.gamePointsLabel} board points',
      if (hasRecord)
        'record ${team.matchesWon} won, ${team.matchesDrawn} drawn, ${team.matchesLost} lost',
    ].join(', ');

    return Semantics(
      button: true,
      label: 'Open ${team.teamName} team card',
      value: spoken,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space) {
            widget.onOpen();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onHover: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered) setState(() => _hovered = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpen,
              child: AnimatedContainer(
                key: Key('event-rail-team-standing-${team.teamName}'),
                duration: const Duration(milliseconds: 100),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                decoration: BoxDecoration(
                  color:
                      active ? context.chessColors.hover : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 24),
                      child: Text(
                        '${team.rank}',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: context.chessColors.muted,
                          fontSize: 11.5,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            team.teamName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hasRecord
                                ? '${team.gamePointsLabel} pts · ${team.recordLabel}'
                                : '${team.gamePointsLabel} pts',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.chessColors.secondary,
                              fontSize: 10.5,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 38),
                      child: Text(
                        '${team.matchPoints}',
                        key: Key(
                          'event-rail-team-standing-mp-${team.teamName}',
                        ),
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
