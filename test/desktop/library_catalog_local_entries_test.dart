import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:flutter_test/flutter_test.dart';

LocalLibraryEntry _entry(String path, {String? group, String? source}) =>
    LocalLibraryEntry(
      path: path,
      addedAt: DateTime.utc(2026, 12, 15),
      groupId: group,
      playerWorkspaceSource: source,
    );

void main() {
  test(
    'projecting Library hides profile registrations without mutating them',
    () {
      final personal = _entry('imports/my-games.pgn');
      final custom = _entry('imports/combined.pgn', group: 'training');
      final registry = [
        personal,
        _entry('old/renamed.pgn', group: 'player-workspace:alex'),
        _entry('old/combined.pgn', source: playerWorkspaceCombinedSourceKey),
        custom,
        _entry('old/imported.pgn', source: 'manual', group: 'training'),
        _entry('old/online.pgn', source: 'lichess'),
      ];
      final before = List.of(registry);
      expect(libraryCatalogLocalEntries(registry), [personal, custom]);
      expect(registry, before);
    },
  );

  test('legacy workspace paths are recognized across platforms', () {
    final imported = _entry('/imports/COMBINED_123_CHESSEVER.pgn');
    final ordinary = _entry('home/my-player-workspace/alex/lichess.pgn');
    final registry = [
      _entry('/support/player-workspace/player-1/combined.pgn'),
      _entry(r'C:\old\Player-Workspace\player-2\CHESS.COM_123.pgn'),
      imported,
      _entry('player-workspace/player-3/manual.pgn'),
      ordinary,
    ];
    expect(libraryCatalogLocalEntries(registry), [imported, ordinary]);
  });
}
