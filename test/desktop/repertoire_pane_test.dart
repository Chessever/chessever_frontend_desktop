import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/collections_fakes.dart';

const _account = 'user-1';

final _user = AppUser(id: _account, createdAt: DateTime.utc(2026));

RepertoireOpening get _najdorf =>
    RepertoireOpening.fromJson({
      'eco': 'B90',
      'label': 'Sicilian Najdorf',
      'moves': [
        'e4',
        'c5',
        'Nf3',
        'd6',
        'd4',
        'cxd4',
        'Nxd4',
        'Nf6',
        'Nc3',
        'a6',
      ],
      'aggregate': false,
    })!;

RepertoirePosition get _carlsbad =>
    RepertoirePosition.fromJson({
      'fen':
          repertoireLineEnd([
            'd4',
            'd5',
            'c4',
            'e6',
            'Nc3',
            'Nf6',
            'cxd5',
            'exd5',
          ])!.fen,
      'title': 'Carlsbad',
      'moves': ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'],
    })!;

RepertoirePosition get _iqp =>
    RepertoirePosition.fromJson({
      'fen': repertoireLineEnd(['d4', 'd5', 'c4', 'e6', 'Nc3', 'c5'])!.fen,
      'title': 'My IQP',
      'moves': ['d4', 'd5', 'c4', 'e6', 'Nc3', 'c5'],
    })!;

/// A feed that answers at once with no game: the pane's own layout is what
/// these tests read.
class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) {
    _feedReads++;
    return const RepertoireFeedState(loaded: true);
  }
}

/// How many Repertoire feeds were built: a locked feed reads no game.
int _feedReads = 0;

const _locked = 'Games in Repertoire are Premium';

/// The lock on one saved row.
Finder _rowLock(String id) => find.descendant(
  of: find.byKey(ValueKey('repertoire_row:$id')),
  matching: find.byIcon(Icons.lock_outline_rounded),
);

