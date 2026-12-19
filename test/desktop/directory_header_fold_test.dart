import 'dart:convert';

import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/phone_screenshots.dart';

class _BotvinnikOff extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _FavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _BroadcastStorage extends GroupBroadcastLocalStorage {
  _BroadcastStorage({
    required super.ref,
    required super.category,
    required this.events,
  });
  final List<GroupBroadcast> events;
  @override
  Future<List<GroupBroadcast>> fetchGroupBroadcasts() async => events;
  @override
  Future<List<GroupBroadcast>> refresh() async => events;
}

class _LiveFirstStore implements TournamentLiveFirstStore {
  @override
  Future<bool?> read() async => false;

  @override
  Future<void> write(bool value) async {}
}

final _reveal = find.byKey(const ValueKey('collapsed-header-reveal'));

CollapsingHeaderPhase _phase(WidgetTester tester) =>
    CollapsingHeaderController.maybeOf(
      // The folded bar reads the same controller; a phone's has no title to
      // look it up from.
      tester.element(
        find.byType(CollapsedHeaderBar, skipOffstage: false).first,
      ),
    )?.phase ??
    CollapsingHeaderPhase.expanded;

Future<void> _mountDirectory(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final client = MockClient(
    (request) async => http.Response(
      jsonEncode({
        'groups': [
          {
            'title': 'Live',
            'cards': [
              for (var i = 0; i < 40; i++)
                {'slug': 'event-$i', 'title': 'Event $i', 'state': 'live'},
            ],
          },
        ],
        'nextPage': null,
      }),
      200,
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoriteEventsProvider.overrideWith(_FavoriteEvents.new),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(client),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CompactWebLayout(
            enabled: true,
            child: const DesktopEventsPane(tabId: 'directory'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('wide Events directory folds its filters into the periods', (
    tester,
  ) async {
    await _mountDirectory(tester, const Size(1280, 800));
    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(find.text('Major Events').hitTestable(), findsOneWidget);
    expect(_reveal, findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    expect(_reveal.hitTestable(), findsOneWidget);
    expect(find.text('Major Events').hitTestable(), findsNothing);
    expect(find.text('Upcoming').hitTestable(), findsOneWidget);

    // The bar's search drops the header over the list, field focused.
    await tester.tap(
      find.byKey(const ValueKey('collapsed-header-search')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.peeking);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);
    field.widget.focusNode.unfocus();
    await tester.pumpAndSettle();

    // Another period is a new list, which opens with the header shown.
    await tester.tap(find.text('Upcoming').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Major Events').hitTestable(), findsOneWidget);
    expect(_reveal, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone Events directory keeps the three lists while folded', (
    tester,
  ) async {
    await _mountDirectory(tester, const Size(390, 664));
    final headerTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    expect(find.text('Chess.com').hitTestable(), findsNothing);
    expect(find.text('Past').hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(CustomScrollView)).dy,
      lessThan(headerTop - 40),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(_reveal, findsNothing);
    expect(find.text('Chess.com').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the floating search brings a folded phone header back', (
    tester,
  ) async {
    await _mountDirectory(tester, const Size(390, 664));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    // A short scroll back up shows the floating actions again.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    final search = find.bySemanticsLabel('Search events');
    await tester.tap(search.hitTestable().first);
    await tester.pumpAndSettle();
    expect(_phase(tester), isNot(CollapsingHeaderPhase.collapsed));
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);
    expect(find.byType(EditableText).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone Current folds formats and actions, keeps the tabs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 760);
    addTearDown(tester.view.reset);
    final now = DateTime.now().toUtc();
    final events = [
      for (var i = 0; i < 30; i++)
        GroupBroadcast(
          id: 'event-$i',
          name: 'Event $i',
          createdAt: now,
          search: const [],
          dateStart: now.subtract(const Duration(days: 1)),
          dateEnd: now.add(const Duration(days: 2)),
          timeControl: 'Rapid',
        ),
    ];
    final container = ProviderContainer(
      overrides: [
        botvinnikEnabledProvider.overrideWith(_BotvinnikOff.new),
        groupBroadcastLocalStorage.overrideWith(
          (ref, category) =>
              _BroadcastStorage(ref: ref, category: category, events: events),
        ),
        liveGroupBroadcastIdsProvider.overrideWith(
          (_) => Stream.value(const <String>[]),
        ),
        tournamentLiveEventPrefetchProvider.overrideWith((_) {}),
        tournamentLiveFirstStoreProvider.overrideWithValue(_LiveFirstStore()),
        favoritePlayersProviderNew.overrideWith(_Favorites.new),
        favoriteEventsProvider.overrideWith(_FavoriteEvents.new),
        effectiveCountryProvider.overrideWithValue(const AsyncValue.loading()),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedGroupCategoryProvider.notifier).state =
        GroupEventCategory.current;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (_, child) => FTheme(data: FThemes.zinc.dark, child: child!),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const Scaffold(
                backgroundColor: kBackgroundColor,
                body: CompactWebLayout(
                  enabled: true,
                  child: TournamentsPane(tabId: 'events'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(find.text('Explore').hitTestable(), findsOneWidget);
    expect(find.text('Event 0'), findsOneWidget);

    await tester.drag(
      find.text('Event 1'),
      const Offset(0, -400),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.collapsed);
    expect(find.text('Explore').hitTestable(), findsNothing);
    expect(find.text('Classical').hitTestable(), findsNothing);
    expect(find.text('For You').hitTestable(), findsOneWidget);
    expect(find.text('Current').hitTestable(), findsOneWidget);

    // The reveal control drops the full header over the list.
    await tester.tap(_reveal.hitTestable());
    await tester.pumpAndSettle();
    expect(_phase(tester), CollapsingHeaderPhase.peeking);
    expect(find.text('Explore').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
