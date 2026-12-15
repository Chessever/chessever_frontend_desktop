import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart'
    show PlayerSourceMark;
import 'package:chessever/desktop/widgets/phone_profile_sources.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart';
import 'package:chessever/theme/app_theme.dart';

import 'support/phone_screenshots.dart';

PlayerStatsSource _source(
  String path,
  PlayerWorkspaceSource kind,
  String label,
  int count,
) => PlayerStatsSource(
  path: path,
  kind: kind,
  label: label,
  gameCount: count,
  accent: kPrimaryColor,
);

final _all = _source('all', PlayerWorkspaceSource.combined, 'All', 1204);
final _public = _source(
  'public',
  PlayerWorkspaceSource.chessever,
  'ChessEver',
  0,
);
final _online = _source(
  'account',
  PlayerWorkspaceSource.chesscom,
  '@kai',
  1203,
);
final _file = _source('import', PlayerWorkspaceSource.manual, 'Summer open', 1);
final _sources = [_all, _online, _public, _file];

Finder _tab(String path) => find.byKey(ValueKey('player-source-$path'));
final _manage = find.byKey(const ValueKey('profile-source-manage'));
final _seat = find.byKey(const ValueKey('source-seat'));
final _strip = find.byKey(const ValueKey('source-strip'));
final _caption = find.byKey(const ValueKey('source-caption'));

Future<void> _show(
  WidgetTester tester,
  String path, {
  double width = 390,
  double scale = 1,
  bool collapsed = false,
  List<PlayerStatsSource>? sources,
  ValueChanged<String>? select,
  VoidCallback? manage,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 760);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: kBackgroundColor,
        body: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 760),
            textScaler: TextScaler.linear(scale),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PhoneProfileSources(
              sources: sources ?? _sources,
              selectedPath: path,
              onSelect: select ?? (_) {},
              onManage: manage ?? () {},
              collapsed: collapsed,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadPhoneFonts);

  testWidgets(
    'a mark per platform, All and Manage fit without horizontal scrolling',
    (tester) async {
      final selections = <String>[];
      var managed = 0;
      await _show(
        tester,
        'all',
        width: 320,
        select: selections.add,
        manage: () => managed++,
      );
      expect(find.text('All'), findsOneWidget);
      expect(find.byType(PlayerSourceMark), findsNWidgets(3));
      expect(find.text('@kai'), findsNothing);
      expect(find.text('Summer open'), findsNothing);
      expect(
        find.textContaining(
          'All sources · Chess.com, ChessEver, Manual PGN · 1,204 games',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _strip, matching: find.byType(Scrollable)),
        findsNothing,
      );
      expect(tester.getSize(find.byType(PhoneProfileSources)).height, 64);
      expect(tester.getCenter(_seat), tester.getCenter(_tab('all')));
      await tester.tap(_tab('all'));
      await tester.tap(_tab('account'));
      await tester.tap(_manage);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(selections, ['account']);
      expect(managed, 1);
    },
  );

  testWidgets(
    'caption follows selection and collapses without shifting the marks',
    (tester) async {
      await _show(tester, 'account');
      expect(find.text('@kai · Chess.com · 1,203 games'), findsOneWidget);
      await _show(tester, 'import');
      expect(find.text('Summer open · PGN file · 1 game'), findsOneWidget);
      final rect = tester.getRect(_strip);
      await _show(tester, 'import', collapsed: true);
      expect(_caption, findsNothing);
      expect(tester.getRect(_strip), rect);
      expect(tester.getSize(find.byType(PhoneProfileSources)).height, 40);
      await _show(tester, 'public');
      expect(find.text('ChessEver database'), findsOneWidget);
      expect(tester.getCenter(_seat), tester.getCenter(_tab('public')));
    },
  );

  testWidgets(
    'one virtual source needs no All segment or synthetic game count',
    (tester) async {
      await _show(tester, 'public', sources: [_public]);
      expect(find.text('All'), findsNothing);
      expect(find.text('ChessEver database'), findsOneWidget);
      expect(_manage.hitTestable(), findsOneWidget);
      await _show(tester, '', sources: []);
      expect(_seat, findsNothing);
      expect(_caption, findsNothing);
      expect(_manage.hitTestable(), findsOneWidget);
    },
  );

  for (final width in [320.0, 390.0]) {
    testWidgets(
      'repeated names scroll and the active source follows path at $width',
      (tester) async {
        final sources = [
          ..._sources,
          for (var i = 0; i < 4; i++)
            _source(
              'other-$i',
              PlayerWorkspaceSource.chesscom,
              '@long_handle_for_other_account_$i',
              3,
            ),
        ];
        final selections = <String>[];
        Future<void> show(String path) => _show(
          tester,
          path,
          width: width,
          scale: 2,
          sources: sources,
          select: selections.add,
        );
        await show('other-3');
        expect(find.text('@kai'), findsOneWidget);
        expect(find.text('Summer open'), findsNothing);
        expect(_tab('other-3').hitTestable(), findsOneWidget);
        expect(_tab('account').hitTestable(), findsNothing);
        await show('account');
        expect(_tab('account').hitTestable(), findsOneWidget);
        await tester.drag(_strip, Offset(-width * 3, 0));
        await tester.pumpAndSettle();
        await show('account');
        expect(_manage.hitTestable(), findsOneWidget);
        await tester.tap(_tab('other-3'));
        await tester.pumpAndSettle();
        expect(selections, ['other-3']);
        await show('other-3');
        sources.insert(1, sources.removeLast());
        await show('other-3');
        expect(_tab('other-3').hitTestable(), findsOneWidget);
        expect(
          tester.getCenter(_seat).dx,
          closeTo(tester.getCenter(_tab('other-3')).dx, .001),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
