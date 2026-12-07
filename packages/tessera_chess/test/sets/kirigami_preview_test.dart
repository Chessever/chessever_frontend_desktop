import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'set_preview.dart';

void main() {
  testWidgets('kirigami previews', skip: previewDir == null, (tester) async {
    await renderSetPreviews(
      tester,
      dir: '$previewDir/kirigami',
      pieces: TesseraPieceSet.kirigami,
      board: TesseraBoardTheme.kraft,
    );
  });
}
