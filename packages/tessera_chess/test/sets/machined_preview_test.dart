import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/machined.dart';

import 'set_preview.dart';

void main() {
  testWidgets('machined previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/machined',
      pieces: machinedPieces,
      board: machinedBoard,
    );
  });
}
