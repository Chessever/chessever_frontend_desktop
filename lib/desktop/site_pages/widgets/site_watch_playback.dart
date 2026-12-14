import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/broadcast_watch_provider.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Public Watch playback uses the same player and board cards as the workspace.
class SiteWatchPlayback extends HookConsumerWidget {
  const SiteWatchPlayback({
    super.key,
    required this.location,
    required this.onLink,
  });

  final BroadcastWatchLocation location;
  final SiteHrefHandler onLink;

  void _selectStream(String id) =>
      onLink(broadcastWatchPath((source: location.source, streamId: id)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = TickerMode.valuesOf(context).enabled;
    final visible = ref.watch(liveGameStreamingLifecycleProvider);
    final provider = broadcastWatchProvider(location.source);
    final result = ref.watch(provider);
    _poll(
      provider,
      ref,
      enabled: active && visible,
      interval: broadcastVideoStreamsRefreshInterval,
    );
    final permanent = switch (result.error) {
      BroadcastVideoStreamsException(:final permanent) => permanent,
      FormatException() => true,
      _ => false,
    };
    final data = permanent ? null : result.valueOrNull;
    if (data == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child:
            result.isLoading
                ? const Text('Loading video…', style: kSiteBodyStyle)
                : _WatchMessage(
                  message:
                      permanent
                          ? 'This video is no longer available.'
                          : 'Could not load this video.',
                  onAction: permanent ? null : () => ref.invalidate(provider),
                ),
      );
    }

    const platform =
        kIsWeb
            ? BroadcastVideoClientPlatform.web
            : BroadcastVideoClientPlatform.desktop;
    final streams = data.availableStreams(platform);
    final stream =
        streams.where((item) => item.id == location.streamId).firstOrNull;
    if (stream == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            const Text(
              'This video is unavailable here.',
              style: kSiteBodyStyle,
            ),
            for (final alternative in streams)
              DesktopDialogButton(
                label: alternative.label,
                onPress: () => _selectStream(alternative.id),
              ),
          ],
        ),
      );
    }

    final publication = stream.publication;
    final scheduled = DateTime.tryParse(publication?.scheduledStart ?? '');
    final providerUrl = Uri.tryParse(stream.url);
    final video = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        BroadcastVideoPanel(
          tourId: '',
          tournamentStorageId: '${location.source.scope}/${location.source.id}',
          clientPlatform: platform,
          active: active,
          maxPlayerHeight: 640,
          watch: (
            playlist: ResolvedBroadcastVideoStreams(
              streams: streams,
              source: data.playlist.source,
            ),
            streamId: stream.id,
            onSelect: (next) => _selectStream(next.id),
          ),
        ),
        if (publication?.sessionMismatch == true)
          const Text(
            'This channel has moved on to another broadcast. This session is no longer available.',
            style: kSiteBodyStyle,
          )
        else if (providerUrl != null &&
            providerUrl.scheme == 'https' &&
            providerUrl.userInfo.isEmpty &&
            !providerUrl.hasPort &&
            _providerHost(stream.provider, providerUrl.host))
          Align(
            alignment: Alignment.centerLeft,
            child: DesktopDialogButton(
              label: 'Open on ${stream.provider.displayName}',
              icon: FIcons.arrowUpRight,
              onPress: () => onLink(stream.url),
            ),
          ),
      ],
    );
    final boards = _WatchBoards(data: data, onLink: onLink);

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Semantics(
            header: true,
            child: Text(
              publication?.title ?? '${data.title} · ${stream.label}',
              style: const TextStyle(
                color: kWhiteColor,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (publication?.isLive == true)
            const Text('Video live', style: TextStyle(color: kPrimaryColor))
          else if (publication?.status == 'ended')
            const Text(
              'Broadcast ended. Replay availability depends on the provider.',
              style: kSiteBodyStyle,
            )
          else if (scheduled != null)
            Text(
              'Scheduled coverage · ${DateFormat.yMMMd().add_jm().format(scheduled.toLocal())}',
              style: kSiteBodyStyle,
            ),
          if (publication?.description case final description?)
            Text(description, style: kSiteBodyStyle),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 920) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 20,
                  children: [video, boards],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: [
                  Expanded(flex: 2, child: video),
                  Expanded(child: boards),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static bool _providerHost(BroadcastVideoProvider provider, String host) =>
      switch (provider) {
        BroadcastVideoProvider.youtube => const {
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
          'youtu.be',
        }.contains(host),
        BroadcastVideoProvider.twitch => const {
          'twitch.tv',
          'www.twitch.tv',
          'm.twitch.tv',
        }.contains(host),
        BroadcastVideoProvider.kick => const {
          'kick.com',
          'www.kick.com',
        }.contains(host),
      };
}

class _WatchBoards extends HookWidget {
  const _WatchBoards({required this.data, required this.onLink});

  final BroadcastWatchData data;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final picked = useState<String?>(null);
    final bound = data.boundRound;
    if (bound == null) {
      return _WatchMessage(
        message: 'This video has no associated round.',
        actionLabel: data.eventPath == null ? null : 'Open event',
        onAction: data.eventPath == null ? null : () => onLink(data.eventPath!),
      );
    }
    final round =
        data.rounds.where((round) => round.id == picked.value).firstOrNull ??
        bound;
    final labels = {
      for (final item in data.rounds)
        item.id:
            '${item.tourName} · ${item.name}${item.ongoing ? ' · Live' : ''}',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (data.rounds.length > 1)
          FSelect<String>.rich(
            key: ValueKey(('round-picker', round.id)),
            label: const Text('Choose round'),
            initialValue: round.id,
            format: (id) => labels[id] ?? 'Choose round',
            children: [
              for (final entry in labels.entries)
                FSelectItem(value: entry.key, title: Text(entry.value)),
            ],
            onChange: (id) => picked.value = id,
          ),
        _WatchRoundBoards(
          key: ValueKey(round.id),
          round: round,
          onLink: onLink,
        ),
      ],
    );
  }
}

