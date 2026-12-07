import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/marble.dart';

import 'set_preview.dart';

void main() {
  testWidgets('marble previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/marble',
      pieces: marblePieces,
      board: marbleBoard,
    );
  });
}
