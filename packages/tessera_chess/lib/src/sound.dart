import 'art/motion.dart';
import 'render/render_board.dart';

/// Asset paths of Tessera's sound set, for whatever audio player the app
/// already uses. The package plays nothing itself.
abstract final class TesseraSounds {
  static const String _base = 'packages/tessera_chess/assets/sfx';

  static const String move = '$_base/move.mp3';
  static const String capture = '$_base/capture.mp3';
  static const String castle = '$_base/castle.mp3';
  static const String promotion = '$_base/promote.mp3';
  static const String check = '$_base/check.mp3';
  static const String gameEnd = '$_base/game_end.mp3';
  static const String illegal = '$_base/illegal.mp3';

  static const List<String> all = [
    move,
    capture,
    castle,
    promotion,
    check,
    gameEnd,
    illegal,
  ];

  /// The one sound to play for a board event set: the most informative wins.
  static String forEvents(Set<TesseraBoardEvent> events) {
    if (events.contains(TesseraBoardEvent.check)) return check;
    if (events.contains(TesseraBoardEvent.promotion)) return promotion;
    if (events.contains(TesseraBoardEvent.castle)) return castle;
    if (events.contains(TesseraBoardEvent.capture)) return capture;
    return move;
  }
}

/// Picks a piece set's sound for a board event set, like
/// [TesseraSounds.forEvents].
extension TesseraSoundSetEvents on TesseraSoundSet {
  String forEvents(Set<TesseraBoardEvent> events) {
    if (events.contains(TesseraBoardEvent.check)) return check;
    if (events.contains(TesseraBoardEvent.promotion)) return promotion;
    if (events.contains(TesseraBoardEvent.castle)) return castle;
    if (events.contains(TesseraBoardEvent.capture)) return capture;
    return move;
  }
}
