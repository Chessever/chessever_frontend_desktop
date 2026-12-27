import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show TransformOptions;
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import 'package:chessever/desktop/events/event_reading.dart';
import 'package:chessever/desktop/events/past_winners_source.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/past_winners.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

/// A championship named after last year can be played in January.
int _editionYear(String name, DateTime start) =>
    start.month < 3 &&
            !name.contains('/') &&
            RegExp(r'\b20\d\d\b')
                .allMatches(name)
                .map((year) => year[0])
                .toSet()
                .every((year) => year == '${start.year - 1}') &&
            name.contains('${start.year - 1}')
        ? start.year - 1
        : start.year;

/// The winners to show on an event's About, and the section to open first.
/// Null when it has none.
({PastWinnersHistory history, String? section})? watchPastWinners(
  WidgetRef ref, {
  required PastWinnersQuery query,
  required Iterable<String> sections,
  required String? section,
  required DateTime? start,
  required DateTime? end,
  required bool finished,
}) {
  if (start == null) return null;
  final answer = ref.watch(pastWinnersProvider(query)).valueOrNull;
  // The page can know sections the server does not. A link overrules them.
  if (answer == null ||
      !answer.linked && PastWinnersIndex.isYouthOnly(sections)) {
    return null;
  }
  // A date without a time lasts until the end of that day.
  final over =
      end == null || end.hour + end.minute > 0
          ? end
          : end.add(const Duration(days: 1));
  final history = answer.history(
    year: _editionYear(query.title, start),
    until: end,
    // An event that still has days to play never shows its own winner,
    // whatever its state says between two rounds.
    finished: finished && (over == null || over.isBefore(DateTime.now())),
  );
  return history == null
      ? null
      : (history: history, section: answer.tab ?? section);
}

/// Holds the winners' place until their answer is known, so that what stands
/// below them appears once, where it stays.
class EventPastWinnersPending extends StatelessWidget {
  const EventPastWinnersPending({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.sizeOf(context).height);
}

/// Who won this event before, newest first.
class EventPastWinners extends StatefulWidget {
  const EventPastWinners({super.key, required this.history, this.section});

  final PastWinnersHistory history;

  /// The event's selected section: it picks the title shown first.
  final String? section;

  @override
  State<EventPastWinners> createState() => _EventPastWinnersState();
}

class _EventPastWinnersState extends State<EventPastWinners> {
  static const _shown = 6;

  late PastWinnersTab _tab = widget.history.tabFor(widget.section);
  bool _all = false;

  @override
  void didUpdateWidget(EventPastWinners old) {
    super.didUpdateWidget(old);
    final history = widget.history;
    if (old.section != widget.section) {
      _tab = history.tabFor(widget.section);
    } else if (!history.tabs.contains(_tab)) {
      _tab = history.tabs.firstWhere(
        (tab) => tab.speed == _tab.speed && tab.group == _tab.group,
        orElse: () => history.tabs.first,
      );
    }
  }

  void _pick({String? speed, String? group}) {
    final next = widget.history.tabs.where(
      (tab) =>
          tab.speed == (speed ?? _tab.speed) &&
          tab.group == (group ?? _tab.group),
    );
    if (next.isNotEmpty) setState(() => _tab = next.first);
  }

