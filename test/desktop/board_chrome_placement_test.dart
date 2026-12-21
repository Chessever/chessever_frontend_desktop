import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Source contracts deliberately pin the owning surfaces, not shared tabs or
// menu implementations. Runtime pointer/layout QA follows independent review.
String source(String path) =>
    File(path).readAsStringSync().replaceAll('\r', '');

String section(String text, String start, String end) =>
    text.substring(text.indexOf(start), text.indexOf(end, text.indexOf(start)));

void main() {
  test('Board right-click does not open the actions menu', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    expect(
      board,
      isNot(contains('openBoardContextMenu(details.globalPosition)')),
    );
    expect(board, contains('onPressed: openBoardContextMenu'));
  });

  test('Board owns one menu trigger beside the engine gear', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    final area = section(
      board,
      'class _BoardArea ',
      'class _BoardEvalBarSurface',
    );
    expect(area, isNot(contains('_BoardMoreActionsButton')));
    expect(
      RegExp(
        r'headerTrailing:\s*phoneLayout\s*\?\s*null\s*:\s*_BoardMoreActionsButton\(',
      ).allMatches(board),
      hasLength(1),
    );
    expect(area, isNot(contains('BoardGameInfoStrip')));
    expect(board, contains("key: const ValueKey('board-view-selector')"));
    expect(board, contains('footer: notationFooter'));
    expect(board, contains('reportStateSink: notationReportState'));
    expect(board, contains('onPressed: openBoardContextMenu'));
    expect(board, isNot(contains('headerTrailing: headerTrailing')));
    final engine = source('lib/desktop/widgets/engine_panel.dart');
    final header = section(
      engine,
      'Widget _headerLeadingControls()',
      'Widget _buildSplitHeader(',
    ).replaceAll(RegExp(r'\s+'), ' ');
    expect(engine, contains('const double _kHeaderControl = 28'));
    expect(
      header,
      contains('EngineSettingsPopover( dimension: _kHeaderControl'),
    );
    expect(
      header,
      contains('dimension: _kHeaderControl, child: widget.headerTrailing!'),
    );
    expect(
      header.indexOf('widget.headerTrailing'),
      lessThan(header.indexOf('EngineSettingsPopover')),
    );
    expect(board, contains("message: 'More board actions'"));
    expect(board, contains('onPress: _openMenu'));
  });

  test('Board player bars reserve no width for relocated controls', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    final area = section(
      board,
      'class _BoardArea ',
      'class _BoardEvalBarSurface',
    );
    // Pin both callers, including PiP/focus branches: an empty SizedBox still
    // consumes its width AND the shared header's conditional 8px trailing gap.
    expect(area.split('DesktopBoardPlayerHeader(').length, 3);
    for (final side in ['top', 'bottom']) {
      final playerHeader = section(
        area,
        'name: ${side}Name,',
        'activeGameId: activeGameId,',
      );
      expect(playerHeader, contains('trailingControl: null,'));
      expect(playerHeader, isNot(contains('SizedBox')));
      expect(playerHeader, isNot(contains('_focusButtonSize')));
      expect(playerHeader, isNot(contains('_resizeHandleSize')));
    }
    // Keep the shared capability: other callers may still supply real chrome.
    expect(board, contains('final Widget? trailingControl;'));
    expect(
      board.replaceAll(RegExp(r'\s+'), ' '),
      contains(
        'if (trailingControl != null) ...[ const SizedBox(width: 8), trailingControl!,',
      ),
    );
  });

  test('resize grip stays in board corner, outside player bars and export', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    final area = section(
      board,
      'class _BoardArea ',
      'class _BoardEvalBarSurface',
    );
    expect(area.split('BoardResizeHandle(').length, 2);
    expect(area, contains('bottom: bottomRowHeight + _playerGap'));
    expect(area, contains('dimension: 16'));
    expect(area, contains('!compact && !pictureInPicture && boardSize >= 16'));
    expect(area, contains('hasHeaders && !focusMode && resizeHandle != null'));
    expect(
      area,
      isNot(contains('bottom: (bottomRowHeight - _resizeHandleSize)')),
    );
    // The grip remains the overlay sibling after the export boundary, not a
    // child of the chessboard/annotation gesture tree.
    expect(
      area.indexOf('child: resizeHandle'),
      greaterThan(area.indexOf('key: shareCaptureKey')),
    );
    expect(area, contains('cornerRight - 16'));
    expect(area, contains('cornerBottom - 16'));
    expect(area, contains('.contains(event.localPosition)'));
    expect(area, contains('onResize: onBoardSizeChanged'));
    expect(area, contains('onResizeEnd: onBoardSizeChangeEnd'));
    expect(area, contains('onReset: onBoardSizeReset'));
    expect(area, contains('maxSize: math.min(vLimit, _maxDesktopBoardSize)'));
  });

  test('the Toby bar is drawn outside the share export, its room trimmed', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    final area = section(
      board,
      'class _BoardArea ',
      'class _BoardEvalBarSurface',
    );
    // A shared image never carries Toby's numbers without Toby's
    // attribution: the bar is a sibling after the export boundary, and the
    // capture cuts its reserved strip off the image's right edge.
    expect(
      area.indexOf('child: TobyBarSurface('),
      greaterThan(area.indexOf('key: shareCaptureKey')),
    );
    expect(board, contains('trimRight:'));
    expect(board, contains('? _BoardArea.tobyBarReservation'));
  });

  test(
    'Board event tabs underline selection and retain keyboard semantics',
    () {
      final rail = source('lib/desktop/widgets/event_games_table.dart');
      final tab = section(
        rail,
        'class _BoardEventRailTabState ',
        'class _EventRoundHeaderItem ',
      );
      expect(tab, contains("_BoardEventRailView.games => 'Games'"));
      expect(tab, contains("_BoardEventRailView.standings => 'Standings'"));
      // Both event views use the same keyboard and pointer affordances.
      expect(tab, contains('widget.selected || _hovered || _focused'));
      expect(
        tab,
        contains('widget.selected ? FontWeight.w700 : FontWeight.w600'),
      );
      expect(tab, isNot(contains('Icon(')));
      expect(tab, contains('selected: widget.selected'));
      expect(tab, contains('label: _label'));
      expect(tab, contains('LogicalKeyboardKey.enter'));
      expect(tab, contains('LogicalKeyboardKey.space'));
      expect(tab, contains('return KeyEventResult.ignored'));
      expect(tab, contains('color: active ? kWhiteColor : kWhiteColor70'));
      expect(
        tab.replaceAll(RegExp(r'\s+'), ' '),
        contains(
          'bottom: BorderSide( width: 2, color: widget.selected || _focused '
          '? kPrimaryColor : Colors.transparent,',
        ),
      );
    },
  );

  test('event rail Standings tab swaps in team rows for team events', () {
    final rail = source('lib/desktop/widgets/event_games_table.dart');
    expect(rail, contains('DesktopCompactTeamStandingsView'));
    expect(rail, contains('eventRailShowsTeamStandings'));
    expect(rail, contains('TournamentStandingsView('));
  });

  test('event rail keeps team names in matchup header, not player rows', () {
    final rail = source('lib/desktop/widgets/event_games_table.dart');
    final playerLine = section(
      rail,
      'class _EventGamePlayerLine ',
      'Color _eventGameResultColor',
    );
    expect(playerLine, contains('_PlayerCell('));
    expect(playerLine, isNot(contains('whiteTeam')));
    expect(playerLine, isNot(contains('blackTeam')));
    final matchupHeader = section(
      rail,
      'class _EventMatchupHeader ',
      'enum _GameRowAction',
    );
    expect(matchupHeader, contains('title'));
    expect(matchupHeader, contains('expanded: widget.expanded'));
    expect(matchupHeader, contains('LogicalKeyboardKey.enter'));
    expect(matchupHeader, contains('LogicalKeyboardKey.space'));
  });

  test('event rail sorting stays by search and live marks stay on rounds', () {
    final rail = source('lib/desktop/widgets/event_games_table.dart');
    final header = section(
      rail,
      'class _EventRoundHeaderState ',
      'class _EventMatchupHeader',
    );
    expect(header, contains('event-rail-toggle-all-matchups'));
    expect(header, isNot(contains('event-rail-live-first-toggle')));
    expect(header, contains('if (widget.live)'));
    expect(header, contains('LiveIndicator.label('));
    expect(
      rail.indexOf('event-rail-live-first-toggle'),
      greaterThan(rail.indexOf('event-rail-search')),
    );
  });

  test('round header always reserves date and start time beside its name', () {
    final rail = source('lib/desktop/widgets/event_games_table.dart');
    final header = section(
      rail,
      'class _EventRoundHeaderState ',
      'class _EventMatchupHeader',
    );
    expect(header, contains("DateFormat('d MMM HH:mm')"));
    expect(header, isNot(contains('group.status != RoundStatus.upcoming')));
    expect(header, contains('Expanded('));
    expect(header, contains('group.title'));
    expect(header, contains('overflow: TextOverflow.ellipsis'));
    expect(
      header.indexOf('group.title'),
      lessThan(header.indexOf('if (subtitle.isNotEmpty)')),
    );
  });

  test('board menu clears matching Game Report state before user output', () {
    final board = source('lib/desktop/panes/board_pane.dart');
    final reset = section(
      board,
      'Future<void> resetEditsAction()',
      'void openBoardSettingsTab()',
    );
    expect(reset, contains('completedReportForCurrentGame() == null'));
    expect(reset, contains('report: completedReportForCurrentGame(),'));
    expect(reset, contains('gameReport.value = null'));
    expect(reset, contains('reportRunning.value = false'));
    expect(reset, contains('reportResetRevision.value++'));
    expect(reset, contains('reportRevealState.value = GameReportRevealState('));
    expect(
      board.replaceAll(RegExp(r'\s+'), ' '),
      contains('reportResetRevision: reportResetRevision.value'),
    );

    final engine = source('lib/desktop/widgets/engine_panel.dart');
    expect(engine, contains('final int reportResetRevision'));
    expect(
      engine,
      contains('oldWidget.reportResetRevision != widget.reportResetRevision'),
    );
    expect(engine, contains('_reportController.invalidate()'));
    // Automatic reports were removed: a reset or a new game re-keys the panel
    // and clears the stale notice, and nothing re-requests a report on its
    // own. A cleared report only comes back from the cache on an explicit
    // request.
    final update = section(
      engine,
      'void didUpdateWidget(covariant EnginePanel oldWidget)',
      'String? _fingerprint(',
    );
    expect(update, contains('_gameFingerprint = nextFingerprint'));
    expect(update, contains('_requestNotice = null'));
    // Only an explicit reveal can start analysis. An invalidation alone
    // must not schedule work for the incoming game.
    final reveal = update.indexOf('if (widget.reportVisible &&');
    expect(reveal, greaterThan(0));
    expect(update.substring(0, reveal), isNot(contains('_analyze(')));
    expect(
      update.substring(reveal),
      contains('oldWidget.reportRevealRevision != widget.reportRevealRevision'),
    );
    expect(update, isNot(contains('_reportCoordinator.request(')));
  });

  test('board menu exposes Clear analysis only through optional callback', () {
    final menu = source('lib/desktop/widgets/board_context_menu.dart');
    expect(menu, contains('VoidCallback? onClearAnalysis'));
    expect(menu, contains('if (onClearAnalysis != null)'));
    expect(menu, contains("label: 'Clear analysis'"));
    expect(menu, contains('BoardActionKey.clearAnalysis'));
    expect(menu, contains('onClearAnalysis?.call()'));
  });
}
