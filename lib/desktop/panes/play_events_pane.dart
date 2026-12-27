import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/widgets/desktop_friendly_state.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/desktop/services/play/play_tournament_history_repository.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_models.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/play_forui_styles.dart';
import 'package:chessever/desktop/widgets/play_setup_layout.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

class PlayEventsPane extends ConsumerWidget {
  const PlayEventsPane({super.key, this.web = kIsWeb});

  /// The error last sent to [ErrorReporter]. The error state rebuilds on
  /// every resize or account change; one failure is one report.
  static Object? _lastReportedError;

  static void _reportOnce(Object error, StackTrace stackTrace) {
    if (identical(error, _lastReportedError)) return;
    _lastReportedError = error;
    ErrorReporter.report(
      error,
      stackTrace: stackTrace,
      tag: 'web.play_events.load',
    );
  }

  /// Whether this is the browser build; tests set it to draw the web states.
  final bool web;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eventsAsync = ref.watch(playedTournamentEventsProvider);
    final visitor = ref.watch(webVisitorProvider);
    void retry() => ref.invalidate(playedTournamentEventsProvider);
    return FTheme(
      data: context.chessColors.forui,
      child: eventsAsync.when(
        loading:
            () => Center(
              child: DesktopSpinner(color: context.chessColors.accent),
            ),
        error: (error, stackTrace) {
          // The browser keeps played events in local storage that may not
          // open (private mode, blocked site data, the storage module not
          // loading). A visitor has played nothing worth an error, and no
          // one is helped by the exception text: it goes to the reporter.
          if (!web) {
            return _EventsError(
              message: 'Events could not load: $error',
              onRetry: retry,
            );
          }
          _reportOnce(error, stackTrace);
          if (visitor) return const _EmptyEvents(visitor: true);
          return DesktopFriendlyState(
            icon: Icons.event_busy_outlined,
            title: "Your events couldn't be opened",
            message:
                "Played events are kept in this browser's storage, which "
                "didn't open just now. Try again, or reload the page.",
            primaryAction: DesktopFriendlyAction(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPress: retry,
            ),
          );
        },
        data:
            (events) =>
                events.isEmpty
                    ? _EmptyEvents(visitor: visitor)
                    : _EventsBody(events: events),
      ),
    );
  }
}

class _EventsBody extends StatelessWidget {
  const _EventsBody({required this.events});

  final List<PlayedTournamentEvent> events;

  @override
  Widget build(BuildContext context) {
    // The same frame as the setup faces, so switching tabs moves nothing;
    // the list spans the pane and shows no scrollbar, only an arrow where
    // there is more.
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = playPaneHorizontalInset(constraints.maxWidth);
        return ScrollEdgeArrows(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(inset, kPlayPaneTopInset, inset, 40),
            itemCount: events.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) => _EventCard(event: events[index]),
          ),
        );
      },
    );
  }
}

class _EmptyEvents extends StatelessWidget {
  const _EmptyEvents({this.visitor = false});