  Widget? _switch(
    List<String?> values,
    String? selected,
    ValueChanged<String> pick,
  ) {
    final labels = values.whereType<String>().toSet().toList();
    if (labels.length < 2) return null;
    return DesktopSegmentedTabs<String>(
      tabs: [
        for (final label in labels)
          DesktopSegmentedTab(value: label, label: label),
      ],
      selected: selected ?? labels.first,
      onChanged: pick,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final tab = _tab;
    final total = tab.editions.length;
    // Two rows more are not worth a button.
    final folds = total > _shown + 2;
    final editions = folds && !_all ? tab.editions.take(_shown) : tab.editions;
    final tabs = widget.history.tabs;
    final switches =
        [
          _switch(
            [for (final tab in tabs) tab.speed],
            tab.speed,
            (speed) => _pick(speed: speed),
          ),
          _switch(
            [for (final tab in tabs) tab.group],
            tab.group,
            (group) => _pick(group: group),
          ),
        ].whereType<Widget>().toList();
    final summary = [
      [tab.name, if (tab.section case final part?) part].join(', '),
      // Do not promise every year where some are unknown to us.
      '${tab.hasGaps ? 'winners we know' : 'winners'} since ${tab.since}'
          '${tab.fromBroadcasts ? ', from our broadcasts' : ''}',
      if (tab.record case final record?)
        'most titles: ${record.names.join(' and ')}, ${record.titles}'
            '${record.names.length > 1 ? ' each' : ''}',
    ].join(' · ');
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 600;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 10,
              children: [
                const EventReadingHeading('Past winners'),
                if (switches.isNotEmpty)
                  Wrap(spacing: 8, runSpacing: 8, children: switches),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              summary,
              style: TextStyle(
                color: colors.secondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 8),
            for (final edition in editions)
              _EditionRow(
                key: ValueKey((
                  tab.name,
                  edition.year,
                  edition.label,
                  edition.note,
                )),
                tab: tab,
                edition: edition,
                narrow: narrow,
              ),
            if (folds)
              _ShowAll(
                label: _all ? 'Show fewer' : 'Show all $total',
                onPress: () => setState(() => _all = !_all),
              ),
          ],
        );
      },
    );
  }
}

class _EditionRow extends StatelessWidget {
  const _EditionRow({
    super.key,
    required this.tab,
    required this.edition,
    required this.narrow,
  });

  final PastWinnersTab tab;
  final PastEdition edition;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final quiet = TextStyle(color: colors.secondary, fontSize: 13, height: 1.4);
    final winners = edition.winners;
    final shared = winners.length > 1;
    final opponent = switch ((edition.runnerUp, edition.score)) {
      (final name?, final score?) => 'beat $name $score',
      // Under a winner, a note such as "X had the same points" says it already.
      (final name?, null)
          when !narrow || !(edition.note ?? '').contains(name) =>
        'Runner-up $name',
      _ => null,
    };
    // A drawn or unplayed match is told by its note, not as a win.
    final result =
        (edition.note ?? '').contains(RegExp('[Dd]rawn match')) ||
                edition.score == 'not played'
            ? edition.runnerUp == null
                ? null
                : 'against ${edition.runnerUp}'
                    '${edition.score == 'not played' ? '' : ' ${edition.score}'}'
            : opponent;
    final moves = tab.homeCity == null;
    final city = edition.city == tab.homeCity ? null : edition.city;
    final note = edition.note;
    List<String> under(PastWinner winner) =>
        [
          [
            if (shared) 'Shared first',
            if (winner.titles case final titles? when titles > 1)
              '${_ordinal(titles)} title',
            if (!shared && city != null && (narrow || !moves)) city,
          ].join(' · '),
          if (!shared) ...[
            if (narrow && result != null) result,
            if (note != null) note,
          ],
        ].where((line) => line.isNotEmpty).toList();

    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final winner in winners)
          _WinnerLine(winner: winner, under: under(winner)),
        if (winners.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: Text(
              'No winner',
              style: TextStyle(color: colors.foreground, fontSize: 15),
            ),
          ),
        if (winners.length != 1)
          for (final line in [
            if (narrow && result != null) result,
            if (note != null) note,
          ])
            Padding(
              padding: EdgeInsets.only(left: shared ? 48 : 0, bottom: 4),
              child: Text(line, style: quiet),
            ),
      ],
    );
    Widget level(Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: edition.label != null ? 72 : (narrow ? 48 : 64),
            height: 48,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                edition.label ?? '${edition.year}',
                style: TextStyle(
                  color: colors.secondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          Expanded(flex: 5, child: names),
          if (!narrow && (tab.hasRunnersUp)) ...[
            const SizedBox(width: 16),
            Expanded(flex: 4, child: level(Text(result ?? '', style: quiet))),
          ],
          if (!narrow && moves) ...[
            const SizedBox(width: 16),
            Expanded(flex: 2, child: level(Text(city ?? '', style: quiet))),
          ],
        ],
      ),
    );
  }

  static String _ordinal(int number) {
    final teen = number % 100 >= 11 && number % 100 <= 13;
    return '$number${teen ? 'th' : switch (number % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        }}';
  }
}

