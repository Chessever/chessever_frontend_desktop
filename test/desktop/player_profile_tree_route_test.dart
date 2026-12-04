import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final profile = File(
    'lib/desktop/widgets/player_profile_view.dart',
  ).readAsStringSync();

  test('profile Build Tree goes to the scoped Board Explorer, not Prepare', () {
    final start = profile.indexOf('Future<void> _buildChessEverPlayerTree(');
    final end = profile.indexOf('void _openMemorialOpeningTree(', start);
    final handler = profile.substring(start, end);
    expect(handler, isNot(contains('openPlayerWorkspaceTab(')));
    expect(handler, isNot(contains('_ensurePlayerWorkspace(')));
    expect(handler, isNot(contains('openOrBuildPlayerWorkspaceSourceTree(')));
    expect(handler, contains('openBoardGameTab('));
    expect(handler, contains('BoardExplorerScope('));
    expect(handler, contains('rightRailActivePageProvider(tabId)'));
    expect(handler, contains('DesktopFeature.openingTree'));
    final prepare = profile.substring(
      profile.indexOf('Future<void> _openOrBuildPlayerWorkspace('),
    );
    expect(prepare, contains('openPlayerWorkspaceTab('));
  });
}
