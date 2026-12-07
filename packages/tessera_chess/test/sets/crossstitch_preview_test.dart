import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/sets/crossstitch.dart';

import 'set_preview.dart';

void main() {
  testWidgets('crossstitch previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/crossstitch',
      pieces: crossstitchPieces,
      board: crossstitchBoard,
    );
  });
}
