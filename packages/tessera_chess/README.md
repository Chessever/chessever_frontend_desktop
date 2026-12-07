# tessera_chess

A chessboard for Flutter built for screens with hundreds of boards: feeds,
game grids, broadcast walls. Experimental; not published yet.

```dart
// Optional: load the shaders before the first board so it never paints flat.
await TesseraShaders.load();

// A board in a game card.
TesseraBoard(fen: game.fen, lastMove: TesseraMove.tryUci(game.lastMove));

// A board to play on. The package has no chess rules: pass legal moves.
TesseraPlayableBoard(
  fen: position.fen,
  sideToMove: TesseraSide.white,
  dests: legalMoves, // Map<int, List<int>>, a1 = 0 ... h8 = 63
  onMove: (move) => play(move.uci),
  onEvent: (events) => player.play(TesseraSounds.forEvents(events)),
);
```

## Why it is cheap

| | chessground (vendored, already batched) | Tessera |
|---|---|---|
| Elements per board | ~20: Stack, five CustomPaints, notifiers, an AnimationController | 1 leaf render object |
| Draw calls per board | flat squares or a board image, highlights, one atlas call (one `drawImageRect` per piece below 16 px squares), and a rounded clip | 1 baked surface image, highlights, 1 `drawRawAtlas` at every size |
| Clip layers | `Clip.hardEdge` for rounded corners | none: corners are baked into the surface |
| Repaint isolation | inner painters | the board is its own repaint boundary; a ticking clock in the card never re-records it |
| Animation | AnimationController per board | frame callbacks from the render object, only while something moves |
| Piece images | PNGs downscaled to the square | vector glyphs rasterized at the exact device-pixel size, with less detail at small sizes |
| Position parsing | `Map<Square, Piece>` per FEN | 64 bytes, interned by FEN, so identical positions are one object |

## Benchmarks

The example's feed benchmark runs the same live feed through Tessera or the
app's vendored chessground (which already batches pieces into one
`drawAtlas`). Only the board widget differs.

