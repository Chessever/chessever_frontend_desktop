// The Smart Events row on Home: what each card says and offers. With
// SMART_EVENT_PREVIEW_DIR set it also writes a PNG of the row in each theme
// for design review:
//
//   SMART_EVENT_PREVIEW_DIR=/tmp/smart flutter test \
//     test/desktop/smart_event_card_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/state/smart_event_space_pins.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_card.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_shelf.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_plate.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _outDir = Platform.environment['SMART_EVENT_PREVIEW_DIR'];
const _shot = ValueKey('smart-event-shot');

Future<void> _loadFonts() async {
  final inter = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(
      rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
    );
  }
  await inter.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

GroupEventCardModel _event(
  String id, {
  int avg = 2600,
  TourEventCategory category = TourEventCategory.ongoing,
}) => GroupEventCardModel(
  id: id,
  title: 'Event $id',
  dates: 'Jun 1 - 2, 2026',
  maxAvgElo: avg,
  timeUntilStart: '',
  tourEventCategory: category,
  timeControl: 'Standard',
  startDate: DateTime.utc(2026, 6, 1),
  endDate: DateTime.utc(2026, 6, 2),
);

FilterPopupState _filter({
  Set<String> formats = const {},
  double min = kFilterMinElo,
}) => FilterPopupState(
  formatsAndStates: formats,
  eloRange: RangeValues(min, kFilterMaxElo),
);

SmartEventRequest _request({
  Set<String> formats = const {},
  double min = kFilterMinElo,
}) => smartEventRequestFromFilterState(_filter(formats: formats, min: min))!;

class _Favorites extends FavoriteEventsNotifier {
  _Favorites(this.rows);
  final List<FavoriteEvent> rows;

  @override
  Future<List<FavoriteEvent>> build() async => rows;
}

class _Pins extends SmartEventSpacePinsNotifier {
  _Pins(this.pins);
  final List<SmartEventSpacePin> pins;

