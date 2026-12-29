import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/services/live_stream/live_board_follower.dart';
import 'package:chessever/services/live_stream/live_board_reducer.dart';
import 'package:chessever/services/live_stream/live_ws_client.dart';
import 'package:clock/clock.dart';
import 'package:dartchess/dartchess.dart' show Chess, Position;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef Json = Map<String, dynamic>;

LiveBoardState _state(Json json) {
  final state = LiveBoardState.fromPgn(json['pgn'] as String);
  expect(state.ply, json['ply'], reason: 'the ply comes from the notation');
  final source = json['lastSource'] as String?;
  return state.copyWith(
    fen: json['fen'] as String?,
    lastMove: json['lastMove'] as String?,
    lastMoveTime: json['lastMoveTime'] as int?,
    clockWhite: json['clockWhite'] as num?,
    clockBlack: json['clockBlack'] as num?,
    status: json['status'] as String?,
    epoch: json['epoch'] as String?,
    seq: json['seq'] as int?,
    lastSource: source == null ? null : LiveBoardSource.parse(source),
    lastSourceAt: json['lastSourceAt'] as int?,
    hasUserVariation: json['hasUserVariation'] as bool?,
  );
}

LiveBoardIncoming _incoming(Json json) => LiveBoardIncoming(
  source: LiveBoardSource.parse(json['source'] as String),
  epoch: json['epoch'] as String?,
  seq: json['seq'] as int?,
  at: json['at'] as int?,
  full: json['full'] == true,
  streamAlive: json['streamAlive'] == true,
  board: LiveWireBoard.tryParse(json['board'])!,
);

void _expect(LiveBoardDecision decision, Json expected, LiveBoardState before) {
  final state = decision.state;
  final actual = <String, Object?>{
    'action': decision.action.name,
    'fetchExactPgn': decision.fetchExactPgn,
    'preserveUserCursor': decision.preserveUserCursor,
    'keepVisibleBoardUntilFetched':
        state.fen == before.fen && state.pgn == before.pgn,
    'epoch': state.epoch,
    'seq': state.seq,
    'ply': state.ply,
    'fen': state.fen,
    'lastMove': state.lastMove,
    'lastMoveTime': state.lastMoveTime,
    'clockWhite': state.clockWhite,
    'clockBlack': state.clockBlack,
    'status': state.status,
  };
  for (final MapEntry(:key, :value) in expected.entries) {
    if (key == 'derivedInitialPly') {
      expect(before.ply, value);
    } else {
      expect(actual.keys, contains(key));
      expect(actual[key], value, reason: key);
    }
  }
  // The notation always leads to the position shown.
  expect(LiveBoardState.fromPgn(state.pgn!).ply, state.ply);
}

const _san = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6'];
const _start = 1798560000000;

({String fen, String uci, String pgn}) _after(int plies) {
  Position position = Chess.initial;
  var uci = '';
  final moves = StringBuffer();
  for (final (i, san) in _san.take(plies).indexed) {
    final move = position.parseSan(san)!;
    uci = move.uci;
    position = position.playUnchecked(move);
    moves.write('${i.isEven ? '${i ~/ 2 + 1}. ' : ''}$san ');
  }
  return (fen: position.fen, uci: uci, pgn: '$moves*');
}

Json _board(int plies, {String id = 'g', String st = '*', bool? cor}) => {
  'id': id,
  'bn': 1,
  'ply': plies,
  'st': st,
  'fen': _after(plies).fen,
  'lm': _after(plies).uci,
  'mt': _start + plies * 10000,
  if (cor != null) 'cor': cor,
};

LiveGameUpdate _row(int plies, {String status = '*'}) => LiveGameUpdate(
  gameId: 'g',
  pgn: _after(plies).pgn,
  fen: _after(plies).fen,
  lastMove: _after(plies).uci,
  lastMoveTime:
      DateTime.fromMillisecondsSinceEpoch(
        _start + plies * 10000,
        isUtc: true,
      ).toIso8601String(),
  status: status,
  isFullRow: true,
);