/// A winner with photo, flag and name. It opens the player's page when there
/// is one.
class _WinnerLine extends ConsumerStatefulWidget {
  const _WinnerLine({required this.winner, required this.under});

  final PastWinner winner;
  final List<String> under;

  @override
  ConsumerState<_WinnerLine> createState() => _WinnerLineState();
}

class _WinnerLineState extends ConsumerState<_WinnerLine>
    with DeferredPointerStateMixin<_WinnerLine> {
  static const double _photo = 36;
  bool _hovered = false;

  String? _photoUrl(BuildContext context) {
    final winner = widget.winner;
    if (winner.hasMemorialPhoto) {
      return memorialPlayerPhotoUrl(
        playerName: winner.profileName ?? winner.name,
        sourceIdentity: winner.memorialIdentity,
      );
    }
    // Without a connection to our storage the placeholder stays.
    if (!winner.hasFidePhoto || !DesktopSupabaseInit.isInitialized) return null;
    final pixels = fidePhotoRenditionStep(
      (_photo * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    return supabase.Supabase.instance.client.storage
        .from('player-photos')
        .getPublicUrl(
          'fide/${winner.fideId}.jpg',
          transform: TransformOptions(width: pixels, height: pixels),
        );
  }

  Widget _picture(BuildContext context) {
    final winner = widget.winner;
    if (winner.isTeam) {
      return SizedBox(
        width: _photo,
        height: _photo,
        child: Center(
          child: FederationFlag(
            federation: winner.federation,
            width: _photo,
            height: 26,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
    }
    return PlayerInitialsAvatarCompact(
      photoUrl: _photoUrl(context),
      initials: getPlayerInitials(winner.profileName ?? winner.name),
      size: _photo,
      borderRadius: 8,
    );
  }

  void _open() {
    final winner = widget.winner;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: winner.profileName!,
        fideId: winner.fideId,
        title: winner.title,
        federation: winner.federation,
        memorialSourceIdentity: winner.memorialIdentity,
        memorialRouteId: winner.memorialRoute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final winner = widget.winner;
    final opens = winner.profileName != null;
    final line = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment:
            widget.under.length > 1
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
        children: [
          _picture(context),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (!winner.isTeam)
                      if (winner.federation case final federation?) ...[
                        FederationFlag(
                          federation: federation,
                          width: 18,
                          height: 13,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        const SizedBox(width: 7),
                      ],
                    Flexible(
                      child: Text(
                        winner.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.foreground,
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          decoration:
                              _hovered ? TextDecoration.underline : null,
                          decorationColor: colors.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
                for (final line in widget.under)
                  Text(
                    line,
                    style: TextStyle(
                      color: colors.secondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!opens) return MergeSemantics(child: line);
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: DesktopKeyboardAction(
          label: '${winner.name}, player page',
          focusRingRadius: 8,
          onPress: _open,
          child: line,
        ),
      ),
    );
  }
}

class _ShowAll extends StatefulWidget {
  const _ShowAll({required this.label, required this.onPress});

  final String label;
  final VoidCallback onPress;

  @override
  State<_ShowAll> createState() => _ShowAllState();
}

class _ShowAllState extends State<_ShowAll>
    with DeferredPointerStateMixin<_ShowAll> {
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
              height: 40,
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Text(
                  widget.label,
                  style: TextStyle(
                    color: colors.active,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    decoration: _hovered ? TextDecoration.underline : null,
                    decorationColor: colors.active,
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
