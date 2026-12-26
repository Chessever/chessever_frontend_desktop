import 'package:chessever/desktop/services/board_pgn_paste.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live sound follows visible moves and ignores a restored tip', () {
    final sound = LiveMoveSound();
    bool update(int before, int after, String move, {bool follow = true}) {
      sound.recordTip(
        previousLength: before,
        length: after,
        uci: move,
        fen: 'position$after w - - 0 1',
        followedTip: follow,
      );
      return sound.displayed('position$after w - - 0 1');
    }

    expect(update(0, 96, 'c8e6'), isFalse);
    expect(update(96, 97, 'g4g5'), isTrue);
    expect(update(97, 97, 'g4g5'), isFalse);
    expect(update(97, 96, 'c8e6'), isFalse);
    expect(update(96, 97, 'g4g5'), isFalse);
    expect(update(97, 98, 'e7d6', follow: false), isFalse);
    expect(update(98, 100, 'd6c6', follow: false), isFalse);
    expect(update(100, 101, 'g5g6'), isTrue);
  });

  group('shouldPlayTabSound', () {
    test('plays for the tab the user is looking at', () {
      expect(
        shouldPlayTabSound(
          tabId: 'board-1',
          activeTabId: 'board-1',
          globallyEnabled: true,
        ),
        isTrue,
      );
    });

    test('stays silent for a background board tab', () {
      // The Events feed is active; a hidden live board keeps streaming and
      // must not announce moves.
      expect(
        shouldPlayTabSound(
          tabId: 'board-1',
          activeTabId: 'tournaments-default',
          globallyEnabled: true,
        ),
        isFalse,
      );
    });

    test('respects the global sound preference and per-tab mute', () {
      expect(
        shouldPlayTabSound(
          tabId: 'board-1',
          activeTabId: 'board-1',
          globallyEnabled: false,
        ),
        isFalse,
      );
      expect(
        shouldPlayTabSound(
          tabId: 'board-1',
          activeTabId: 'board-1',
          globallyEnabled: true,
          tabMuted: true,
        ),
        isFalse,
      );
    });

    test('keeps standalone boards (no tab id) audible', () {
      expect(
        shouldPlayTabSound(
          tabId: null,
          activeTabId: 'tournaments-default',
          globallyEnabled: true,
        ),
        isTrue,
      );
      expect(
        shouldPlayTabSound(
          tabId: '  ',
          activeTabId: null,
          globallyEnabled: true,
        ),
        isTrue,
      );
    });
  });

  group('clipboardPgnSourceLabel', () {
    test('builds a compact label from PGN headers', () {
      const pgn = '''
[Event "Tata Steel"]
[Site "Wijk aan Zee"]
[Date "2024.01.15"]
[White "Magnus Carlsen"]
[Black "Nepomniachtchi, Ian"]
[WhiteElo "2830"]
[BlackElo "2769"]
[Result "1-0"]

1. e4 e5 1-0
''';

      expect(
        clipboardPgnSourceLabel(pgn),
        // "Magnus Carlsen" has no comma and no single surname, so it is cited
        // as written instead of being turned around.
        '1-0 Magnus Carlsen (2830)-Nepomniachtchi,I (2769) Wijk aan Zee 2024',
      );
    });

    test('falls back for invalid clipboard text', () {
      expect(clipboardPgnSourceLabel('not a pgn'), 'Clipboard PGN');
    });
  });
}
