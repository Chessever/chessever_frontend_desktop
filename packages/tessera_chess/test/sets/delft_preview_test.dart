import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/delft.dart';

import 'set_preview.dart';

void main() {
  testWidgets('delft previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/delft',
      pieces: delftPieces,
      board: delftBoard,
    );
  });
}
