import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'frame_stats.dart';
import 'ui.dart';

/// A playable board with real rules (dartchess), effects and sounds.
///
/// `?page=board&autoplay=120` plays a fast game by itself, one move every
/// 120 ms, through the same path a player's moves take, and prints a
/// `TESSERA_PLAY` line of frame costs every two seconds; `set=<id>` picks the
/// world, `fx=0` and `sound=0` turn effects and sounds off.
class Playground extends StatefulWidget {
  const Playground({super.key, this.stats});

  final FrameStats? stats;

  @override
  State<Playground> createState() => _PlaygroundState();
}

class _PlaygroundState extends State<Playground> {
  Position _pos = Chess.initial;
  final List<(Position, String?)> _history = [];
  String? _lastUci;
  TesseraSide _orientation = TesseraSide.white;
  TesseraBoardTheme _board = TesseraBoardTheme.kraft;
  TesseraPieceSet _pieces = TesseraPieceSet.kirigami;
  bool _effects = true;
  bool _sound = true;
  bool _opponent = true;
  Timer? _reply;

  /// Moves queued during the opponent's turns, oldest first: one is played
  /// the moment each reply lands.
  List<TesseraMove> _premoves = const [];
  math.Random _random = math.Random();
  final List<AudioPlayer> _players = [];
  int _nextPlayer = 0;
  Timer? _auto;
  Timer? _autoReport;

  @override
  void initState() {
    super.initState();
    final q = Uri.base.queryParameters;
    final set = q['set'];
    for (final world in TesseraTheme.all) {
      if (world.pieces.id == set) {
        _pieces = world.pieces;
        _board = world.board;
      }
    }
    _effects = q['fx'] != '0';
    _sound = q['sound'] != '0';
    final autoplay = int.tryParse(q['autoplay'] ?? '');
    if (autoplay != null && autoplay > 0) {
      // Both sides from the timer, the same seeded game every run.
      _opponent = false;
      _random = math.Random(7);
      _auto = Timer.periodic(Duration(milliseconds: autoplay), (_) {
        if (_pos.isGameOver || _history.length > 160) {
          _reset();
        } else {
          final move = _pickMove();
          if (move != null) _apply(move);
        }
      });
      final label =
          '${_pieces.id} fx${_effects ? 1 : 0} sound${_sound ? 1 : 0} '
          '${autoplay}ms';
      _autoReport = Timer.periodic(
        const Duration(seconds: 2),
        (_) => widget.stats?.reportPlay(label),
      );
    }
    // Package assets resolve from the bundle root, not from 'assets/'.
    AudioCache.instance = AudioCache(prefix: '');
    for (var i = 0; i < 4; i++) {
      _players.add(AudioPlayer()..setPlayerMode(PlayerMode.lowLatency));
    }
  }

  @override
  void dispose() {
    _reply?.cancel();
    _auto?.cancel();
    _autoReport?.cancel();
    for (final p in _players) {
      p.dispose();
    }
    super.dispose();
  }

  void _play(String asset) {
    if (!_sound) return;
    final player = _players[_nextPlayer++ % _players.length];
    player.play(AssetSource(asset));
  }

  void _onEvents(Set<TesseraBoardEvent> events) {
    if (_pos.isGameOver) {
      _play(_pieces.sounds.gameEnd);
    } else {
      _play(_pieces.sounds.forEvents(events));
    }
  }

  /// The square a move visibly lands on: castling is stored as king takes
  /// rook, but the king is drawn on g1/c1.
  String _displayUci(NormalMove move, Position before) {
    final king = before.board.kingOf(before.turn);
    final rook = before.board.pieceAt(move.to);
    if (move.from == king &&
        rook != null &&
        rook.role == Role.rook &&
        rook.color == before.turn) {
      final kingSide = move.to.file > move.from.file;
      final to = Square.fromCoords(kingSide ? File.g : File.c, move.from.rank);
      return '${move.from.name}${to.name}';
    }
    return move.uci;
  }

