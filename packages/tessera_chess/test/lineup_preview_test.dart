// Every built-in world side by side on the same middlegame, large and small,
// to judge the lineup as a whole. Skipped unless TESSERA_PREVIEW_DIR is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

final String? _out = Platform.environment['TESSERA_PREVIEW_DIR'];

const _fen = 'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R';

Future<void> _shoot(WidgetTester tester, double board, String name) async {
  final worlds = TesseraTheme.all;
  const perRow = 5;
  final rows = (worlds.length + perRow - 1) ~/ perRow;
  tester.view.physicalSize = Size(perRow * (board + 16), rows * (board + 16));
  tester.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF181715),
            child: Wrap(
              children: [
                for (final world in worlds)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox.square(
                      dimension: board,
                      child: TesseraBoard(
                        fen: _fen,
                        theme: world,
                        lastMove: TesseraMove.tryUci('c1d2'),
                        coordinates: board > 200,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('the lineup', skip: _out == null, (tester) async {
    Directory(_out!).createSync(recursive: true);
    addTearDown(tester.view.reset);
    await _shoot(tester, 360, 'lineup.png');
    await _shoot(tester, 160, 'lineup_small.png');
  });
}
