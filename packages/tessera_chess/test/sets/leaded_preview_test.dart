import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/leaded.dart';

import 'set_preview.dart';

void main() {
  testWidgets('leaded previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/leaded',
      pieces: leadedPieces,
      board: leadedBoard,
    );
  });
}
