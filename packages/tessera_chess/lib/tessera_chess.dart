/// Tessera: a chessboard for Flutter built for feeds of hundreds of boards.
///
/// ```dart
/// // Optional: load shaders before the first board so it never paints flat.
/// await TesseraShaders.load();
///
/// TesseraBoard(fen: game.fen, lastMove: TesseraMove.tryUci(game.lastUci));
/// ```
library;

export 'src/art/board_theme.dart';
export 'src/art/images.dart' show TesseraImage;
export 'src/art/motion.dart';
export 'src/art/glyphs.dart' show PieceGlyph, FacetGeometry;
export 'src/art/piece_set.dart'
    show TesseraPieceSet, TesseraPiecePainter, PieceSkin, PieceAtlas;
export 'src/core/diff.dart';
export 'src/core/position.dart';
export 'src/core/premove.dart';
export 'src/fx/shaders.dart';
export 'src/render/render_board.dart'
    show RenderTesseraBoard, TesseraBoardEvent;
export 'src/scene.dart'
    show TesseraSceneBoard, TesseraScenePainter, RenderTesseraScene;
export 'src/render/shapes.dart' show TesseraShape, TesseraArrow, TesseraRing;
export 'src/sound.dart';
export 'src/widgets.dart';
