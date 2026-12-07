import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/felt.dart';

import 'set_preview.dart';

void main() {
  testWidgets('felt previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/felt',
      pieces: feltPieces,
      board: feltBoard,
    );
  });
}
