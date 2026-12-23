import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/shell/command_palette.dart';

void main() {
  final events = <WebEvent>[];
  setUp(() {
    events.clear();
    WebEvent.debugSink = (event, _) => events.add(event);
  });
  tearDown(() => WebEvent.debugSink = null);

  test('a player name leads the phone palette, an event name does not', () {
    expect(
      commandPalettePlayersLead(
        query: 'Carlsen',
        playerNames: ['Carlsen, Magnus'],
        eventNames: ['Titled Tuesday December 15 2026'],
      ),
      isTrue,
    );
    expect(
      commandPalettePlayersLead(
        query: 'magnus carl',
        playerNames: ['Nepomniachtchi, Ian', 'Carlsen, Magnus'],
        eventNames: const [],
      ),
      isTrue,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Norway',
        playerNames: ['Carlsen, Magnus'],
        eventNames: ['Norway Chess 2026'],
      ),
      isFalse,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Tata Steel',
        playerNames: ['Steel, Tata'],
        eventNames: ['Tata Steel Chess 2027'],
      ),
      isFalse,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Carlsen',
        playerNames: const [],
        eventNames: ['Titled Tuesday'],
      ),
      isFalse,
    );
  });

  test('command palette routes local intake through PGN import only', () {
    expect(
      debugCommandPaletteEntryTitles(),
      containsAll(<String>['Open PGN on Board…', 'Import PGN in Library…']),
    );

    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Browse Local Chess Folder…')),
    );
    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Open Local Chess Files…')),
    );
    expect(
      debugCommandPaletteActionForTitle('Import PGN in Library…'),
      CommandAction.openLocalChessFiles,
    );
    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Open Opening Explorer')),
    );
  });

  test(
    'command palette retains hidden destinations without number shortcuts',
    () {
      for (final title in [
        'Open News',
        'Open Countrymen',
        'Open Favorites',
        'Open Collections',
        // Home's Discovery grid is Repertoire's door; the palette still
        // opens it.
        'Open Repertoire',
      ]) {
        expect(debugCommandPaletteEntryTitles(), contains(title));
        expect(
          debugCommandPaletteShortcutForTitle(title, isMacOS: false),
          isNull,
        );
        expect(
          debugCommandPaletteShortcutForTitle(title, isMacOS: true),
          isNull,
        );
      }
      const expected = {
        'Open Home': 1,
        'Open Events': 2,
        'Open Rankings': 4,
        'Open Library': 5,
        'Open Prepare': 6,
        'Open Board': 7,
        'Open Play': 8,
      };
      for (final entry in expected.entries) {
        expect(
          debugCommandPaletteShortcutForTitle(entry.key, isMacOS: false),
          'Ctrl+${entry.value}',
        );
        expect(
          debugCommandPaletteShortcutForTitle(entry.key, isMacOS: true),
          '⌘${entry.value}',
        );
      }
      expect(
        debugCommandPaletteShortcutForTitle(
          'Open Board Editor',
          isMacOS: false,
        ),
        isNull,
      );
    },
  );
}