  /// Plays [move] if it is legal here; returns whether it was.
  bool _apply(NormalMove move) {
    final normalized = _pos.normalizeMove(move);
    if (normalized is! NormalMove || !_pos.isLegal(normalized)) return false;
    setState(() {
      _history.add((_pos, _lastUci));
      _lastUci = _displayUci(normalized, _pos);
      _pos = _pos.play(normalized);
    });
    _reply?.cancel();
    return true;
  }

  static NormalMove _normalMove(TesseraMove m) => NormalMove(
    from: Square(m.from),
    to: Square(m.to),
    promotion: switch (m.promotion) {
      TesseraPiece.knight => Role.knight,
      TesseraPiece.bishop => Role.bishop,
      TesseraPiece.rook => Role.rook,
      TesseraPiece.queen => Role.queen,
      _ => null,
    },
  );

  void _onMove(TesseraMove m) {
    final played = _apply(_normalMove(m));
    if (played && _opponent && !_pos.isGameOver) {
      _reply = Timer(const Duration(milliseconds: 900), _playReply);
    }
  }

  void _playReply() {
    if (!mounted || _pos.isGameOver) return;
    final move = _pickMove();
    if (move == null) return;
    _apply(move);
    // The oldest premove answers at once if the reply left it legal; if not,
    // the whole chain is off (each later move assumed this one).
    if (_premoves.isEmpty) return;
    final next = _premoves.first;
    final normalized = _pos.normalizeMove(_normalMove(next));
    if (normalized is NormalMove && _pos.isLegal(normalized)) {
      setState(() => _premoves = _premoves.sublist(1));
      _onMove(next);
    } else {
      setState(() => _premoves = const []);
      _play(TesseraSounds.illegal);
    }
  }

  /// A move for the side to play. It likes trades, so captures and their
  /// effects show up.
  NormalMove? _pickMove() {
    final moves = <NormalMove>[];
    final captures = <NormalMove>[];
    for (final entry in _pos.legalMoves.entries) {
      for (final to in entry.value.squares) {
        final piece = _pos.board.pieceAt(entry.key)!;
        final promotes =
            piece.role == Role.pawn &&
            (to.rank == Rank.first || to.rank == Rank.eighth);
        final move = NormalMove(
          from: entry.key,
          to: to,
          promotion: promotes ? Role.queen : null,
        );
        final target = _pos.board.pieceAt(to);
        (target != null && target.color != piece.color ? captures : moves).add(
          move,
        );
      }
    }
    final pool =
        captures.isNotEmpty && _random.nextDouble() < 0.7
            ? captures
            : [...moves, ...captures];
    if (pool.isEmpty) return null;
    return pool[_random.nextInt(pool.length)];
  }

  void _undo() {
    if (_history.isEmpty) return;
    _reply?.cancel();
    setState(() {
      final (pos, last) = _history.removeLast();
      _pos = pos;
      _lastUci = last;
      _premoves = const [];
    });
  }

  void _reset() {
    _reply?.cancel();
    setState(() {
      _history.clear();
      _pos = Chess.initial;
      _lastUci = null;
      _premoves = const [];
    });
  }

  String get _status {
    if (_pos.isCheckmate) return 'Checkmate';
    if (_pos.isStalemate) return 'Stalemate';
    if (_pos.isInsufficientMaterial) return 'Draw by material';
    final side = _pos.turn == Side.white ? 'White' : 'Black';
    return _pos.isCheck ? '$side is in check' : '$side to move';
  }

