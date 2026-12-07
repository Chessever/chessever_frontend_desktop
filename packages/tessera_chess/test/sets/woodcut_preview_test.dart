import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/woodcut.dart';

import 'set_preview.dart';

void main() {
  testWidgets('woodcut previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/woodcut',
      pieces: woodcutPieces,
      board: woodcutBoard,
    );
  });
}
