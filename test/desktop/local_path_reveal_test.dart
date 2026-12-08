import 'package:chessever/desktop/services/local_path_reveal.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression guard for `Show in folder`: the reveal must be built from the
/// exact absolute path, must keep spaces/unicode inside a single argument,
/// must report a missing file instead of silently opening an unrelated folder,
/// and must keep the Windows shape that Explorer actually honors.
void main() {
  group('windowsRevealRequest', () {

    // The literal-quotes shape is not cosmetic. Measured on Windows 11:
    //   "/select,\"<path>\""  (Dart argv escaping of quot;ed path) -> Documents
    //   "/select,<path>"      (argv list, whole argument quoted)     -> Documents
    //   /select,"<path>"      (literal quotes, unquoted fragment)    -> file selected
    // Explorer re-parses its own command line, so this form must not be
    // "simplified" back into a Process.start argv list.
    test('keeps the fragment Explorer honors (never an argv-escaped form)', () {
      const path = r'C:\Users\Vasif\My Databases\Club Games.pgn';
      final parameters = windowsRevealRequest(path).parameters;

      expect(parameters, r'/select,"C:\Users\Vasif\My Databases\Club Games.pgn"');
      expect(parameters.startsWith('/select,"'), isTrue);
      expect(parameters.endsWith('"'), isTrue);
      expect(parameters, isNot(contains(r'\"')));
    });

    test('normalizes drive paths but never a POSIX-looking value', () {
      expect(
        windowsRevealPath('C:/Users/Vasif/My Databases/x.pgn'),
        r'C:\Users\Vasif\My Databases\x.pgn',
      );
      expect(
        windowsRevealPath(r'\\server\share\x.pgn'),
        r'\\server\share\x.pgn',
      );
      expect(windowsRevealPath('databases/local.pgn'), 'databases/local.pgn');
      expect(windowsRevealPath('  D:/chess/x.pgn  '), r'D:\chess\x.pgn');
    });

  });

  group('localPathRevealCommands (macOS / Linux)', () {
    test('macOS reveals with open -R and one raw argv element', () {
      const path = '/Users/vasif/My Databases/Şah Mat.pgn';
      final command = localPathRevealCommands(
        path: path,
        isWindows: false,
        isMacOS: true,
        isLinux: false,
      ).single;

      expect(command.executable, 'open');
      // The path stays exactly one argument: no shell word splitting on the
      // space, so Finder gets the whole path verbatim.
      expect(command.arguments, <String>['-R', path]);
    });

    test('Linux opens the containing directory as a best effort', () {
      const path = '/home/vasif/My Databases/Şah Mat.pgn';
      final command = localPathRevealCommands(
        path: path,
        isWindows: false,
        isMacOS: false,
        isLinux: true,
      ).single;

      expect(command.executable, 'xdg-open');
      expect(command.arguments, <String>['/home/vasif/My Databases']);
    });

    test('an empty path or unknown platform builds no command', () {
      expect(
        localPathRevealCommands(
          path: '   ',
          isWindows: false,
          isMacOS: true,
          isLinux: false,
        ),
        isEmpty,
      );
      expect(
        localPathRevealCommands(
          path: '/chess/x.pgn',
          isWindows: false,
          isMacOS: false,
          isLinux: false,
        ),
        isEmpty,
      );
    });

    test('Linux parent directory handles root, trailing and bare names', () {
      expect(posixParentDirectory('/games.pgn'), '/');
      expect(posixParentDirectory('/home/vasif/'), '/home/vasif');
      expect(posixParentDirectory('games.pgn'), '.');
      expect(posixParentDirectory('/home/vasif/  '), '/home/vasif');
    });
  });

  group('revealLocalPathInFileManager', () {
    test('Windows hands the literal-quoted select fragment to the shell', () async {
      final requests = <WindowsRevealRequest>[];
      final result = await revealLocalPathInFileManager(
        r'C:\Users\Vasif\My Databases\Club Games.pgn',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
        pathExists: (_) async => true,
        runCommand: (_) async => fail('Windows must not use a POSIX command'),
        runWindowsReveal: (request) {
          requests.add(request);
          return true;
        },
      );

      expect(result.outcome, LocalPathRevealOutcome.revealed);
      expect(result.message, isNull);
      expect(requests, hasLength(1));
      expect(requests.single.executable, 'explorer.exe');
      expect(
        requests.single.parameters,
        r'/select,"C:\Users\Vasif\My Databases\Club Games.pgn"',
      );
    });

    test('normalizes a forward-slash Windows path before revealing it', () async {
      final requests = <WindowsRevealRequest>[];
      await revealLocalPathInFileManager(
        'C:/Users/Vasif/ChessEver/COMBINED_13402935.pgn',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
        pathExists: (_) async => true,
        runWindowsReveal: (request) {
          requests.add(request);
          return true;
        },
      );

      expect(
        requests.single.parameters,
        r'/select,"C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn"',
      );
    });

    test('a missing file names the exact path and reveals nothing', () async {
      var launches = 0;
      final result = await revealLocalPathInFileManager(
        r'C:\Users\Vasif\ChessEver\Gone.pgn',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
        pathExists: (_) async => false,
        runWindowsReveal: (_) {
          launches++;
          return true;
        },
      );

      expect(result.outcome, LocalPathRevealOutcome.missingFile);
      expect(result.revealed, isFalse);
      expect(result.message, contains(r'C:\Users\Vasif\ChessEver\Gone.pgn'));
      expect(result.message, contains('no longer on this computer'));
      expect(launches, 0);
    });

    test('a shell failure reports the path instead of claiming success', () async {
      final result = await revealLocalPathInFileManager(
        r'C:\Chess\a.pgn',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
        pathExists: (_) async => true,
        runWindowsReveal: (_) => false,
      );

      expect(result.outcome, LocalPathRevealOutcome.failed);
      expect(result.message, contains(r'C:\Chess\a.pgn'));
    });

    test('an empty path is unavailable, not a crash', () async {
      final result = await revealLocalPathInFileManager(
        '   ',
        isWindows: true,
        isMacOS: false,
        isLinux: false,
        pathExists: (_) async => true,
        runWindowsReveal: (_) => true,
      );

      expect(result.outcome, LocalPathRevealOutcome.unavailable);
      expect(result.message, localPathRevealUnavailableMessage());
    });
  });

}