  @override
  Widget build(BuildContext context) {
    final dests = <int, List<int>>{
      for (final e in makeLegalMoves(_pos).entries) e.key: e.value.toList(),
    };
    final theme = TesseraTheme(board: _board, pieces: _pieces);
    // Board and panel start on the same left axis as the header, and the
    // panel sits right beside the board instead of across a gulf.
    const panelWidth = 280.0;
    const gap = 48.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
      child: LayoutBuilder(
        builder: (context, c) {
          final side = math.max(
            240.0,
            math.min(c.maxHeight, c.maxWidth - panelWidth - gap),
          );
          return Row(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: side,
                child: TesseraPlayableBoard(
                  fen: _pos.fen,
                  sideToMove:
                      _pos.turn == Side.white
                          ? TesseraSide.white
                          : TesseraSide.black,
                  dests: dests,
                  orientation: _orientation,
                  lastMove: TesseraMove.tryUci(_lastUci),
                  checkSquare:
                      _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
                  theme: theme,
                  borderRadius: 10,
                  effects: _effects ? TesseraEffects.full : TesseraEffects.none,
                  onMove: _onMove,
                  premoves: _premoves,
                  // Premoves need an opponent whose turn there is to wait for.
                  onPremovesChanged:
                      _opponent
                          ? (chain) => setState(() => _premoves = chain)
                          : null,
                  onEvent: _onEvents,
                ),
              ),
              const SizedBox(width: gap),
              SizedBox(
                width: panelWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _status,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: Ink.text,
                      ),
                    ),
                    const SizedBox(height: 28),
                    // Sets: each piece set on the board made for it.
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        for (final world in TesseraTheme.all)
                          _Swatch(
                            board: world.board,
                            pieces: world.pieces,
                            label: _setName(world.pieces),
                            fen: 'q3k3/8/8/8/8/8/8/3QK1N1',
                            selected: world.pieces == _pieces,
                            onTap:
                                () => setState(() {
                                  _pieces = world.pieces;
                                  _board = world.board;
                                }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    // Boards, to pair the current set with another board.
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final b in TesseraBoardTheme.all)
                          _Swatch(
                            board: b,
                            pieces: _pieces,
                            label: _boardName(b),
                            fen: '8/8/8/8/8/8/8/8',
                            size: 40,
                            selected: b == _board,
                            onTap: () => setState(() => _board = b),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Toggle(
                      label: 'Effects',
                      value: _effects,
                      onChanged: (v) => setState(() => _effects = v),
                    ),
                    const SizedBox(height: 10),
                    Toggle(
                      label: 'Sound',
                      value: _sound,
                      onChanged: (v) => setState(() => _sound = v),
                    ),
                    const SizedBox(height: 10),
                    Toggle(
                      label: 'Opponent replies',
                      value: _opponent,
                      onChanged:
                          (v) => setState(() {
                            _opponent = v;
                            _premoves = const [];
                          }),
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        _Action(
                          'Flip',
                          () => setState(
                            () => _orientation = _orientation.opposite,
                          ),
                        ),
                        const SizedBox(width: 20),
                        _Action('Undo', _undo),
                        const SizedBox(width: 20),
                        _Action('New game', _reset),
                      ],
                    ),
                    const SizedBox(height: 36),
                    const Text(
                      'Drag or click to move; during the reply, keep moving to queue premoves, '
                      'as many as you like. '
                      'Right-drag to draw an arrow, right-click to ring a square; hold Shift, '
                      'Alt or Ctrl for other colors. Tab to play from the keyboard.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Ink.dim,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder:
        (hover) => Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: hover ? Ink.accent : Ink.text,
          ),
        ),
  );
}

/// The theme picker is the theme itself: a live miniature board.
String _setName(TesseraPieceSet set) => switch (set.id) {
  'kirigami' => 'Kirigami',
  'cloisonne' => 'Cloisonné',
  'crossstitch' => 'Cross-stitch',
  'facet' => 'Facet',
  _ => set.id[0].toUpperCase() + set.id.substring(1),
};

String _boardName(TesseraBoardTheme board) => switch (board.id) {
  'tide-flat' => 'Flat',
  'cloisonne' => 'Cloisonné',
  'crossstitch' => 'Cross-stitch',
  _ => board.id[0].toUpperCase() + board.id.substring(1),
};

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.board,
    required this.pieces,
    required this.label,
    required this.fen,
    required this.selected,
    required this.onTap,
    this.size = 64,
  });

  final TesseraBoardTheme board;
  final TesseraPieceSet pieces;
  final String label;
  final String fen;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      builder:
          (hover) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: size,
                child: TesseraBoard(
                  fen: fen,
                  theme: TesseraTheme(board: board, pieces: pieces),
                  borderRadius: 4,
                  coordinates: false,
                  animate: false,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected || hover ? Ink.text : Ink.dim,
                ),
              ),
            ],
          ),
    );
  }
}
