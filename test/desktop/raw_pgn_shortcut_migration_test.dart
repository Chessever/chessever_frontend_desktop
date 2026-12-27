import 'dart:io';

import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 23.15.111–23.15.112 bound bare R to raw PGN mode, and saving any
/// customisation persisted the whole map, R included. Reading it back moves
/// that exact old default to ⌥⌘P / Ctrl+Alt+P; a binding the reader recorded
/// themselves stays.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cacheKey = 'desktop_board_keyboard_shortcuts_v1';
  late Directory databaseDirectory;
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'chessever-raw-pgn-shortcut-',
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

  Future<List<KeyChord>> loadRawPgnChords(Map<String, dynamic> saved) async {
    await AppDatabase.instance.setJson(cacheKey, saved);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final map = await container.read(keyboardShortcutsProvider.future);
    return map.chordsFor(BoardActionKey.toggleRawPgn);
  }

  Map<String, dynamic> encode(List<KeyChord> chords) => {
    BoardActionKey.toggleRawPgn.storageId: [
      for (final chord in chords) chord.toJson(),
    ],
    // Another customisation, the reason the map was saved at all.
    BoardActionKey.flipBoard.storageId: [
      KeyChord(keyId: LogicalKeyboardKey.keyQ.keyId).toJson(),
    ],
  };

  test('the old bare-R default moves to the modifier combo', () async {
    final chords = await loadRawPgnChords(
      encode([KeyChord(keyId: LogicalKeyboardKey.keyR.keyId)]),
    );
    expect(chords, hasLength(1));
    expect(chords.single.matches(kToggleRawPgnDefaultChord), isTrue);
  });

  test('a binding the reader recorded stays theirs', () async {
    final own = KeyChord(keyId: LogicalKeyboardKey.keyR.keyId, shift: true);
    final chords = await loadRawPgnChords(encode([own]));
    expect(chords, hasLength(1));
    expect(chords.single.matches(own), isTrue);

    final cleared = await loadRawPgnChords(encode(const []));
    expect(cleared, isEmpty);
  });

  test('the combo is not taken from an action that holds it', () async {
    final saved = encode([KeyChord(keyId: LogicalKeyboardKey.keyR.keyId)]);
    saved[BoardActionKey.flipBoard.storageId] = [
      kToggleRawPgnDefaultChord.toJson(),
    ];
    final chords = await loadRawPgnChords(saved);
    expect(chords.single.keyId, LogicalKeyboardKey.keyR.keyId);
    expect(chords.single.alt || chords.single.meta, isFalse);
  });
}
