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

/// The place texts of [cards], by the card's own key (its broadcast group, or
/// the tour its address names). Calendar entries carry their place; broadcasts
/// carry none, and their tours do.
typedef _PlaceKeys = ({String groups, String slugs, String ids});

final _tourId = RegExp(r'~([A-Za-z0-9]{8})$');

final _placesProvider = FutureProvider.autoDispose
    .family<Map<String, List<String>>, _PlaceKeys>((ref, keys) async {
      final places = <String, List<String>>{};
      Future<void> read(String column, List<String> keys) async {
        final rows = await Supabase.instance.client
            .from('tours')
            .select('$column, place:info->>location')
            .inFilter(column, keys)
            .not('info->>location', 'is', null);
        for (final row in rows) {
          final list = places['$column ${row[column]}'] ??= [];
          final place = row['place'] as String;
          if (!list.contains(place)) list.add(place);
        }
      }

      // The keys travel in the address, so a long list goes in parts.
      Iterable<Future<void>> all(String column, String joined) sync* {
        final keys = joined.isEmpty ? const <String>[] : joined.split('\n');
        for (var i = 0; i < keys.length; i += 60) {
          yield read(column, keys.skip(i).take(60).toList());
        }
      }

      await Future.wait([
        ...all('group_broadcast_id', keys.groups),
        ...all('slug', keys.slugs),
        ...all('id', keys.ids),
      ]);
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
  Map<String, List<String>> _places = const {};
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

  /// The list shows its pages as the reader scrolls; a map with only the
  /// first one would hide most events. So the rest is read while the globe is
  /// open, a few pages at a time.
  static const _together = 4;

  /// Past goes back for years: enough pages for the latest few hundred.
  static const _pastPages = 12;
  static const _mostPages = 60;

  final List<EventCardData> _rest = [];
  Object? _restOf;
  EventDirectorySelection? _restFor;
  bool _loading = false;
  bool _incomplete = false;

  EventDirectorySelection _page(
    EventDirectorySelection s, {
    EventPeriod? period,
    int page = 0,
  }) => (
    filter: s.filter,
    period: period ?? s.period,
    query: s.query,
    date: period == null ? s.date : null,
    month: period == null ? s.month : null,
    page: page,
    series: s.series,
    leaderboard: false,
    year: period == null ? s.year : null,
  );

  static Iterable<EventCardData> _cardsOf(EventDirectoryPage page) =>
      page.groups.values.expand((cards) => cards);

  Future<void> _loadRest(EventDirectorySelection s, int? next) async {
    final of = _restOf = Object();
    bool stale() => !mounted || !identical(_restOf, of);
    setState(() {
      _rest.clear();
      _loading = true;
      _incomplete = false;
    });
    final reader = ref.read(desktopEventsReaderProvider);
    Future<EventDirectoryPage?> read(EventDirectorySelection page) async {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          return await reader.directory(page);
        } catch (_) {
          if (stale()) return null;
        }
      }
      return null;
    }

    // [until] ends the reading once a page starts later than that.
    Future<void> all(
      EventPeriod? period,
      int? from,
      int last, {
      DateTime? until,
    }) async {
      var page = from;
      while (page != null && !stale()) {
        if (page >= last) {
          _incomplete = true;
          return;
        }
        final first = page;
        final pages = await Future.wait([
          for (var i = first; i < first + _together && i < last; i++)
            read(_page(s, period: period, page: i)),
        ]);
        if (stale()) return;
        page = null;
        for (final (index, found) in pages.indexed) {
          if (found == null) {
            _incomplete = true;
            break;
          }
          final cards = _cardsOf(found);
          _rest.addAll(
            until == null
                ? cards
                : cards.where(
                  (card) => !(_start(card)?.isAfter(until) ?? true),
                ),
          );
          page = found.nextPage == null ? null : first + index + 1;
          if (found.nextPage == null) break;
          if (until != null &&
              // Pinned events lead the first page whenever they start.
              cards.any(
                (card) =>
                    card.pinnedAt == null &&
                    (_start(card)?.isAfter(until) ?? false),
              )) {
            page = null;
            break;
          }
        }
        setState(() {});
      }
    }

    final past = s.period == EventPeriod.past;
    await Future.wait([
      all(null, next, past ? _pastPages : _mostPages),
      // Current also shows what starts within a week, so tomorrow's great
      // event is on the globe today.
      if (s.period == EventPeriod.current)
        all(
          EventPeriod.upcoming,
          0,
          _mostPages,
          until: widget.now.add(const Duration(days: 7)),
        ),
    ]);
    if (!stale()) setState(() => _loading = false);
  }

  static DateTime? _start(EventCardData card) =>
      DateTime.tryParse(card.startsAt ?? card.start ?? '');

  List<EventCardData> _read() {
    final page = ref.watch(eventDirectoryPageProvider(widget.selection));
    final first = page.valueOrNull;
    _loaded = first != null;
    if (first == null) return _cards;
    if (_restFor != widget.selection) {
      _restFor = widget.selection;
      _rest.clear();
      _loading = true;
      final selection = widget.selection;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.selection == selection) {
          unawaited(_loadRest(selection, first.nextPage));
        }
      });
    }
    final cards = <String, EventCardData>{};
    for (final card in _cardsOf(first).followedBy(_rest)) {
      cards[_id(card)] ??= card;
    }
    return cards.values.toList(growable: false);
  }

  /// Where the places of [card]'s own tours are kept: a tour named in its
  /// address says more than its group, which can cover several cities.
  static List<String> _keys(EventCardData card) {
    if (_tourId.firstMatch(card.slug)?[1] case final id?) return ['id $id'];
    if (card.groupIds.isNotEmpty) {
      return [for (final id in card.groupIds) 'group_broadcast_id $id'];
    }
    return card.slug.contains('~') ? const [] : ['slug ${card.slug}'];
  }

  static _PlaceKeys _placeKeys(List<EventCardData> cards) {
    final keys = <String, Set<String>>{};
    for (final card in cards) {
      for (final key in _keys(card)) {
        final split = key.indexOf(' ');
        (keys[key.substring(0, split)] ??= {}).add(key.substring(split + 1));
      }
    }
    String joined(String column) =>
        ((keys[column] ?? const {}).toList()..sort()).join('\n');
    return (
      groups: joined('group_broadcast_id'),
      slugs: joined('slug'),
      ids: joined('id'),
    );
  }

  /// The globe page works out the rest: the place, the star, the wording.
  String _message(List<EventCardData> cards, Map<String, List<String>> places) {
    final live = ref.watch(liveEventIdsProvider);
    return jsonEncode({
      'type': 'events',
      'theme': context.chessColors.isLight ? 'light' : 'dark',
      'still': MediaQuery.disableAnimationsOf(context),
      'note':
          _loading
              ? 'Loading more…'
              : !_incomplete
              ? ''
              : widget.selection.period == EventPeriod.past
              ? 'The latest ${cards.length}'
              : 'Not all could be loaded',
      'events': [
        for (final card in cards)
          {
            'id': _id(card),
            'title': card.title,
            'state': card.isLiveAmong(live) ? 'live' : card.state,
            'from': card.nextRoundAt ?? card.startsAt ?? card.start,
            'pinned': card.pinnedAt != null,
            'elo': card.maxAvgElo,
            'places': {
              if (card.location case final place?) place,
              if (card.venue case final place?) place,
              for (final key in _keys(card)) ...?places[key],
            }.toList(growable: false),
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
    final keys = _placeKeys(cards);
    final places = ref.watch(_placesProvider(keys));
    // While more pages arrive, the places already read stay on the map.
    if (places.valueOrNull case final read?) _places = {..._places, ...read};
    // Send the events once their places are known, or without them if that
    // read failed: those events then stand under "Place not announced".
    final message =
        !_loaded || (_places.isEmpty && places.isLoading)
            ? ''
            : _message(cards, _places);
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