class _WatchRoundBoards extends HookConsumerWidget {
  const _WatchRoundBoards({
    super.key,
    required this.round,
    required this.onLink,
  });

  final BroadcastWatchRound round;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = useState(0);
    final selected = useState<String?>(null);
    final provider = watchBoardsProvider((
      tourId: round.tourId,
      roundId: round.id,
      page: page.value,
    ));
    final result = ref.watch(provider);
    final visible = ref.watch(liveGameStreamingLifecycleProvider);
    _poll(
      provider,
      ref,
      enabled: round.ongoing && visible && TickerMode.valuesOf(context).enabled,
      interval: const Duration(seconds: 20),
    );
    final data = result.valueOrNull;
    if (data == null) {
      return result.isLoading
          ? const Text('Loading boards…', style: kSiteBodyStyle)
          : _WatchMessage(
            message: 'Could not load boards.',
            onAction: () => ref.invalidate(provider),
          );
    }
    final boards = data.boards;
    final index = boards.indexWhere(
      (entry) => entry.game.gameId == selected.value,
    );
    final featuredIndex = index < 0 ? 0 : index;
    final featured = boards.elementAtOrNull(featuredIndex);
    final gameUrl =
        featured == null ? null : buildDesktopGameShareUrl(game: featured.game);

    void changePage(int next) {
      selected.value = null;
      page.value = next;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          round.name,
          style: const TextStyle(
            color: kWhiteColor,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (featured == null)
          const Text(
            'No boards have been published for this round.',
            style: kSiteBodyStyle,
          )
        else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: LayoutBuilder(
                builder:
                    (context, constraints) => SizedBox(
                      width: constraints.maxWidth,
                      height: constraints.maxWidth + 76,
                      child: DesktopGameCard(
                        key: ValueKey(featured.game.gameId),
                        data: featured.card,
                        layout: DesktopCardLayout.grid,
                        onTap: gameUrl == null ? null : () => onLink(gameUrl),
                        allowStockfishFallback: false,
                      ),
                    ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopDialogButton(
                label: 'Previous board',
                icon: FIcons.chevronLeft,
                onPress:
                    featuredIndex > 0
                        ? () =>
                            selected.value =
                                boards[featuredIndex - 1].game.gameId
                        : page.value > 0
                        ? () => changePage(page.value - 1)
                        : null,
              ),
              DesktopDialogButton(
                label: 'Next board',
                icon: FIcons.chevronRight,
                onPress:
                    featuredIndex + 1 < boards.length
                        ? () =>
                            selected.value =
                                boards[featuredIndex + 1].game.gameId
                        : data.hasNext
                        ? () => changePage(page.value + 1)
                        : null,
              ),
              if (gameUrl != null)
                DesktopDialogButton(
                  label: 'Open board',
                  onPress: () => onLink(gameUrl),
                ),
            ],
          ),
          if (boards.length > 1)
            DesktopGameCardsFlow(
              layout: DesktopCardLayout.compact,
              embedded: true,
              itemCount: boards.length,
              itemBuilder: (context, i) {
                final board = boards[i];
                return DesktopGameCard(
                  key: ValueKey(board.game.gameId),
                  data: board.card,
                  layout: DesktopCardLayout.compact,
                  selected: i == featuredIndex,
                  allowStockfishFallback: false,
                  onTap: () => selected.value = board.game.gameId,
                );
              },
            ),
        ],
        if (page.value > 0 || data.hasNext)
          Wrap(
            spacing: 8,
            children: [
              if (page.value > 0)
                DesktopDialogButton(
                  label: 'Previous boards',
                  onPress: () => changePage(page.value - 1),
                ),
              if (data.hasNext)
                DesktopDialogButton(
                  label: 'More boards',
                  onPress: () => changePage(page.value + 1),
                ),
            ],
          ),
      ],
    );
  }
}

class _WatchMessage extends StatelessWidget {
  const _WatchMessage({required this.message, this.actionLabel, this.onAction});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(message, style: kSiteBodyStyle),
      if (onAction != null)
        DesktopDialogButton(
          label: actionLabel ?? 'Try again',
          onPress: onAction,
        ),
    ],
  );
}

void _poll<T>(
  AutoDisposeFutureProvider<T> provider,
  WidgetRef ref, {
  required bool enabled,
  required Duration interval,
}) {
  useEffect(() {
    if (!enabled) return null;
    final timer = Timer.periodic(interval, (_) {
      if (!ref.read(provider).isLoading) ref.invalidate(provider);
    });
    return timer.cancel;
  }, [provider, enabled, interval]);
}
