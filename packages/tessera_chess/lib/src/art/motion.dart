import 'package:flutter/foundation.dart';

/// How a set's pieces travel from square to square.
enum TesseraFlight {
  /// A quick ease-out slide; knights hop a little.
  glide,

  /// Every piece hops on an arc, knights highest.
  hop,

  /// Fast and exact: a short ease-in-out with no arc, like a machined part
  /// sliding home.
  snap,

  /// Slow to start and stop, no arc: a weighty piece pushed across.
  heavy,

  /// In discrete steps, square by square, like a stitch or a pixel.
  step,

  /// Lifted off the board: its shadow lengthens and softens as it rises.
  float,

  /// Carried on a shallow curve that bows to one side, the way a hand
  /// sweeps a small jewel across.
  sweep,

  /// Pushed along the cloth without leaving it: the piece leans back as it
  /// starts and forward as it stops, rocking on its base.
  drag,

  /// Carried hanging, like a suncatcher on a thread: it swings back as it
  /// sets off and forward as it stops. Pair with [TesseraLanding.sway].
  swing,

  /// Sprung: quick off the mark, a little past the square, then back.
  spring,

  /// A plain slide with no arc, eased in and out (a cubic ease), the way
  /// most web boards move their pieces. Pair with [TesseraMotion.duration]
  /// for the exact length such a board uses.
  straight,
}

/// How a piece arrives on its square.
enum TesseraLanding {
  none,

  /// Soft material: flattens on contact and recovers.
  squash,

  /// Pressed down like a stamp: a brief shrink, then back.
  press,

  /// A small rebound, like ceramic set down on a table.
  settle,

  /// Stops dead on the square, no overshoot.
  click,

  /// Keeps swinging from its top after it arrives, smaller each time, the
  /// way a hanging piece of glass comes to rest.
  sway,
}

/// What happens to a captured piece.
enum TesseraCapture {
  /// Fades out under its attacker.
  fade,

  /// Folds shut on its vertical crease and slides out (paper).
  fold,

  /// Breaks into shards that fly apart and fall (glass).
  shatter,

  /// Cracks in two along a jagged line; the halves part, tip and drop
  /// (ceramic, stone).
  split,

  /// Sinks into the board: shrinks and darkens as it goes (felt, wax).
  sink,

  /// Knocked off its square, sliding out the way the attacker came.
  slide,

  /// Comes apart in small cells, a few at a time (thread, pixels).
  unstitch,

  /// Shrinks to a point while turning a quarter (geometric sets).
  shrink,

  /// Tips over on its base away from the attacker and falls (stone).
  topple,

  /// Flattened where it stands, spreading as it goes (felt, cloth).
  flatten,

  /// Lifted off the board toward the viewer, like a pin pulled from a
  /// cushion (enamel, metal).
  pluck,

  /// Fades out from the moment the move starts, over the whole move, where
  /// [fade] waits for the attacker. What most web boards do.
  fadeAway,
}

/// How a promoted pawn becomes its new piece.
enum TesseraPromotion {
  /// The pawn dissolves into the new piece through noise.
  dissolve,

  /// The pawn turns over like a card and the new piece is on its back.
  flip,

  /// The pawn comes apart in cells and the new piece is stitched in.
  unstitch,

  /// The new piece is pressed onto the square like a print.
  press,

  /// The pawn sinks into the square and the new piece rises out of it, as
  /// if carved from the board.
  rise,

  /// The pawn fades where it stood and the new piece is on its square at
  /// once, with no flight between them: what most web boards do.
  swap,
}

/// A piece set's motion: how its pieces travel, land, fall and promote.
/// Every behaviour draws from the set's sprite atlas, so a feed of boards
/// pays only while something moves.
@immutable
final class TesseraMotion {
  const TesseraMotion({
    this.flight = TesseraFlight.glide,
    this.landing = TesseraLanding.none,
    this.capture = TesseraCapture.fade,
    this.promotion = TesseraPromotion.dissolve,
    this.tempo = 1,
    this.duration,
  });

  final TesseraFlight flight;
  final TesseraLanding landing;
  final TesseraCapture capture;
  final TesseraPromotion promotion;

  /// Multiplies every duration: above 1 is slower and weightier, below 1
  /// quicker. A move's flight never runs past ~0.34 s however slow the set:
  /// moves come tens of times a game, so weight shows in the curve, not in
  /// the length.
  final double tempo;

  /// The exact length of every flight, whatever the distance, in place of
  /// Tessera's own timing (and its ~0.34 s ceiling). Null by default.
  final Duration? duration;

  static const TesseraMotion classic = TesseraMotion();

  @override
  bool operator ==(Object other) =>
      other is TesseraMotion &&
      other.flight == flight &&
      other.landing == landing &&
      other.capture == capture &&
      other.promotion == promotion &&
      other.tempo == tempo &&
      other.duration == duration;

  @override
  int get hashCode =>
      Object.hash(flight, landing, capture, promotion, tempo, duration);
}

/// The sound files of one piece set: what a move, a capture and the rest
/// sound like in that material. Paths are Flutter asset keys; the package
/// plays nothing itself.
@immutable
final class TesseraSoundSet {
  const TesseraSoundSet(this.folder);

  /// The asset folder holding `move.mp3`, `capture.mp3`, `castle.mp3`,
  /// `promote.mp3`, `check.mp3` and `game_end.mp3`.
  final String folder;

  String get move => '$folder/move.mp3';
  String get capture => '$folder/capture.mp3';
  String get castle => '$folder/castle.mp3';
  String get promotion => '$folder/promote.mp3';
  String get check => '$folder/check.mp3';
  String get gameEnd => '$folder/game_end.mp3';

  List<String> get all => [move, capture, castle, promotion, check, gameEnd];

  /// The package's own set for [id], under `assets/sfx/<id>/`.
  const TesseraSoundSet.builtIn(String id)
    : folder = 'packages/tessera_chess/assets/sfx/$id';

  @override
  bool operator ==(Object other) =>
      other is TesseraSoundSet && other.folder == folder;

  @override
  int get hashCode => folder.hashCode;
}