class _Sink implements WebSocketSink {
  _Sink(this._answer);

  final void Function(String) _answer;
  final sent = <Object?>[];
  bool closed = false;

  @override
  void add(Object? data) {
    sent.add(data);
    if (data == 'ping') _answer('pong');
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async =>
      closed = true;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Socket implements WebSocketChannel {
  _Socket(this.uri);

  final Uri uri;
  final _messages = StreamController<Object?>();

  @override
  late final _Sink sink = _Sink(_messages.add);
  @override
  Future<void> get ready async {}
  @override
  Stream<Object?> get stream => _messages.stream;

  void say(Json frame) => _messages.add(jsonEncode(frame));
  void frame(String type, int seq, List<Json> boards, {String epoch = 'e1'}) =>
      say({
        't': type,
        'epoch': epoch,
        'seq': seq,
        'pubAt': _start + 100000 + seq,
        'doAt': _start + 100020 + seq,
        'boards': boards,
      });
  void drop() => _messages.close();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Server {
  LiveWsConfig? config = const LiveWsConfig(enabled: true, rolloutPct: 100);
  final sockets = <_Socket>[];

  LiveWsClient client([LiveWsMode mode = LiveWsMode.auto]) => LiveWsClient(
    mode: mode,
    random: Random(1),
    bucket: () async => 50,
    fetchConfig: () async => config ?? (throw Exception('down')),
    connect: (uri) {
      sockets.add(_Socket(uri));
      return sockets.last;
    },
  );
}

void _run(void Function(FakeAsync async) body) => fakeAsync(
  body,
  initialTime: DateTime.fromMillisecondsSinceEpoch(_start + 100000),
);

void main() {
  group('contract live-durable-objects-v1', () {
    final fixtures =
        ((jsonDecode(
                      File(
                        'test/fixtures/live_durable_objects_v1_fixtures.json',
                      ).readAsStringSync(),
                    )
                    as Json)['fixtures']
                as List)
            .cast<Json>();

    test('has all 17 cases', () => expect(fixtures, hasLength(17)));

    for (final fixture in fixtures) {
      final cases = (fixture['subcases'] as List?)?.cast<Json>() ?? [fixture];
      for (final json in cases) {
        test('${fixture['id']} ${json['name'] ?? ''}', () {
          var state =
              json['initial'] == null
                  ? LiveBoardState.fromPgn(json['rehydrateFromPgn'] as String)
                  : _state(json['initial'] as Json);
          final steps = (json['sequence'] as List?)?.cast<Json>();
          if (steps == null) {
            final decision = reduceLiveBoard(
              state,
              _incoming(json['incoming'] as Json),
            );
            return _expect(decision, json['expected'] as Json, state);
          }
          for (final step in steps) {
            final decision = reduceLiveBoard(state, _incoming(step));
            _expect(decision, {
              'action': step['expectAction'],
              if (step.containsKey('expectStatus'))
                'status': step['expectStatus'],
              if (step.containsKey('expectPly')) 'ply': step['expectPly'],
              if (step.containsKey('expectFetchExactPgn'))
                'fetchExactPgn': step['expectFetchExactPgn'],
            }, state);
            state = decision.state;
          }
        });
      }
    }
  });

  test('a clock tick of the stream does not void the result of the table', () {
    var state = LiveBoardState.fromPgn(_after(4).pgn);
    LiveBoardIncoming at(int ms, Json board, {int? seq}) => LiveBoardIncoming(
      source: seq == null ? LiveBoardSource.db : LiveBoardSource.stream,
      epoch: seq == null ? null : 'e1',
      seq: seq,
      at: _start + ms,
      streamAlive: true,
      board: LiveWireBoard.tryParse(board)!,
    );
    for (final step in [
      at(0, _board(4), seq: 1),
      at(1000, _board(4, st: '1-0')),
      at(3000, {..._board(4), 'cw': 40}, seq: 2),
      at(6500, _board(4, st: '1-0')),
    ]) {
      state = reduceLiveBoard(state, step).state;
    }
    expect((state.status, state.clockWhite), ('1-0', 40));
  });

  test('the notation carries the result in its header and at its end', () {
    const header = '[Event "Test"]\n[Result "*"]\n\n';
    final before = LiveBoardState.fromPgn('$header${_after(4).pgn}');
    for (final (plies, result) in [(5, '1-0'), (4, '1/2-1/2')]) {
      final after = reduceLiveBoard(
        before,
        LiveBoardIncoming(
          source: LiveBoardSource.stream,
          board: LiveWireBoard.tryParse(_board(plies, st: result))!,
        ),
      );
      expect(after.state.pgn, contains('[Result "$result"]'));
      expect(after.state.pgn, endsWith(' $result'));
      expect(LiveBoardState.fromPgn(after.state.pgn!).ply, plies);
    }
  });

  group('who gets the stream', () {
    test('config, allow and deny lists, rollout and the address', () {
      final config = LiveWsConfig.fromJson({
        'enabled': true,
        'rolloutPct': 25,
        'wsBase': 'wss://live.chessever.com',
        'allowRounds': ['yes'],
        'denyRounds': ['no'],
      });
      bool allows(String round, int bucket, [String? address]) =>
          config.allows(round, mode: LiveWsMode.parse(address), bucket: bucket);
      expect([allows('r', 24), allows('r', 25)], [true, false]);
      expect([allows('yes', 99), allows('no', 0)], [true, false]);
      expect([allows('r', 99, '1'), allows('r', 99, 'shadow')], [true, true]);
      expect([allows('r', 0, '0'), allows('no', 0, '1')], [false, false]);
      expect(
        const LiveWsConfig(
          enabled: false,
          rolloutPct: 100,
        ).allows('r', mode: LiveWsMode.on, bucket: 0),
        isFalse,
      );
      expect(liveWsBucket('a'), liveWsBucket('a'));
      expect({
        for (var i = 0; i < 2000; i++) liveWsBucket('reader $i'),
      }, hasLength(100));
    });

    test('no config means no socket, and the server can switch it off', () {
      _run((async) {
        final server = _Server()..config = null;
        final client = server.client()..watch('r', 'g');
        async.elapse(const Duration(minutes: 1));
        expect(server.sockets, isEmpty);
        server.config = const LiveWsConfig(enabled: true, rolloutPct: 100);
        async.elapse(const Duration(minutes: 6));
        expect(server.sockets, hasLength(1));
        server.config = const LiveWsConfig(enabled: false);
        async.elapse(const Duration(minutes: 2));
        expect(server.sockets.single.sink.closed, isTrue);
        expect(server.sockets, hasLength(1));
        client.dispose();
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('one socket per round', () {
    test('shared by all its games, told what is on screen, kept alive', () {
      _run((async) {
        final server = _Server();
        final client = server.client();
        final stops = [
          for (final id in ['a', 'b', 'a']) client.watch('r', id),
        ];
        async.elapse(const Duration(seconds: 1));
        final socket = server.sockets.single;
        expect(socket.uri.path, '/v1/round/r/ws');
        expect(socket.uri.queryParameters, {'ids': 'a,b'});
        client.watch('r', 'c');
        stops[1]();
        stops[0]();
        async.elapse(const Duration(seconds: 1));
        expect(jsonDecode(socket.sink.sent.single! as String), {
          't': 'vp',
          'ids': ['a', 'c'],
        });
        async.elapse(const Duration(seconds: 25));
        expect(socket.sink.sent.last, 'ping');
        client.dispose();
        expect(socket.sink.closed, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('resumes where it was, but asks anew for games it has not kept', () {
      _run((async) {
        final server = _Server();
        final client = server.client();
        final alive = <bool>[];
        client.onAlive = (_, value) => alive.add(value);
        client.watch('r', 'g');
        async.elapse(const Duration(seconds: 1));
        server.sockets.last.frame('snap', 7, [_board(3)]);
        async.flushMicrotasks();
        server.sockets.last.drop();
        async.elapse(const Duration(milliseconds: 900));
        expect(server.sockets, hasLength(1));
        async.elapse(const Duration(seconds: 8));
        expect(alive, [true, false]);
        expect(server.sockets.last.uri.queryParameters, {
          'epoch': 'e1',
          'since': '7',
          'ids': 'g',
        });
        server.sockets.last.drop();
        async.flushMicrotasks();
        client.watch('r', 'h');
        async.elapse(const Duration(seconds: 9));
        expect(server.sockets.last.uri.queryParameters, {'ids': 'g,h'});
        client.dispose();
      });
    });

    test('takes no id the server refuses, and names few games by address', () {
      _run((async) {
        final server = _Server();
        final client = server.client();
        for (final id in ['', 'a b', 'a/b', 'x' * 65]) {
          client.watch(id, 'g');
        }
        async.elapse(const Duration(seconds: 1));
        expect(server.sockets, isEmpty);
        final games = {for (var i = 0; i < 120; i++) 'game-$i'};
        for (final id in games) {
          client.watch('r', id);
        }
        async.elapse(const Duration(seconds: 1));
        final socket = server.sockets.single;
        expect(socket.uri.queryParameters.keys, ['ids']);
        expect(socket.uri.queryParameters['ids']!.split(','), hasLength(50));
        final said = jsonDecode(socket.sink.sent.single! as String) as Json;
        expect({...said['ids'] as List}, games);
        socket.frame('snap', 3, [_board(1)]);
        async.flushMicrotasks();
        socket.drop();
        async.elapse(const Duration(seconds: 3));
        expect(server.sockets, hasLength(2));
        expect(server.sockets.last.uri.queryParameters.keys, ['ids']);
        client.dispose();
        // Long ids fill the address sooner.
        final other = server.client();
        for (var i = 0; i < 40; i++) {
          other.watch('r', '${'x' * 100}$i');
        }
        async.elapse(const Duration(seconds: 1));
        expect('${server.sockets.last.uri}'.length, lessThan(2200));
        other.dispose();
      });
    });

    test('a host that is down is tried less often after five failures', () {
      _run((async) {
        final server = _Server();
        final client = server.client()..watch('r', 'g');
        async.elapse(const Duration(milliseconds: 200));
        final waits = <int>[];
        for (var i = 0; i < 8; i++) {
          final before = server.sockets.length;
          server.sockets.last.drop();
          async.flushMicrotasks();
          var waited = 0;
          while (server.sockets.length == before && waited < 100000) {
            async.elapse(const Duration(milliseconds: 100));
            waited += 100;
          }
          waits.add(waited);
        }
        expect(waits.take(5), everyElement(inInclusiveRange(1000, 8100)));
        expect(waits.skip(5), everyElement(inInclusiveRange(45000, 67600)));
        client.dispose();
      });
    });

    test('shadow measures and shows nothing', () {
      _run((async) {
        final server = _Server();
        final client = server.client(LiveWsMode.shadow);
        client.onFrame = (_, _) => fail('painted');
        client.onAlive = (_, _) => fail('relied on');
        client.watch('r', 'g');
        async.elapse(const Duration(seconds: 1));
        server.sockets.last
          ..frame('snap', 1, [_board(3)])
          ..frame('d', 2, [_board(4)]);
        async.flushMicrotasks();
        final report = client.latency.report();
        expect((report['doAt-pubAt']! as Map)['p95'], 20);
        client.dispose();
      });
    });
  });

  test('cards show the stream at once and fall back without going blank', () {
    _run((async) {
      final server = _Server();
      var asked = 0, table = 3;
      final rows = LiveRoundRows((_) async {
        asked++;
        return (at: clock.now(), rows: {'g': _row(table)});
      }, stream: server.client());
      LiveRoundRow? shown;
      rows.watch('r', 'g', (row) => shown = row);
      async.elapse(const Duration(seconds: 1));
      expect(shown!.row.fen, _after(3).fen);
      server.sockets.last
        ..frame('snap', 1, [_board(4)])
        // Two moves at once: a card needs no notation to show them.
        ..frame('d', 2, [_board(6)]);
      async.flushMicrotasks();
      expect(shown!.row.fen, _after(6).fen);
      expect(rows.covers('g'), isTrue);

      asked = 0;
      async.elapse(const Duration(minutes: 1));
      expect(asked, inInclusiveRange(5, 7));
      expect(shown!.row.fen, _after(6).fen);

      asked = 0;
      server.sockets.last.say({'t': 'bye', 'reason': 'deploy'});
      async.elapse(const Duration(seconds: 1));
      expect(asked, 1);
      expect(rows.isStreamed('r', 'g'), isFalse);
      expect(shown!.row.fen, _after(6).fen);
      table = 7;
      async.elapse(const Duration(seconds: 4));
      expect(shown!.row.fen, _after(7).fen);
      rows.dispose();
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('an open board alone asks for a round only while it is streamed', () {
    _run((async) {
      final server = _Server()..config = const LiveWsConfig(enabled: true);
      var asked = 0;
      final rows = LiveRoundRows((_) async {
        asked++;
        return (at: clock.now(), rows: {'g': _row(3)});
      }, stream: server.client());
      final heard = <LiveBoardIncoming>[];
      final stop = rows.follow('r', 'g', heard.add);
      async.elapse(const Duration(minutes: 1));
      expect((asked, server.sockets.length), (0, 0));

      // With the rail beside it, it hears what the rail asks for.
      final close = rows.watch('r', 'g', (_) {});
      async.elapse(const Duration(seconds: 1));
      expect((asked, heard.length), (1, 1));
      close();
      async.elapse(const Duration(minutes: 1));
      expect(asked, 1);

      server.config = const LiveWsConfig(enabled: true, rolloutPct: 100);
      async.elapse(const Duration(minutes: 1, seconds: 10));
      server.sockets.single.frame('snap', 1, [_board(4)]);
      async.elapse(const Duration(seconds: 30));
      expect(asked, greaterThan(1));
      stop();
      async.elapse(const Duration(seconds: 10));
      asked = 0;
      async.elapse(const Duration(minutes: 1));
      expect(asked, 0);
      expect(server.sockets.single.sink.closed, isTrue);
      rows.dispose();
      expect(async.pendingTimers, isEmpty);
    });
  });

  group('an open board', () {
    late String pgn;
    late String status;
    late List<LiveGameUpdate> applied;
    late int reads;
    late LiveGameUpdate table;
    late bool streamed;

    late int ended;

    LiveBoardFollower follower() => LiveBoardFollower(
      onEnd: () => ended++,
      gameId: 'g',
      random: Random(1),
      isStreamed: () => streamed,
      view: () => (pgn: pgn, game: null, hasUserVariation: false),
      readExact: (_) async {
        reads++;
        return table;
      },
      apply: (row, {confirmed = false}) {
        applied.add(row);
        pgn = row.pgn!;
        status = row.status!;
      },
    );
    LiveBoardIncoming frame(int seq, Json board) => LiveBoardIncoming(
      source: LiveBoardSource.stream,
      epoch: 'e1',
      seq: seq,
      at: _start + seq,
      streamAlive: true,
      board: LiveWireBoard.tryParse(board)!,
    );
    int ply() => LiveBoardState.fromPgn(pgn).ply;

    setUp(() {
      pgn = _after(3).pgn;
      status = '*';
      applied = [];
      reads = 0;
      ended = 0;
      table = _row(3);
      streamed = true;
    });

    test('plays the next moves without a read', () {
      final board = follower();
      board
        ..take(frame(1, _board(4)))
        ..take(frame(2, _board(5)))
        ..take(frame(3, _board(5, st: '1-0')));
      expect((ply(), status, reads), (5, '1-0', 0));
      expect(resolveFinalPositionFromPgn(pgn)!.lastMoveUci, 'f1b5');
      board.dispose();
    });

    test('a gap is read once, and again until the table has it', () {
      _run((async) {
        final board = follower();
        for (final (seq, plies) in [(1, 5), (2, 6), (3, 7)]) {
          board.take(frame(seq, _board(plies)));
        }
        async.elapse(const Duration(seconds: 1));
        expect(ply(), 3);
        // The table is one move behind the stream: that move is known.
        table = _row(7);
        board.take(frame(4, _board(8)));
        async.elapse(const Duration(seconds: 10));
        expect(ply(), 8);
        expect(reads, lessThan(6));
        final before = reads;
        async.elapse(const Duration(minutes: 1));
        expect(reads, before);
        board.dispose();
      });
    });

    test('a correction takes back what the table withdrew as well', () {
      _run((async) {
        pgn = _after(5).pgn;
        table = _row(5);
        final board = follower();
        board.take(frame(1, _board(4, cor: true)));
        async.elapse(const Duration(milliseconds: 300));
        expect(ply(), 5);
        table = _row(4);
        async.elapse(const Duration(seconds: 3));
        expect(ply(), 4);
        final before = reads;
        // The mark can stay on every later frame.
        board.take(frame(2, _board(4, cor: true)));
        async.elapse(const Duration(seconds: 20));
        expect(reads, before);
        board.dispose();
      });
    });

    test('a move that comes during the reading gets its full time', () {
      _run((async) {
        final board = follower();
        board.take(frame(1, _board(5)));
        // The table stands still for almost as long as one gap is read.
        async.elapse(const Duration(seconds: 9));
        final before = reads;
        board.take(frame(2, _board(7)));
        async.elapse(const Duration(seconds: 10));
        expect(reads - before, greaterThan(3));
        table = _row(7);
        async.elapse(const Duration(seconds: 12));
        expect(ply(), 7);
        board.dispose();
      });
    });

    test(
      'the official row of a move keeps the fresher clocks of the stream',
      () {
        final board = follower();
        board.take(frame(1, {..._board(4), 'cw': 50, 'cb': 40}));
        final fresh = {..._board(4), 'cw': 48, 'mt': _start + 41000};
        board.take(frame(2, {...fresh, 'st': '1-0'}));
        for (final clocks in [(50, 40), (null, null)]) {
          board.takeRow(
            LiveGameUpdate(
              gameId: 'g',
              pgn: _after(4).pgn,
              fen: _after(4).fen,
              lastMove: _after(4).uci,
              lastMoveTime: _row(4).lastMoveTime,
              lastClockWhite: clocks.$1,
              lastClockBlack: clocks.$2,
              status: '*',
              players: const ['official'],
              isFullRow: true,
            ),
            LiveBoardSource.realtime,
            passed: () => fail('judged here'),
          );
          final shown = applied.last;
          expect((shown.lastClockWhite, shown.lastClockBlack), (48, 40));
          expect(
            DateTime.parse(shown.lastMoveTime!).millisecondsSinceEpoch,
            _start + 41000,
          );
          expect((shown.status, shown.pgn), ('1-0', _after(4).pgn));
          expect(shown.players, const ['official']);
        }
        board.dispose();
      },
    );

    test('a finished game is let go soon, one that goes on is not', () {
      _run((async) {
        final board = follower();
        board.take(frame(1, _board(4, st: '1-0')));
        async.elapse(const Duration(seconds: 10));
        board.take(frame(2, _board(5)));
        async.elapse(const Duration(minutes: 1));
        expect(ended, 0);
        board.take(frame(3, _board(5, st: '0-1')));
        async.elapse(const Duration(seconds: 16));
        expect(ended, 1);
        board.dispose();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test(
      'a late row never undoes the stream, the official one replaces it',
      () {
        final board = follower()..take(frame(1, _board(4)));
        var passed = 0;
        void put(LiveGameUpdate row) => board.takeRow(
          row,
          LiveBoardSource.realtime,
          passed: () => passed++,
        );
        put(_row(2));
        put(_row(3));
        expect((ply(), passed), (4, 0));
        put(_row(4));
        expect((pgn, passed), (_after(4).pgn, 0));
        // The table had this move and has it no more: the board's own rules
        // confirm a move taken back.
        put(_row(3));
        expect(passed, 1);
        board.dispose();
      },
    );
  });
}
