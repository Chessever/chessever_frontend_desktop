part of 'player_workspace_pane.dart';

/// Read only the same local game headers as Games. Opening a tournament
/// filters that source, even if no broadcast or public event exists for it.
class _PhonePrepEvents extends HookConsumerWidget {
  const _PhonePrepEvents({
    required this.source,
    required this.onSources,
    required this.onEvent,
  });

  final PlayerStatsSource source;
  final VoidCallback onSources;
  final ValueChanged<String> onEvent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = LocalDatabaseWorkspaceKey(
      source.path,
      revision: source.gameCount,
    );
    final provider = playerWorkspaceGamesSourceProvider(key);
    final state = ref.watch(provider);
    final catalog = state.valueOrNull;
    final events = useMemoized(() => _PrepTournament.group(catalog), [catalog]);
    if (state.isLoading) return const Center(child: DesktopSpinner());
    if (state.hasError) {
      return Center(
        child: DesktopDialogButton(
          label: 'Retry loading events',
          icon: Icons.refresh_rounded,
          onPress: () => ref.invalidate(provider),
        ),
      );
    }
    if (catalog == null || catalog.root.gameCount == 0) {
      return _PrepNeedsGames(onSources: onSources);
    }
    if (events.isEmpty) {
      return Center(
        child: Text(
          'No named tournaments',
          style: TextStyle(color: context.chessColors.secondary),
        ),
      );
    }

    final dates = MaterialLocalizations.of(context);
    return ListView.builder(
      key: PageStorageKey('archive-events:${source.path}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: events.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Text(
              'Tournaments (${events.length})',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }
        final event = events[index - 1];
        final radius = BorderRadius.circular(12);
        final detail = [
          playerSourceGameCountLabel(event.count),
          if (event.latest case final day?) dates.formatShortDate(day),
        ].join(' · ');
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DesktopTappable(
            onPress: () => onEvent(event.name),
            borderRadius: radius,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: context.chessColors.popup,
                borderRadius: radius,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.emoji_events_outlined,
                    color: context.chessColors.secondary,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          detail,
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.chessColors.secondary,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PrepTournament {
  _PrepTournament(this.name);
  final String name;
  int count = 0;
  DateTime? latest;

  static List<_PrepTournament> group(LocalChessSource? catalog) {
    if (catalog == null) return const [];
    final byName = <String, _PrepTournament>{};
    for (final game in catalog.games) {
      final name = phonePrepEventName(game);
      if (name == null) continue;
      final event = byName.putIfAbsent(
        name.toLowerCase(),
        () => _PrepTournament(name),
      );
      event.count++;
      final headers = game.game.metadata;
      final day = _date(headers['Date']) ?? _date(headers['UTCDate']);
      if (day != null && (event.latest == null || day.isAfter(event.latest!))) {
        event.latest = day;
      }
    }
    final undated = DateTime(0);
    return byName.values.toList()..sort((a, b) {
      final day = (b.latest ?? undated).compareTo(a.latest ?? undated);
      return day != 0 ? day : a.name.compareTo(b.name);
    });
  }

  static DateTime? _date(Object? value) {
    final raw = value?.toString().trim().replaceAll('.', '-');
    if (raw == null || raw.length != 10 || raw.startsWith('0000')) return null;
    final day = DateTime.tryParse(raw);
    // Reject partial PGN dates and fields that roll over into another month.
    return day != null && day.toIso8601String().startsWith(raw) ? day : null;
  }
}