Setup (2026-11-14): `flutter build web --wasm --release` on Flutter
3.51.0-0.1.pre, served with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp` like app.chessever.com, so
skwasm renders off the main thread. Headless Chrome, 1600 x 1000 at device
pixel ratio 2, Apple Silicon. 600 boards, about 4% receiving an animated move
every 400 ms, the grid auto-scrolling at 1400 px/s. Each configuration ran 5
times in a fresh browser profile, interleaved with the others so slow drift
cannot favour one; each run reports the app's last 240 frames, so start-up
is excluded. FrameTiming durations in milliseconds, median (min-max):

| Scenario | Renderer | Raster p50 | Raster p95 | Build p50 |
|---|---|---|---|---|
| 176 px cards (~48 visible) | **Tessera** | **1.28** (1.14-1.75) | **1.50** (1.32-2.31) | 0.40 |
| | chessground | 7.72 (7.28-10.32) | 8.97 (7.96-12.41) | 0.44 |
| 120 px cards (~100 visible) | **Tessera** | **1.72** (1.60-1.82) | **2.19** (2.02-2.66) | 0.50 |
| | chessground | 20.11 (15.67-22.80) | 23.39 (16.83-27.55) | 8.18 |

Raster work drops 6.0x at card size and 11.7x on the dense grid, where
chessground's p95 exceeds a 60 Hz frame (16.7 ms) and Tessera stays near
2 ms, inside a 120 Hz budget (8.3 ms). Headless Chrome caps frame cadence
itself, so compare the build and raster columns, not fps.

The dense grid's squares are about 15 px, and below 16 px chessground
deliberately leaves its atlas path for one `drawImageRect` per piece (for
mipmapped sampling of its PNG pieces). The 11.7x is measured against that
path. Tessera rasterizes its vector pieces at the exact pixel size instead,
so it keeps one atlas draw at every size without losing sharpness.

Where the saving comes from, at card size (each row turns one of Tessera's
choices off):

| Variant | Raster p50 | Share of the gap to chessground |
|---|---|---|
| Tessera | 1.28 | |
| Flat theme (also baked) | 1.28 | none |
| Squares drawn live instead of from the baked surface | 3.19 | ~30% |
| Corners rounded by a hard-edged clip per board, as chessground does | 1.56 | ~4% |

The remaining ~65% is structure: one leaf render object drawing everything
in a handful of calls, where a chessground board records several painters.

Not yet measured: real Chrome on a display, Safari, Firefox, the native
desktop app in profile mode, Windows and phones. One machine, one browser:
treat the ratios as indicative until those runs exist.

The app's feed costs more than its boards: an audit of the For You and event
grids found Stockfish fallback evaluations for every visible card,
`debugPrint` on every evaluation step in release web builds, a pulse
animation that never stops on live list cards, and several rounded clips per
card. Those are app fixes; a faster board does not remove them.

Reproduce: build the example for web, serve `build/web` with the two headers
above, open `/?renderer=tessera&boards=600&live=1&scroll=1` (or
`renderer=chessground`; `surface=flat` for the flat theme, ablations `surface=live` or `clip=1`) and read
the `TESSERA_STATS` console lines.

### Same pixels, different renderer

The runs above compare Tessera's own vector pieces with chessground's PNGs.
`renderer=parity` removes that difference: Tessera draws chessground's blue
board, its cburnett PNG pieces and its 200 ms eased slide, the same pixels
the chessground cells show (see "Drawing exactly like chessground" below).
Comparing `renderer=parity` with `renderer=chessground` measures the
renderer alone. Not measured yet; run it the same way:

```
cd example
flutter build web --wasm --release
# serve build/web with COOP same-origin and COEP require-corp, then open
#   /?renderer=parity&boards=600&live=1&scroll=1&cell=176
#   /?renderer=chessground&boards=600&live=1&scroll=1&cell=176
# and the same pair with cell=120 (squares under 16 px)
```

Expect the gap to narrow below 16 px squares: there both renderers draw
each piece on its own (see below), so Tessera saves the board's widgets,
squares and clip, not its piece draws.

## Drawing exactly like chessground

An app can swap chessground's `StaticChessboard` for Tessera without a
visible change. Its own adapter maps chessground's settings to a theme
(ChessEver's is `lib/desktop/widgets/app_static_chessboard.dart`):

- `TesseraPieceSet.images` draws a set's own PNGs. The twelve images are
  decoded at the device pixel ratio chessground asks for and packed at
  their own size into one texture, which every board samples with one
  `drawRawAtlas` like chessground's sprite sheet. Pieces in motion or
  fading, and every piece on squares under 16 logical pixels, are drawn
  straight from their images with `drawImageRect`, as chessground draws
  them there.
- `TesseraBoardTheme(seams: true)` bakes the squares as chessground paints
  them: 64 antialiased rectangles, so a board at a fractional size keeps
  the same faint seams. `TesseraBoardTheme.image` covers the board with a
  texture (a centred square crop, unsmoothed edges, as `Image` with
  `BoxFit.cover` draws it). Both are baked once at the board's exact pixel
  size and drawn 1:1.
- `TesseraCoordinateStyle.classic` sets the labels in chessground's
  corners: Roboto bold 10, inset 2, each in the colour of the other square,
  under the highlights.
- `TesseraFlight.straight`, `TesseraCapture.fadeAway` and
  `TesseraPromotion.swap`, with `TesseraMotion.duration`, move pieces as
  chessground does: an ease-in-out cubic slide, the taken piece fading out
  (alpha 1 - t squared) and the promoted piece replacing the pawn.

`test/desktop/tessera_static_board_parity_test.dart` in the ChessEver
desktop repo renders each board with both and compares every pixel: the 25
app colour schemes, the 40 piece sets, coordinates on solid and textured
boards in both orientations, result tints and a fallen king at feed sizes,
squares under 16 px, device pixel ratios 1, 1.25, 1.5, 2 and 2.25, and a
capture and a castle frame by frame. The largest difference on any pixel is
8 levels of 255 (one frame mid-capture); almost every frame differs by at
most 1.

Two caveats. At a ratio of 3 the 3.0x images no longer fit chessground's
2048 px sprite sheet and it draws each piece on its own; Tessera keeps its
one atlas draw there, so piece edges differ by a few levels (1.8% of pixels,
mean 1.2 of 255). And the test runs Flutter's CPU rasterizer: confirm a GPU
build by eye before switching.

## Art

- **Pieces** are SVG path data (`lib/src/art/glyphs.dart`), so they can be
  edited in any vector tool and drawn by a browser with `new Path2D(d)`.
  The *Facet* set is lit from the upper left: a shaded facet on the right, a
  rim of light on black pieces, construction seams from 34 px up. *Ink* is a
  flat linocut version of the same shapes.
- **Boards** are fragment shaders baked once per theme and size into a
  texture that every board shares: *Tide* (brand teal, grain, each square a
  slightly different tile), *Terrazzo* (angular chips poured per square),
  *Ink* (wash with hand-pulled edges), and *Flat* for apps that match an
  existing color setting. Flat needs no shader but is baked the same way:
  drawn live, a board's squares cost more than twice the raster time.

- **Worlds** (`TesseraTheme.all`) pair a material piece set with its own
  board, motion and sounds. The pieces stay ordinary, readable chess pieces
  for daily play; what is new is the material each is made of. Each board
  holds its own hue, so no two read alike in a feed.

| World | Pieces | Board | Travel | Capture | Promotion |
|---|---|---|---|---|---|
| Kirigami | layered cut paper on a fold | kraft paper, dog-eared last move | float | fold | flip |
| Woodcut | cut in a cherry block, printed in sumi on grey paper | a sugi plank printed with its grain | hop | sink | press |
| Delft | tin-glazed blue and white earthenware | ochre and manganese tiles | glide | split | dissolve |
| Cloisonne | enamel in brass cells | celadon and teal enamel in brass | sweep | pluck | flip |
| Machined | milled aluminium | tan and slate plate | snap | slide | press |
| Leaded | stained glass in lead came | pale and olive glass quarries | swing | shatter | restitch |
| Felt | stuffed, stitched felt | oatmeal and heather plum quilt | drag | flatten | restitch |
| Marble | pietra dura stone with inlays | honey Botticino and Verde | heavy | topple | rise |
| Bauhaus | printed primitive geometry | concrete and oxide red print | spring | shrink | press |
| Cross-stitch | X stitches on Aida | flax and indigo cloth | step | come apart | restitch |

  Each world's source is one file under `lib/src/art/sets/` (Kirigami is
  `lib/src/art/paper.dart`). Facet and Ink stay as named sets but are not in
  the showcase lists.

Apps can add their own: `TesseraPieceSet.custom(painter: ...)` paints each
piece once per square size into the shared atlas (with its own motion and
sounds), and a `TesseraBoardTheme` with `paintSurface` paints a board that is
baked once per size like the built-in ones.

## Motion and effects

- Knights hop on an arc, pawns step, sliders glide; a new move retargets a
  piece from where it is in the air. Large position jumps are cut, not
  animated.
- A dragged piece lifts, casts a tight shadow down and to the right, and
  tilts with horizontal speed.
- Effects (`TesseraEffects`) render the board into a texture and redraw it
  through `shaders/tessera_fx.frag`: a chromatic shockwave on captures, heat
  haze around a checked king, and a noise dissolve for promotions. This avoids
  `ImageFilter.shader`, which only works on Impeller, so the effects also run
  on the web.
- Arrows taper from the tail and sweep their head back; knight arrows round
  the corner. Rings are open, tapered strokes. Right-drag draws, Shift, Alt
  and Ctrl/Cmd pick colors, and redrawing a shape erases it.
- Every piece set moves in its own way (`TesseraMotion`), and every built-in
  set has a travel and a capture no other set uses. Pieces travel (glide,
  hop, snap, heavy, step by step, float with a lengthening shadow, sweep on a
  curve, drag along the cloth rocking on the base, swing hanging from the
  top, spring past the square and back), land (squash, press, settle, click,
  sway to rest), lose a piece (fold, shatter into shards, split in two, sink
  into the board, slide off the way the attacker came, come apart in cells,
  shrink, topple away from the attacker, flatten, pluck off the board) and
  promote (flip, restitch, press, dissolve, rise out of the square). All of
  it is drawn from the set's sprite atlas, so it costs only while something
  moves. A move's travel never runs past ~0.34 s.
- Reduced motion turns off flights, set motion and effects.

## Playing

- A pawn reaching the last rank asks which piece to become: the board dims
  and queen, knight, rook and bishop stand on the promotion file, queen on
  the promotion square. Click a piece, or press on one and slide to another
  before lifting; any other press sends the pawn home. `autoQueen: true`
  skips the question.
- Once focus traversal reaches the board (Tab, or the arrow keys in an app
  that moves focus with them), it plays from the keyboard. Arrow keys move a
  framed cursor in screen directions, so they follow a flipped board; Enter
  or Space acts like a click; Escape puts a selection down. In the picker,
  Up and Down walk the strip, Q, N, R, B choose and Escape cancels.
- The board never moves focus itself: not on a click, not for the picker.
  A mouse user's keys (arrows through the moves, say) keep reaching the
  app, and a mouse user picks the promotion with the mouse. A board that
  has keyboard focus keeps it, mouse or not, until focus moves on. Keys held
  with Shift, Ctrl, Alt or Cmd are always left to the app, and
  `keyboard: false` keeps the board out of focus entirely.
- Premoves: with `onPremovesChanged` set, the side waiting for its turn
  can queue moves, as many as it likes. The board shows the position the
  queue leads to, so a piece is picked up again from where it will be: Nf3,
  then Ne5, then Nxf7 is three drags of the same knight. Pieces drop on any
  square their movement pattern reaches, through other pieces, since the
  opponent's moves may clear the way; a premoved pawn reaching the last rank
  becomes a queen. Each queued move's squares are tinted. The app owns the
  queue (`premoves`): when its turn comes it plays the first move if its
  rules allow, else clears the queue. Whenever the position changes the
  board re-checks the queue, and if a queued piece was captured or another
  piece now stands where a move should start, that move and every move after
  it are cut and reported; the pieces glide back. A click that picks up
  nothing, a right-click or Escape cancels the whole queue.
- Screen readers hear the position: "Chessboard. Last move: knight g1 to f3.
  White: king e1; queen d1; ...". The description is only built while a
  reader is running, so a feed of hundreds of boards pays nothing for it.
  `semanticsLabel` replaces it (it is English; localized apps pass their own).

## Known limitations

- No typed moves (e.g. "Nf3") yet.
- Screen readers hear the board as one image: no per-square focus and no
  announcement when a move is played.
- Castling is recognised from the position change, so a Chess960 castle in
  which the king or the rook does not move plays the plain move sound.
- A board resized continuously re-bakes its surface a few times per size
  step to keep the corner radius exact.
- Measured on one machine and one browser (headless Chrome). Safari,
  Firefox, the native desktop app, Windows and phones are untested.
- Image sets on squares under 16 px draw each piece on its own (32 draws
  for a full board), as chessground does there, so tiny boards keep its
  mipmapped look and pay its piece cost.

## Sounds

Every piece set carries its own sound set (`TesseraPieceSet.sounds`, a
`TesseraSoundSet` of six files: move, capture, castle, promote, check,
game end; `forEvents` picks one for a board event). The package only exposes
asset paths, so apps keep their own audio stack. `assets/sfx/` holds the
default dry stone-and-felt set (`TesseraSounds`, used by Facet); each other
set's sounds live in `assets/sfx/<set>/`, generated the same way from a brief
of that material's real sound.

The sounds were generated with ElevenLabs Sound Effects
(`eleven_text_to_sound_v2`, prompt influence 0.6) on 2026-11-14, then trimmed
to the first transient, folded to mono, normalized and faded with SoX. The
brief matches the pieces: stone and felt, dry, close-miked, no reverb tails,
so a sound never smears over the next move.

| File | Prompt (abridged) | Length |
|---|---|---|
| move.mp3 | felt-bottomed stone piece set down on stone, one soft tap | 0.21 s |
| capture.mp3 | two heavy stone pieces knock once, click over a low thud | 0.29 s |
| castle.mp3 | two quick soft taps in succession | 0.34 s |
| check.mp3 | muted tap on a small ceramic bowl, fast decay | 0.39 s |
| promote.mp3 | short airy rise into one glassy chime | 0.78 s |
| game_end.mp3 | single soft low stone chime | 1.15 s |
| illegal.mp3 | soft dull wooden thunk | 0.29 s |

The ten worlds' sets (`assets/sfx/<world>/`) were generated on 2026-11-14
and 2026-11-15 with ElevenLabs sound generation (prompt influence 0.7), each
from a brief of that material handled for real: paper set down and folded,
inked wood blocks, glazed earthenware, enamel pins, milled metal, glass in
lead, stuffed felt, polished stone, a print block, a needle through Aida.
They were cut to at most 0.32 s (move), 0.45 s (capture, check is 0.5 s),
0.55 s (castle), 0.8 s (promote) and 1.4 s (game end), then trimmed of
leading silence, folded to mono at 44.1 kHz, faded and normalized to
-3 dBFS with SoX.

Commercial use of ElevenLabs output depends on the plan of the account that
generated it; confirm it is a paid plan before these ship in a published
package.

## Example

`example/` is a showcase and a benchmark. It runs the same live feed through
Tessera or the app's vendored chessground and reports frame times. Read
"fps drawn" and the raster times, not the rate of requested frames: the
raster runs on its own thread, so the UI can keep requesting 120 frames a
second while the GPU finishes 60. On a fast GPU the Cards feed fits in a
120 Hz frame with either renderer and the gain is headroom (raster ms);
Dense shows it as frames:

```
cd example
flutter run -d macos                    # or -d chrome
# headless web runs read the URL: ?renderer=chessground&boards=600&live=1&scroll=1
```