Future<SharedPreferences> _prefs({
  List<RepertoireOpening> openings = const [],
  List<RepertoirePosition> positions = const [],
}) async {
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  await prefs.setString(
    repertoireOpeningsStorageKey(_account),
    RepertoireState(openings: openings).encode(),
  );
  await prefs.setString(
    repertoirePositionsStorageKey(_account),
    encodeRepertoirePositions(positions),
  );
  return prefs;
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Size size,
  bool premium = false,
  bool rewarded = false,
  RepertoireFocusRequest? focus,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(_user),
      subscriptionProvider.overrideWith(
        (ref) =>
            FakeSubscription(premium ? premiumSubscription : freeSubscription),
      ),
      if (rewarded) repertoireOpeningAccessProvider.overrideWithValue(true),
      repertoireFeedProvider.overrideWith(_EmptyFeed.new),
    ],
  );
  addTearDown(container.dispose);
  if (focus != null) {
    container.read(repertoireFocusRequestProvider.notifier).state = focus;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return FTheme(
              data: FThemes.zinc.dark,
              child: FToaster(
                child: const Scaffold(body: RepertoirePane(tabId: 'tab')),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return container;
}

Future<void> _showSaved(WidgetTester tester) async {
  await tester.tap(find.text('Saved').hitTestable().first);
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _feedReads = 0;
  });

  testWidgets(
    'wide: a free reader lands on the locked note; every row is locked',
    (tester) async {
      await _prefs(openings: [_najdorf], positions: [_iqp]);
      await _pump(tester, size: const Size(1400, 900));

      // Trello #1529: no landing on a saved position's games any more.
      expect(find.text(_locked), findsOneWidget);
      expect(find.text('View plans'), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      expect(_feedReads, 0);
      await _showSaved(tester);
      expect(
        find.bySemanticsLabel('All games in your repertoire'),
        findsOneWidget,
      );
      expect(find.text('Openings'), findsOneWidget);
      expect(find.text('Positions'), findsOneWidget);
      expect(
        find.textContaining('2 of $freeRepertoireEntries free'),
        findsOneWidget,
      );
      expect(_rowLock(_najdorf.id), findsOneWidget);
      expect(_rowLock(_iqp.id), findsOneWidget);

      // The opening and the position ask for Premium, inline.
      await tester.tap(find.text('Sicilian Najdorf'));
      await tester.pumpAndSettle();
      expect(find.text(_locked), findsOneWidget);
      // The opening's name, code and where its line stops.
      expect(find.text('B90 · After 5...a6'), findsWidgets);

      await _showSaved(tester);
      await tester.tap(find.text('My IQP'));
      await tester.pumpAndSettle();
      expect(find.text(_locked), findsOneWidget);
      expect(find.text('View plans'), findsOneWidget);
      expect(find.text('No recent games here yet.'), findsNothing);
      expect(find.text('Every game that reached this position'), findsNothing);
      expect(_feedReads, 0);
    },
  );

  testWidgets('save several positions and return to the filtered Saved tab', (
    tester,
  ) async {
    await _prefs(positions: [_iqp]);
    final container = await _pump(
      tester,
      size: const Size(1280, 860),
      premium: true,
    );
    await _showSaved(tester);
    await tester.enterText(find.byType(EditableText).last, 'IQP');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add position…'));
    await tester.pumpAndSettle();

    Finder field(String suffix) => find.descendant(
      of: find.byKey(ValueKey('repertoire-position-$suffix')),
      matching: find.byType(EditableText),
    );
    final save = find.byKey(const ValueKey('repertoire-save-position'));
    await tester.enterText(field('fen'), '1.e4 c5');
    await tester.enterText(field('title'), 'My first position');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Position added'), findsOneWidget);
    expect(find.text('1.e4'), findsWidgets);
    expect(find.text('My first position'), findsNothing);
    await tester.enterText(field('fen'), '1.e4 c5 2.Nf3');
    await tester.pumpAndSettle();
    expect(find.text('Position added'), findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Position added'), findsOneWidget);
    final positions = container.read(repertoirePositionsProvider(_account));
    expect(positions, hasLength(3));
    expect(positions[1].title, 'My first position');
    expect(positions.last.title, isNot('My first position'));
    expect(positions.last.moves, ['e4', 'c5', 'Nf3']);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Add a position'), findsNothing);
    expect(find.text('Saved lines'), findsWidgets);
    expect(find.text('IQP'), findsOneWidget);
    expect(find.text('My IQP'), findsWidgets);
  });

  testWidgets('Undo after deleting every saved line restores the Games tab', (
    tester,
  ) async {
    await _prefs(positions: [_iqp, _carlsbad]);
    await _pump(tester, size: const Size(1400, 900), premium: true);
    await _showSaved(tester);
    for (final key in [
      'repertoire_select',
      'repertoire_select_all',
      'repertoire_remove_checked',
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Saved lines'), findsNothing);
    expect(
      find.text('No recent games in your repertoire yet.'),
      findsOneWidget,
    );
    expect(find.text('Newest first'), findsOneWidget);
    await _showSaved(tester);
    expect(find.text('My IQP'), findsOneWidget);
    expect(find.text('Carlsbad'), findsOneWidget);
  });

  testWidgets('Remove asks first, then removes with Undo', (tester) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    final container = await _pump(
      tester,
      size: const Size(1400, 900),
      focus: RepertoireFocusRequest(positionKey: _iqp.id),
    );
    await tester.pump();

    // A free reader keeps Remove on a locked position.
    expect(find.text(_locked), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove from Repertoire?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(container.read(repertoirePositionsProvider(_account)), isEmpty);
    expect(find.text('Position removed'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(
      container.read(repertoirePositionsProvider(_account)).single.title,
      'My IQP',
    );
  });

  test('a mixed removal names both kinds', () {
    expect(
      repertoireRemovedMessage(openings: 2, positions: 0),
      '2 openings removed',
    );
    expect(
      repertoireRemovedMessage(openings: 1, positions: 3),
      '1 opening and 3 positions removed',
    );
  });

  test('every match the pane keys a feed by is stable', () {
    expect(
      RepertoireFeedKey(_najdorf.match, const RepertoireFeedFilter()),
      RepertoireFeedKey(_najdorf.match, const RepertoireFeedFilter()),
    );
    expect(RepertoireMatch.empty.isEmpty, isTrue);
  });
}