  @override
  Future<List<SmartEventSpacePin>> build() async => pins;
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

FavoriteEvent _star(SmartEventRequest request) {
  final at = DateTime.utc(2026, 12, 1);
  return FavoriteEvent(
    id: request.favoriteEventId,
    userId: 'user-1',
    eventId: request.favoriteEventId,
    eventName: request.displayName,
    metadata: request.toFavoriteMetadata(),
    createdAt: at,
    updatedAt: at,
  );
}

SmartEventSpacePin _pin(SmartEventRequest request) => SmartEventSpacePin(
  targetId: request.criteriaKey,
  title: request.displayName,
  request: request,
);

/// Today's broadcasts: 27 classical (one live), 4 rapid, none blitz.
List<GroupEventCardModel> _members(SmartEventCriteria criteria) {
  if (criteria.formatsAndStates.contains('standard')) {
    return [
      for (var i = 0; i < 27; i++)
        _event('c$i', avg: 2400 + i, category: TourEventCategory.ongoing),
    ];
  }
  if (criteria.formatsAndStates.contains('rapid')) {
    return [
      _event('r0', avg: 2700, category: TourEventCategory.live),
      _event('r1', avg: 2650),
      _event('r2', avg: 2600),
      _event('r3', avg: 0),
    ];
  }
  return [_event('x0'), _event('x1')];
}

Future<void> _pump(
  WidgetTester tester, {
  FilterPopupState? applied,
  List<FavoriteEvent> stars = const [],
  List<SmartEventSpacePin> pins = const [],
  bool light = false,
  bool visitor = false,
  double width = 1240,
}) async {
  tester.view.physicalSize = Size(width, 180);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final colors = light ? ChessColors.light : ChessColors.dark;
  final base = light ? AppTheme.lightTheme : AppTheme.darkTheme;
  final family = FThemes.zinc.dark.typography.defaultFontFamily;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        webVisitorProvider.overrideWithValue(visitor),
        currentUserProvider.overrideWithValue(null),
        favoriteEventsProvider.overrideWith(() => _Favorites(stars)),
        smartEventSpacePinsProvider.overrideWith(() => _Pins(pins)),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        smartEventResolvedEventsProvider.overrideWith(
          (ref, criteria) async => _members(criteria),
        ),
        savedSmartEventSyncProvider.overrideWith(
          (ref, key) async => SmartSnapshotSyncOutcome.unchanged,
        ),
        if (applied != null)
          forYouAppliedFilterProvider.overrideWith((ref) => applied),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: family),
        ),
        home: Scaffold(
          backgroundColor: colors.background,
          body: DefaultTextStyle.merge(
            style: TextStyle(fontFamily: family),
            child: RepaintBoundary(
              key: _shot,
              child: ColoredBox(
                color: colors.background,
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: DesktopSmartEventShelf(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = _outDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Finder _card(String title) => find.ancestor(
  of: find.text(title),
  matching: find.byType(DesktopSmartEventCard),
);

bool _starred(WidgetTester tester, String title) =>
    tester
        .widget<DesktopStarIconButton>(
          find.descendant(
            of: _card(title),
            matching: find.byType(DesktopStarIconButton),
          ),
        )
        .selected;

void main() {
  setUpAll(_loadFonts);

  testWidgets('the filter draws an event-style card with a count and average', (
    tester,
  ) async {
    await _pump(tester, applied: _filter(formats: {'standard'}));

    expect(find.text('Classical Games'), findsOneWidget);
    expect(find.text('27 events · Ø 2413'), findsOneWidget);
    expect(find.text('Classical'), findsOneWidget);
    // The old caption is gone from the card.
    expect(find.text('From your Classical filter'), findsNothing);

    final card = _card('Classical Games');
    expect(tester.widget<DesktopSmartEventCard>(card).draft, isTrue);
    expect(
      tester.getSize(card),
      const Size(kSmartEventCardWidth, kSmartEventCardHeight),
    );
    expect(
      find.descendant(of: card, matching: find.byType(SmartEventPlate)),
      findsOneWidget,
    );
    expect(_starred(tester, 'Classical Games'), isFalse);
    // Only a draft can be hidden.
    expect(find.byTooltip('Hide this card'), findsNothing);
    expect(find.bySemanticsLabel('Hide this card'), findsOneWidget);
    await _capture(tester, 'draft_dark');
  });

  testWidgets('hiding the draft keeps the kept cards', (tester) async {
    final rapid = _request(formats: {'rapid'});
    await _pump(
      tester,
      applied: _filter(formats: {'standard'}),
      pins: [_pin(rapid)],
    );
    expect(find.byType(DesktopSmartEventCard), findsNWidgets(2));

    await tester.tap(find.bySemanticsLabel('Hide this card'));
    await tester.pump();

    expect(find.text('Classical Games'), findsNothing);
    expect(find.text('Rapid Games'), findsOneWidget);
  });

  testWidgets('a pin from the phone and a star share the row', (tester) async {
    final rapid = _request(formats: {'rapid'});
    final gm = _request(min: 2500);
    final superGm = _request(min: 2700, formats: {'standard'});
    final najdorf = SmartEventRequest.forOpening(
      GameEcoFilter.forCode('B90'),
      openingContext: SmartEventOpeningContext(
        hierarchyLabel: 'Sicilian Defense: Najdorf Variation',
        movePath: const [
          'e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6', //
        ],
        isAggregate: false,
      ),
    );
    await _pump(
      tester,
      applied: _filter(formats: {'standard'}),
      pins: [_pin(rapid), _pin(najdorf)],
      stars: [_star(rapid), _star(gm), _star(superGm)],
      width: 1720,
    );

    expect(find.byType(DesktopSmartEventCard), findsNWidgets(5));
    // Pinned on the phone and starred: one card, its star lit, live while a
    // member is live.
    expect(find.text('Rapid Games'), findsOneWidget);
    expect(_starred(tester, 'Rapid Games'), isTrue);
    expect(
      find.descendant(of: _card('Rapid Games'), matching: find.text('Live')),
      findsOneWidget,
    );
    expect(find.text('4 events · Ø 2650'), findsOneWidget);
    // Pinned only: on the row, unstarred.
    expect(_starred(tester, najdorf.displayName), isFalse);
    expect(find.text('ECO B90'), findsOneWidget);
    // A level names its floor and claims no number of events.
    expect(_starred(tester, 'GM Games'), isTrue);
    expect(find.text('Game average 2500+'), findsOneWidget);
    expect(find.text('Grandmaster level'), findsOneWidget);
    expect(find.text('Game average 2700+'), findsOneWidget);
    // Kept cards are not drafts: nothing to hide but the filter's own.
    expect(find.bySemanticsLabel('Hide this card'), findsOneWidget);
    await _capture(tester, 'row_dark');
  });

  testWidgets('kept criteria draw one card, never a draft beside it', (
    tester,
  ) async {
    final classical = _request(formats: {'standard'});
    await _pump(
      tester,
      applied: _filter(formats: {'standard'}),
      stars: [_star(classical)],
    );
    expect(find.byType(DesktopSmartEventCard), findsOneWidget);
    expect(
      tester.widget<DesktopSmartEventCard>(_card('Classical Games')).draft,
      isFalse,
    );
    expect(_starred(tester, 'Classical Games'), isTrue);
    expect(find.bySemanticsLabel('Hide this card'), findsNothing);
  });

  testWidgets('a visitor sees the draft and keeps nothing', (tester) async {
    final rapid = _request(formats: {'rapid'});
    await _pump(
      tester,
      applied: _filter(formats: {'standard'}),
      pins: [_pin(rapid)],
      stars: [_star(rapid)],
      visitor: true,
    );
    expect(find.byType(DesktopSmartEventCard), findsOneWidget);
    expect(find.text('Classical Games'), findsOneWidget);
  });

  testWidgets('the filter dialog previews the Smart Event it makes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final family = FThemes.zinc.dark.typography.defaultFontFamily;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [boardSettingsProviderNew.overrideWith(_BoardSettings.new)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          home: Scaffold(
            backgroundColor: ChessColors.dark.panel,
            body: DefaultTextStyle.merge(
              style: TextStyle(fontFamily: family),
              child: RepaintBoundary(
                key: _shot,
                child: ColoredBox(
                  color: ChessColors.dark.panel,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SmartEventFilterPreview(
                      request: _request(min: 2500, formats: {'rapid', 'live'}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        await precacheImage((element.widget as Image).image, element);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 200));

    // Two criteria besides the level: the name keeps to the level.
    expect(find.text('GM Games'), findsOneWidget);
    expect(find.text('Game average 2500+, rapid, live events'), findsOneWidget);
    await _capture(tester, 'filter_preview_dark');
  });

  testWidgets('nothing kept and no filter draws no row', (tester) async {
    await _pump(tester);
    expect(find.byType(DesktopSmartEventCard), findsNothing);
  });

  testWidgets('the row reads on the light theme', (tester) async {
    final rapid = _request(formats: {'rapid'});
    await _pump(
      tester,
      applied: _filter(formats: {'standard'}),
      pins: [_pin(rapid)],
      stars: [_star(rapid), _star(_request(min: 2500))],
      light: true,
    );
    expect(find.byType(DesktopSmartEventCard), findsNWidgets(3));
    await _capture(tester, 'row_light');
  });
}
