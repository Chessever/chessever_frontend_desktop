import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/cloisonne.dart';

import 'set_preview.dart';

void main() {
  testWidgets('cloisonne previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/cloisonne',
      pieces: cloisonnePieces,
      board: cloisonneBoard,
    );
  });
}
