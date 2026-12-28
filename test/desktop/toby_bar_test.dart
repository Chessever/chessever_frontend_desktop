import 'dart:io';

import 'package:dartchess/dartchess.dart' show Outcome, Side;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/widgets/toby/toby_bar.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

/// The Toby bar beside the board: its geometry, what it shows for each
/// reading, its one shared request loop with the Toby Predicts view, and
/// its setting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(tobyReadingCache.clear);

  group('geometry', () {
    test('a game over shows its result: all White, all Black, all draw', () {
      const white = TobyWdl(white: 1, draw: 0, black: 0);
      const black = TobyWdl(white: 0, draw: 0, black: 1);
      const draw = TobyWdl(white: 0, draw: 1, black: 0);
      expect(tobyResultWdl(outcome: const Outcome(winner: Side.white)), white);
      expect(tobyResultWdl(outcome: const Outcome(winner: Side.black)), black);
      expect(tobyResultWdl(outcome: Outcome.draw), draw);
      expect(tobyResultWdl(pgnResult: '1-0'), white);
      expect(tobyResultWdl(pgnResult: '0-1'), black);
      expect(tobyResultWdl(pgnResult: '1/2-1/2'), draw);
      expect(tobyResultWdl(pgnResult: '½-½'), draw);
      expect(tobyResultWdl(pgnResult: ' 1 - 0 '), white);
      expect(tobyResultWdl(pgnResult: '*'), isNull);
      expect(tobyResultWdl(pgnResult: ''), isNull);
      expect(tobyResultWdl(), isNull);
      // The web's set: a bare 1/2 and the decimal forms too.
      expect(tobyResultWdl(pgnResult: '1/2'), draw);
      expect(tobyResultWdl(pgnResult: '0.5-0.5'), draw);
      expect(tobyResultWdl(pgnResult: '1.0-0.0'), white);
      expect(tobyResultWdl(pgnResult: '0.0-1.0'), black);
      // The web's order: the game's result (passed only at its last move)
      // first, then the board's own outcome.
      expect(tobyResultWdl(outcome: Outcome.draw, pgnResult: '1-0'), white);
      expect(tobyResultWdl(outcome: Outcome.draw, pgnResult: '*'), draw);
    });

    test('a reading shows at once; the next position keeps the last values; '
        'an error or refusal empties the track', () {
      const previous = TobyWdl(white: 0.3, draw: 0.5, black: 0.2);
      final network = _reading(final_: false);
      expect(
        tobyBarWdlFor(const TobyReadingState(TobyStatus.thinking), previous),
        previous,
      );
      expect(
        tobyBarWdlFor(const TobyReadingState(TobyStatus.thinking), null),
        isNull,
      );
      expect(
        tobyBarWdlFor(
          TobyReadingState(TobyStatus.network, reading: network),
          previous,
        ),
        network.positionWdl,
      );
      expect(
        tobyBarWdlFor(TobyReadingState.ready(_reading(final_: true)), null),
        _finalWdl,
      );
      expect(
        tobyBarWdlFor(
          TobyReadingState(TobyStatus.busy, reading: network),
          previous,
        ),
        network.positionWdl,
      );
      for (final status in [
        TobyStatus.busy,
        TobyStatus.unavailable,
        TobyStatus.premiumUnconfirmed,
        TobyStatus.premiumRequired,
        TobyStatus.signInRequired,
        TobyStatus.notApplicable,
      ]) {
        expect(
          tobyBarWdlFor(TobyReadingState(status), previous),
          isNull,
          reason: status.name,
        );
      }
      expect(
        tobyBarWdlFor(
          TobyReadingState.ready(_reading(final_: true, wdl: false)),
          previous,
        ),
        isNull,
      );
    });
  });

  group('setting', () {
    test('on by default, also for caches written before it existed', () {
      expect(const EngineSettings().showTobyBar, isTrue);
      expect(engineSettingsFromCache(<String, dynamic>{}).showTobyBar, isTrue);
      expect(
        engineSettingsFromCache(<String, dynamic>{
          'showEngineGauge': false,
          'maxArrowsOnBoard': 2,
        }).showTobyBar,
        isTrue,
      );
      expect(
        engineSettingsFromCache(<String, dynamic>{
          'showTobyBar': false,
        }).showTobyBar,
        isFalse,
      );
      expect(
        const EngineSettings().copyWith(showTobyBar: false).showTobyBar,
        isFalse,
      );
    });

    test('independent of the engine, and only for games Toby reads', () {
      const off = EngineSettings(showEngineAnalysis: false);
      expect(shouldShowDesktopBoardTobyBar(off, null), isTrue);
      expect(shouldShowDesktopBoardTobyBar(off, 'Standard'), isTrue);
      expect(shouldShowDesktopBoardTobyBar(off, 'Chess960'), isTrue);
      expect(shouldShowDesktopBoardTobyBar(off, 'Crazyhouse'), isFalse);
      expect(
        shouldShowDesktopBoardTobyBar(
          const EngineSettings(showTobyBar: false),
          null,
        ),
        isFalse,
      );
      // Hiding Stockfish lines does not hide its independent board bar.
      expect(shouldShowDesktopBoardEvalBar(off), isTrue);
    });

    group('persistence', () {
      late Directory databaseDirectory;
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );

      setUpAll(() async {
        databaseDirectory = await Directory.systemTemp.createTemp(
          'chessever-toby-bar-',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pathProviderChannel,
              (_) async => databaseDirectory.path,
            );
        sqfliteFfiInit();
        sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
        await AppDatabase.instance.database;
      });

      tearDownAll(() async {
        await AppDatabase.instance.close();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathProviderChannel, null);
        if (await databaseDirectory.exists()) {
          await databaseDirectory.delete(recursive: true);
        }
      });

      test('hiding it is kept on this device, like the gauge', () async {
        final first = ProviderContainer();
        expect(
          (await first.read(engineSettingsProviderNew.future)).showTobyBar,
          isTrue,
        );
        await first
            .read(engineSettingsProviderNew.notifier)
            .toggleTobyBar(false);
        expect(
          first.read(engineSettingsProviderNew).valueOrNull?.showTobyBar,
          isFalse,
        );
        first.dispose();

        final second = ProviderContainer();
        addTearDown(second.dispose);
        final restored = await second.read(engineSettingsProviderNew.future);
        expect(restored.showTobyBar, isFalse);
        // Nothing else moved.
        expect(
          restored.showEngineGauge,
          const EngineSettings().showEngineGauge,
        );

        await second
            .read(engineSettingsProviderNew.notifier)
            .toggleTobyBar(true);
        final third = ProviderContainer();
        addTearDown(third.dispose);
        expect(
          (await third.read(engineSettingsProviderNew.future)).showTobyBar,
          isTrue,
        );
      });
    });
  });
}

const TobyWdl _finalWdl = TobyWdl(white: 0.28, draw: 0.57, black: 0.15);

TobyReading _reading({required bool final_, bool wdl = true}) => TobyReading(
  isFinal: final_,
  sideToMove: Side.white,
  candidates: const [TobyCandidate(uci: 'g1f3', san: 'Nf3', probability: 0.6)],
  positionWdl:
      !wdl
          ? null
          : final_
          ? _finalWdl
          : const TobyWdl(white: 0.124, draw: 0.761, black: 0.115),
  otherProbability: 0.4,
  otherMoveCount: 12,
);
