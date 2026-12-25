import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_directory_card.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/desktop/widgets/board_3d/board_3d_frame.dart';
import 'package:chessever/theme/app_theme.dart';

bool get eventGlobeSupported =>
    board3DFrameSupported && (kIsWeb || !isMacAppStore);

/// The place texts of events by their group id. Most cards carry none, and
/// their tours do, so opening the globe reads that one column for them.
final _groupPlacesProvider = FutureProvider.autoDispose
    .family<Map<String, List<String>>, String>((ref, ids) async {
      final rows = await Supabase.instance.client
          .from('tours')
          .select('group_broadcast_id, place:info->>location')
          .inFilter('group_broadcast_id', ids.split('\n'))
          .not('info->>location', 'is', null);
      final places = <String, List<String>>{};
      for (final row in rows) {
        final list = places[row['group_broadcast_id'] as String] ??= [];
        final place = row['place'] as String;
        if (!list.contains(place)) list.add(place);
      }
      return places;
    });

/// The events of the open list on a globe. Pressing a place shows its events
/// as the list's own cards; the list itself stays one press away.
class EventGlobe extends ConsumerStatefulWidget {
  const EventGlobe({
    super.key,
    required this.selection,
    required this.compact,
    required this.now,
    required this.onOpen,
    required this.onClose,
  });

  final EventDirectorySelection selection;
  final bool compact;
  final DateTime now;
  final ValueChanged<EventCardData> onOpen;
  final VoidCallback onClose;

  @override
  ConsumerState<EventGlobe> createState() => _EventGlobeState();
}

class _EventGlobeState extends ConsumerState<EventGlobe> {
  final _commands = StreamController<String>.broadcast();
  List<EventCardData> _cards = const [];
  bool _loaded = false;
  ({String name, Set<String> ids})? _place;
  bool _failed = false;

  // A page that cannot load says nothing at all.
  late final Timer _patience = Timer(const Duration(seconds: 15), () {
    if (mounted) setState(() => _failed = true);
  });

  @override
  void initState() {
    super.initState();
    _patience;
  }

  // Behind another tab it stays for a quick way back, then gives its memory
  // up and loads anew on return.
  Timer? _sleep;
  bool _asleep = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sleep?.cancel();
    if (TickerMode.valuesOf(context).enabled) {
      _asleep = false;
    } else {
      _sleep = Timer(const Duration(minutes: 1), () {
        if (!mounted) return;
        setState(() {
          _asleep = true;
          _place = null;
        });
      });
    }
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _patience.cancel();
    unawaited(_commands.close());
    super.dispose();
  }

  static String _id(EventCardData card) => '${card.slug}|${card.edition ?? ''}';

  void _onMessage(String text) {
    if (!mounted) return;
    final message = jsonDecode(text) as Map<String, dynamic>;
    switch (message['type']) {
      case 'ready':
        _patience.cancel();
      case 'place':
        setState(
          () =>
              _place = (
                name: message['name'] as String,
                ids: {...(message['ids'] as List).cast<String>()},
              ),
        );
      case 'clear':
        setState(() => _place = null);
      case 'escape':
        _place == null ? widget.onClose() : _clear();
      case 'error':
        setState(() => _failed = true);
    }
  }

  void _clear() {
    _commands.add('{"type":"clear"}');
    setState(() => _place = null);
  }

  /// Current also shows what is announced next, so tomorrow's great event is
  /// on the globe today.
  List<EventCardData> _read() {
    final s = widget.selection;
    final periods = [
      s,
      if (s.period == EventPeriod.current)
        (
          filter: s.filter,
          period: EventPeriod.upcoming,
          query: s.query,
          date: null,
          month: null,
          page: 0,
          series: s.series,
          leaderboard: false,
          year: null,
        ),
    ];
    final pages = [
      for (final period in periods)
        ref.watch(eventDirectoryPageProvider(period)).valueOrNull,
    ];
    _loaded = pages.first != null;
    if (!_loaded) return _cards;
    final cards = <String, EventCardData>{};
    for (final page in pages) {
      if (page == null) continue;
      for (final card in page.groups.values.expand((cards) => cards)) {
        cards[_id(card)] ??= card;
      }
    }
    return cards.values.toList(growable: false);
  }

  /// The globe page works out the rest: the place, the star, the wording.
  String _message(List<EventCardData> cards, Map<String, List<String>> places) {
    final live = ref.watch(liveEventIdsProvider);
    return jsonEncode({
      'type': 'events',
      'theme': context.chessColors.isLight ? 'light' : 'dark',
      'still': MediaQuery.disableAnimationsOf(context),
      'events': [
        for (final card in cards)
          {
            'id': _id(card),
            'title': card.title,
            'state': card.isLiveAmong(live) ? 'live' : card.state,
            'from': card.nextRoundAt ?? card.startsAt ?? card.start,
            'pinned': card.pinnedAt != null,
            'elo': card.maxAvgElo,
            'places': [
              if (card.location case final place?) place,
              if (card.venue case final place?) place,
              for (final id in card.groupIds) ...?places[id],
            ],
          },
      ],
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_asleep) return const SizedBox.expand();
    if (_failed) {
      return Center(
        child: Text(
          'The globe cannot be shown on this device.',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 15),
        ),
      );
    }
    final cards = _cards = _read();
    final ids =
        {
            for (final card in cards)
              if (card.location == null) ...card.groupIds,
          }.toList()
          ..sort();
    final places =
        ids.isEmpty
            ? const AsyncData(<String, List<String>>{})
            : ref.watch(_groupPlacesProvider(ids.join('\n')));
    // Send the events once their places are known, or without them if that
    // read failed: those events then stand under "no city yet".
    final message =
        !_loaded || (places.isLoading && !places.hasValue)
            ? ''
            : _message(cards, places.valueOrNull ?? const {});
    final chosen = [
      if (_place case final place?)
        // In the globe's order: the star first, then what is live.
        for (final id in place.ids)
          for (final card in cards)
            if (_id(card) == id) card,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        Board3DFrame(
          page: FramedPage.eventsGlobe,
          stateMessage: message,
          commands: _commands.stream,
          onMessage: _onMessage,
          interactive: true,
        ),
        if (chosen.isNotEmpty)
          Align(
            alignment:
                widget.compact ? Alignment.bottomCenter : Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _cardsFor(context, chosen),
            ),
          ),
      ],
    );
  }

  Widget _cardsFor(BuildContext context, List<EventCardData> cards) {
    final live = ref.watch(liveEventIdsProvider);
    final one = cards.length == 1 && !widget.compact;
    return LayoutBuilder(
      builder: (context, box) {
        final width = widget.compact ? box.maxWidth : box.maxWidth * .3;
        return board3DControlShield(
          SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: box.maxHeight * (widget.compact ? .46 : 1),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: cards.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder:
                    (context, index) => EventDirectoryCard(
                      card: cards[index],
                      live: cards[index].isLiveAmong(live),
                      compact: true,
                      posterWidth: one ? width : null,
                      now: widget.now,
                      onOpen: () => widget.onOpen(cards[index]),
                    ),
              ),
            ),
          ),
        );
      },
    );
  }
}