  /// A signed-out browser visitor: the line invites them to play.
  final bool visitor;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_available_outlined,
              color: context.chessColors.hint,
              size: 56,
            ),
            const SizedBox(height: 14),
            Text(
              'No events played yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              visitor
                  ? 'Start a game or create a tournament from the tabs above. '
                      'Your events will be listed here.'
                  : 'Created tournaments will appear here with their local event records.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.hint,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventsError extends StatelessWidget {
  const _EventsError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 420,
        padding: const EdgeInsets.all(18),
        decoration: _panelDecoration(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message, style: TextStyle(color: context.chessColors.error)),
            const SizedBox(height: 14),
            FButton(
              style: playPrimaryActionButtonStyle(context),
              prefix: const Icon(Icons.refresh_rounded),
              onPress: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event});

  final PlayedTournamentEvent event;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (event.status) {
      PlayedTournamentStatus.running => context.chessColors.accent,
      PlayedTournamentStatus.stopped => context.chessColors.muted,
      PlayedTournamentStatus.aborted => context.chessColors.error,
      PlayedTournamentStatus.completed => context.chessColors.secondary,
    };
    return FButton.raw(
      onPress: () => _showEventDetails(context, event),
      style: _eventCardButtonStyle(context, statusColor),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                border: Border.all(color: statusColor.withValues(alpha: 0.42)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.emoji_events_outlined, color: statusColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          event.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _StatusPill(
                        label: event.status.label,
                        color: statusColor,
                        live: event.status == PlayedTournamentStatus.running,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    [
                      event.format.displayName,
                      '${event.participantCount} players',
                      '${event.finishedGameCount}/${event.gameCount} games',
                      _formatDate(event.updatedAt),
                    ].join(' · '),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.hint,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            _EventScore(event: event),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: context.chessColors.hint,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showEventDetails(
  BuildContext context,
  PlayedTournamentEvent event,
) {
  final statusColor = switch (event.status) {
    PlayedTournamentStatus.running => context.chessColors.accent,
    PlayedTournamentStatus.stopped => context.chessColors.muted,
    PlayedTournamentStatus.aborted => context.chessColors.error,
    PlayedTournamentStatus.completed => context.chessColors.secondary,
  };
  return showDesktopFDialog<void>(
    context: context,
    builder:
        (ctx, _, animation) => FDialog(
          animation: animation,
          direction: Axis.horizontal,
          title: Text(event.title),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StatusPill(
                label: event.status.label,
                color: statusColor,
                live: event.status == PlayedTournamentStatus.running,
              ),
              const SizedBox(height: 14),
              _EventDetailRow('Format', event.format.displayName),
              _EventDetailRow('Players', '${event.participantCount}'),
              _EventDetailRow(
                'Games',
                '${event.finishedGameCount}/${event.gameCount} finished',
              ),
              _EventDetailRow(
                'Your score',
                event.hasUserGames
                    ? '${event.userScore.toStringAsFixed(event.userScore == event.userScore.truncate() ? 0 : 1)} / ${event.userGameCount}'
                    : 'Spectated',
              ),
              _EventDetailRow('Updated', _formatDate(event.updatedAt)),
            ],
          ),
          actions: [
            FButton(
              style: playPrimaryActionButtonStyle(context),
              prefix: const Icon(Icons.check_rounded),
              onPress: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
  );
}

class _EventDetailRow extends StatelessWidget {
  const _EventDetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: TextStyle(color: context.chessColors.hint, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    this.live = false,
  });

  final String label;
  final Color color;

  /// A running event wears the shared Live indicator.
  final bool live;

  @override
  Widget build(BuildContext context) {
    if (live) return const LiveIndicator.chip();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.38)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _EventScore extends StatelessWidget {
  const _EventScore({required this.event});

  final PlayedTournamentEvent event;

  @override
  Widget build(BuildContext context) {
    if (!event.hasUserGames) {
      return SizedBox(
        width: 110,
        child: Text(
          'Spectated',
          textAlign: TextAlign.right,
          style: TextStyle(color: context.chessColors.hint, fontSize: 12),
        ),
      );
    }
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            event.userScore.toStringAsFixed(
              event.userScore == event.userScore.truncate() ? 0 : 1,
            ),
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '${event.userFinishedGameCount}/${event.userGameCount} played',
            style: TextStyle(color: context.chessColors.hint, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _panelDecoration(BuildContext context) {
  return BoxDecoration(
    color: context.chessColors.panel,
    border: Border.all(color: context.chessColors.divider),
    borderRadius: BorderRadius.circular(8),
  );
}

FBaseButtonStyle Function(FButtonStyle style) _eventCardButtonStyle(
  BuildContext context,
  Color accent,
) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color: context.chessColors.hover,
          border: Border.all(color: accent.withValues(alpha: 0.58)),
          borderRadius: BorderRadius.circular(8),
        ),
        WidgetState.any: _panelDecoration(context),
      }),
      contentStyle: (content) => content.copyWith(padding: EdgeInsets.zero),
    ),
  );
}

String _formatDate(DateTime value) {
  final local = value.toLocal();
  return '${local.month}/${local.day}/${local.year}';
}
