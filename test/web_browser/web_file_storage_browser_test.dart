@TestOn('browser')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/web/web_file_system.dart';

import 'harness.dart';

void main() {
  setUpAll(mountBrowserLocalDatabase);

  // Two tabs writing their own copies of the files into one IndexedDB store
  // leave database files made of chunks from both. Only the first may save.
  test('only one holder of the file store saves to it', () async {
    expect(WebFileSystem.instance.storage, WebFileStorage.saved);
    expect(await WebFileSystem.debugBecomeWriter(), isFalse);
  });

  test('a second tab says once that its games are not saved', () async {
    // The page itself holds the lock by now, like another tab.
    await WebFileSystem.mount();
    final fs = WebFileSystem.instance;
    expect(fs.storage, WebFileStorage.otherTab);
    var told = 0;
    fs.onGamesNotSaved = () => told++;
    File('/tmp/scratch.pgn').writeAsStringSync('*');
    File('/home/chessever/settings.json').writeAsStringSync('{}');
    expect(told, 0);
    File('/home/chessever/mine.pgn.tmp')
      ..writeAsStringSync('1. e4 *')
      ..renameSync('/home/chessever/mine.pgn');
    File('/home/chessever/mine.pgn').writeAsStringSync('1. d4 *');
    expect(told, 1);
  });
}
