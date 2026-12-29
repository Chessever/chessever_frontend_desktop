import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever/services/live_stream/live_board_reducer.dart';
import 'package:chessever/web/live_ws_page.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// The live stream of a round (live.chessever.com): one WebSocket per watched
/// round, shared by every card, rail row and board that shows one of its
/// games. Wire format: live-durable-objects-v1.
///
/// It only ever adds speed. Without it (switched off, not rolled out, not
/// reachable, nothing published) the app lives on /api/live-round and
/// Realtime as before.

/// How this page wants the stream; `?live_ws=` in the address of the website.
enum LiveWsMode {
  /// As the server rolls it out.
  auto,

  /// `0`: never.
  off,

  /// `1`: whatever the rollout share. The server's off switch still counts.
  on,

  /// `shadow`: connect and measure, but show nothing of it.
  shadow;

  static LiveWsMode parse(String? value) => switch (value) {
    '0' => off,
    '1' => on,
    'shadow' => shadow,
    _ => auto,
  };
}

/// The ids the server takes; any other would be refused again and again.
final _roundId = RegExp(r'^[\w-]{1,64}$');

bool isLiveRoundId(String id) => _roundId.hasMatch(id);

@immutable
class LiveWsConfig {
  const LiveWsConfig({
    required this.enabled,
    this.rolloutPct = 0,
    this.wsBase = _defaultWsBase,
    this.allowRounds = const {},
    this.denyRounds = const {},
  });

  factory LiveWsConfig.fromJson(Map<String, dynamic> json) {
    Set<String> ids(String key) => {
      ...?(json[key] as List?)?.whereType<String>(),
    };
    final base = json['wsBase'];
    return LiveWsConfig(
      enabled: json['enabled'] == true,
      rolloutPct: (json['rolloutPct'] as num?)?.toDouble() ?? 0,
      wsBase:
          base is String && base.startsWith('wss://') ? base : _defaultWsBase,
      allowRounds: ids('allowRounds'),
      denyRounds: ids('denyRounds'),
    );
  }

  static const _defaultWsBase = 'wss://live.chessever.com';

  final bool enabled;
  final num rolloutPct;
  final String wsBase;
  final Set<String> allowRounds;
  final Set<String> denyRounds;

  /// [bucket] is this installation's place from 0 to 99, always the same.
  bool allows(String roundId, {required LiveWsMode mode, required int bucket}) {
    if (mode == LiveWsMode.off || !enabled || denyRounds.contains(roundId)) {
      return false;
    }
    return mode != LiveWsMode.auto ||
        allowRounds.contains(roundId) ||
        bucket < rolloutPct;
  }
}

/// The place of an installation in the rollout (FNV-1a).
int liveWsBucket(String installationId) {
  var hash = 0x811c9dc5;
  for (final unit in installationId.codeUnits) {
    hash ^= unit;
    // Times 0x01000193, in steps that stay exact in every number type.
    hash =
        (hash +
            (hash << 1) +
            (hash << 4) +
            (hash << 7) +
            (hash << 8) +
            (hash << 24)) &
        0xffffffff;
  }
  return hash % 100;
}

@immutable
class LiveWsFrame {
  const LiveWsFrame({
    required this.isSnapshot,
    required this.epoch,
    required this.seq,
    required this.pubAt,
    required this.doAt,
    required this.boards,
  });

  static LiveWsFrame? tryParse(Map<String, dynamic> json) {
    final epoch = json['epoch'], seq = json['seq'], boards = json['boards'];
    if (epoch is! String || seq is! num || boards is! List) return null;
    int time(String key) => (json[key] as num?)?.toInt() ?? 0;
    return LiveWsFrame(
      isSnapshot: json['t'] == 'snap',
      epoch: epoch,
      seq: seq.toInt(),
      pubAt: time('pubAt'),
      doAt: time('doAt'),
      boards: boards
          .map(LiveWireBoard.tryParse)
          .nonNulls
          .toList(growable: false),
    );
  }

  final bool isSnapshot;
  final String epoch;
  final int seq;
  final int pubAt;
  final int doAt;
  final List<LiveWireBoard> boards;
}

/// What the rows of the cards need from the stream.
abstract interface class LiveRoundStream {
  /// Takes a frame; answers whether anything on screen changed.
  set onFrame(bool Function(String roundId, LiveWsFrame frame) value);

  /// Whether the round is streamed at the moment.
  set onAlive(void Function(String roundId, bool alive) value);

  /// False while the app is hidden: the sockets close then.
  set active(bool value);

  /// Streams [gameId] while something shows it. Returns how to stop.
  void Function() watch(String roundId, String gameId);

  void dispose();
}

/// How long moves took to arrive, in memory only. The website shows it in the
/// browser console as `chesseverLive()` while `?live_ws=1` or `shadow` is set.
class LiveLatency {
  static const _kept = 500;

  final Map<String, List<int>> _samples = {};
  final Map<String, int> counts = {};

  void count(String what) =>
      counts.update(what, (n) => n + 1, ifAbsent: () => 1);

  void add(String what, int milliseconds) {
    final samples = _samples[what] ??= [];
    if (samples.length == _kept) samples.removeAt(0);
    samples.add(milliseconds);
    count(what);
  }

  Map<String, Object> report() => {
    'counts': {...counts},
    for (final MapEntry(key: what, value: samples) in _samples.entries)
      what: _summary(samples),
  };

  static Map<String, int> _summary(List<int> samples) {
    final sorted = [...samples]..sort();
    int at(double share) =>
        sorted[((sorted.length * share).ceil() - 1).clamp(
          0,
          sorted.length - 1,
        )];
    return {
      'n': sorted.length,
      'min': sorted.first,
      'p50': at(0.5),
      'p95': at(0.95),
      'max': sorted.last,
    };
  }
}

class LiveWsClient implements LiveRoundStream {
  LiveWsClient({
    required this.fetchConfig,
    required this.connect,
    required this.bucket,
    this.mode = LiveWsMode.auto,
    this.afterPaint,
    LiveLatency? latency,
    Random? random,
  }) : latency = latency ?? LiveLatency(),
       _random = random ?? Random();

  final Future<LiveWsConfig> Function() fetchConfig;
  final WebSocketChannel Function(Uri) connect;
  final Future<int> Function() bucket;
  final LiveWsMode mode;

  /// Runs the callback once what changed is on screen.
  final void Function(VoidCallback)? afterPaint;
  final LiveLatency latency;
  final Random _random;

  static const Duration keepAlive = Duration(seconds: 25);

  /// Nothing heard for so long, not even a pong: the line is dead.
  static const Duration silentAfter = Duration(seconds: 60);

  /// Cards built or scrolled into view together are asked for together.
  static const Duration gather = Duration(milliseconds: 100);

  /// A page change drops all cards for a moment; the socket outlives that.
  static const Duration linger = Duration(seconds: 5);
  static const Duration configPause = Duration(minutes: 1);
  static const Duration configRetry = Duration(minutes: 5);
  static const Duration _limit = Duration(seconds: 8);
  static const int mostGames = 250;

  /// What fits into the address of a connection; the rest is said over it.
  static const int mostGamesInAddress = 50;
  static const int longestGamesInAddress = 2048;

  /// A host that is down is left alone after so many failures in a row.
  static const int quickRetries = 5;
  static const Duration longRetry = Duration(seconds: 45);

  final Map<String, _RoundSocket> _rounds = {};
  LiveWsConfig? _config;
  int _bucket = 100;
  bool _readingConfig = false;
  DateTime? _nextConfigAt;
  Timer? _configTimer;
  bool _active = true;
  bool _disposed = false;

  @override
  bool Function(String, LiveWsFrame)? onFrame;
  @override
  void Function(String, bool)? onAlive;

  @override
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    if (!value) _configTimer?.cancel();
    _rounds.removeWhere((_, round) {
      if (round._shown.isEmpty) round.close();
      return round._shown.isEmpty;
    });
    for (final round in _rounds.values.toList()) {
      value ? round.wake() : round.close();
    }
    if (value) _readConfig();
  }

  @override
  void Function() watch(String roundId, String gameId) {
    if (mode == LiveWsMode.off || _disposed || !isLiveRoundId(roundId)) {
      return () {};
    }
    final round = _rounds.putIfAbsent(
      roundId,
      () => _RoundSocket(this, roundId),
    )..show(gameId);
    _readConfig();
    var stopped = false;
    return () {
      if (stopped) return;
      stopped = true;
      round.hide(gameId);
    };
  }

  bool _allows(String roundId) =>
      _active &&
      !_disposed &&
      (_config?.allows(roundId, mode: mode, bucket: _bucket) ?? false);

  /// Also how the server's off switch reaches an open page.
  Future<void> _readConfig() async {
    if (_disposed || !_active || _rounds.isEmpty || _readingConfig) return;
    final now = clock.now();
    final next = _nextConfigAt;
    if (next != null && now.isBefore(next)) {
      if (!(_configTimer?.isActive ?? false)) {
        _configTimer = Timer(next.difference(now), _readConfig);
      }
      return;
    }
    _readingConfig = true;
    var pause = configPause;
    try {
      if (_config == null) _bucket = await bucket();
      _config = await fetchConfig().timeout(_limit);
    } catch (_) {
      // Streams that run go on; without a first answer there are none.
      latency.count('configFailed');
      pause = configRetry;
    }
    _readingConfig = false;
    if (_disposed) return;
    _nextConfigAt = clock.now().add(pause * (0.9 + _random.nextDouble() * 0.2));
    for (final round in _rounds.values.toList()) {
      _allows(round.id) ? round.wake() : round.close();
    }
    unawaited(_readConfig());
  }

  void _take(String roundId, LiveWsFrame frame, {required bool isNew}) {
    final now = clock.now().millisecondsSinceEpoch;
    latency.count(frame.isSnapshot ? 'snapshots' : 'deltas');
    // Snapshots, resumed frames and boards scrolled into view are old news.
    final measured = isNew && !frame.isSnapshot && frame.pubAt > 0;
    if (measured) {
      latency
        ..add('doAt-pubAt', frame.doAt - frame.pubAt)
        ..add('recvAt-pubAt', now - frame.pubAt)
        ..add('recvAt-doAt', now - frame.doAt);
    }
    if (mode == LiveWsMode.shadow) return;
    final changed = onFrame?.call(roundId, frame) ?? false;
    if (measured && changed) {
      afterPaint?.call(
        () => latency.add(
          'paintAt-pubAt',
          clock.now().millisecondsSinceEpoch - frame.pubAt,
        ),
      );
    }
  }

  void _setAlive(String roundId, bool alive) {
    if (mode != LiveWsMode.shadow) onAlive?.call(roundId, alive);
  }

  @override
  void dispose() {
    _disposed = true;
    _configTimer?.cancel();
    for (final round in _rounds.values.toList()) {
      round.close();
    }
    _rounds.clear();
  }
}

class _RoundSocket {
  _RoundSocket(this._client, this.id);

  final LiveWsClient _client;
  final String id;
  final Map<String, int> _shown = {};

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Timer? _connectTimer;
  Timer? _keepAliveTimer;
  Timer? _viewportTimer;
  Timer? _lingerTimer;

  /// What the server was last told to send; null for the whole round.
  Set<String>? _asked;
  String? _epoch;
  int _seq = -1;
  int _failures = 0;
  bool _alive = false;
  DateTime? _heardAt;
  DateTime? _connectedAt;

  /// More games than a list may name: the whole round, then.
  Set<String>? get _viewport =>
      _shown.length > LiveWsClient.mostGames ? null : _shown.keys.toSet();

  void show(String gameId) {
    _lingerTimer?.cancel();
    final isNew = !_shown.containsKey(gameId);
    _shown.update(gameId, (count) => count + 1, ifAbsent: () => 1);
    if (isNew) _tellViewport();
    wake();
  }

  void hide(String gameId) {
    final left = (_shown[gameId] ?? 1) - 1;
    if (left > 0) {
      _shown[gameId] = left;
      return;
    }
    _shown.remove(gameId);
    if (_shown.isNotEmpty) return _tellViewport();
    _lingerTimer?.cancel();
    _lingerTimer = Timer(LiveWsClient.linger, () {
      close();
      _client._rounds.remove(id);
    });
  }

  /// As many of [ids] as fit into an address.
  static Set<String> _forAddress(Set<String> ids) {
    final fitting = <String>{};
    var length = 0;
    for (final id in ids) {
      length += Uri.encodeQueryComponent(id).length + 3; // An encoded comma.
      if (fitting.length == LiveWsClient.mostGamesInAddress ||
          length > LiveWsClient.longestGamesInAddress) {
        break;
      }
      fitting.add(id);
    }
    return fitting;
  }

  void _tellViewport() {
    if (_channel == null || (_viewportTimer?.isActive ?? false)) return;
    _viewportTimer = Timer(LiveWsClient.gather, () {
      final ids = _viewport;
      if (_shown.isEmpty || setEquals(ids, _asked)) return;
      _asked = ids;
      _send(jsonEncode({'t': 'vp', 'ids': ids?.toList()}));
    });
  }

  void _send(String message) {
    try {
      _channel?.sink.add(message);
    } catch (_) {
      _lost();
    }
  }

  /// Connects unless it already is, or must not.
  void wake() {
    if (_channel != null ||
        (_connectTimer?.isActive ?? false) ||
        _shown.isEmpty ||
        !_client._allows(id)) {
      return;
    }
    _connectTimer = Timer(LiveWsClient.gather, _open);
  }

  void _open() {
    if (_channel != null || _shown.isEmpty || !_client._allows(id)) return;
    final all = _viewport;
    final ids = all == null ? null : _forAddress(all);
    final isPart = ids?.length != all?.length;
    final asked = _asked;
    // Resuming brings only what changed since, so it is for the games the
    // last connection has kept current.
    final resumes =
        !isPart &&
        _epoch != null &&
        (asked == null || (ids != null && asked.containsAll(ids)));
    _asked = ids;
    if (!resumes) _seq = -1;
    final uri = Uri.parse(
      '${_client._config!.wsBase}/v1/round/${Uri.encodeComponent(id)}/ws',
    ).replace(
      queryParameters: {
        if (resumes) ...{'epoch': _epoch!, 'since': '$_seq'},
        if (ids != null) 'ids': ids.join(','),
      },
    );
    try {
      final channel = _channel = _client.connect(uri);
      _heardAt = _connectedAt = clock.now();
      _client.latency.count('connects');
      // A refused connection also ends the stream below.
      channel.ready.then((_) {
        if (isPart && identical(_channel, channel)) _tellViewport();
      }).ignore();
      _subscription = channel.stream.listen(
        _hear,
        onError: (_) => _lost(),
        onDone: _lost,
        cancelOnError: true,
      );
      _keepAliveTimer = Timer.periodic(LiveWsClient.keepAlive, (_) {
        if (clock.now().difference(_heardAt!) > LiveWsClient.silentAfter) {
          return _lost();
        }
        _send('ping');
      });
    } catch (_) {
      _lost();
    }
  }

  void _hear(Object? message) {
    _heardAt = clock.now();
    if (message is! String || message == 'pong') return;
    try {
      final json = jsonDecode(message);
      if (json is! Map<String, dynamic>) return;
      switch (json['t']) {
        case 'snap' || 'd':
          final frame = LiveWsFrame.tryParse(json);
          if (frame == null) return;
          final isNew = frame.epoch != _epoch || frame.seq > _seq;
          if (isNew) {
            _epoch = frame.epoch;
            _seq = frame.seq;
          }
          if (frame.boards.isNotEmpty) _setAlive(true);
          _client._take(id, frame, isNew: isNew);
        case 'ready':
          _setAlive(true);
        case 'empty':
          // Nobody publishes this round yet; the socket stays for when.
          _epoch = null;
          _setAlive(false);
        case 'bye':
          _client.latency.count('byes');
          _failures = max(_failures, 3);
          _client._nextConfigAt = null;
          _lost();
          unawaited(_client._readConfig());
      }
    } on FormatException {
      _client.latency.count('unreadable');
    }
  }

  void _setAlive(bool value) {
    if (_alive == value) return;
    _alive = value;
    _client._setAlive(id, value);
  }

  void _lost() {
    if (_channel == null) return;
    final lasted = clock.now().difference(_connectedAt!);
    _drop();
    _client.latency.count('disconnects');
    if (_shown.isEmpty || !_client._allows(id)) return;
    if (lasted > LiveWsClient.silentAfter) _failures = 0;
    // From 1 up to 8 seconds, never everybody in the same second.
    final longest = min(8, 2 << min(_failures, 2));
    final spread = _client._random.nextDouble();
    final wait =
        _failures++ < LiveWsClient.quickRetries
            ? Duration(
              milliseconds: 1000 + (spread * (longest - 1) * 1000).round(),
            )
            : LiveWsClient.longRetry * (1 + spread / 2);
    _connectTimer?.cancel();
    _connectTimer = Timer(wait, _open);
  }

  void _drop() {
    final channel = _channel;
    _channel = null;
    _keepAliveTimer?.cancel();
    _viewportTimer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (channel != null) channel.sink.close().ignore();
    _setAlive(false);
  }

  void close() {
    _connectTimer?.cancel();
    _lingerTimer?.cancel();
    _drop();
  }
}

/// `?live_ws=` as the page was opened: moving through the app rewrites the
/// address, so this is read once, at the start.
final LiveWsMode liveWsMode = LiveWsMode.parse(liveWsPageParameter());

const _bucketKey = 'live_ws_installation';

Future<int> _installationBucket() async {
  final preferences = await SharedPreferences.getInstance();
  var id = preferences.getString(_bucketKey);
  if (id == null) {
    final random = Random();
    id = [for (var i = 0; i < 4; i++) random.nextInt(1 << 30)].join('-');
    await preferences.setString(_bucketKey, id);
  }
  return liveWsBucket(id);
}

final liveRoundStreamProvider = Provider<LiveRoundStream>((ref) {
  final http.Client requests = http.Client();
  final client = LiveWsClient(
    mode: liveWsMode,
    connect: WebSocketChannel.connect,
    bucket: _installationBucket,
    fetchConfig: () async {
      final response = await requests.get(
        Uri.https('live.chessever.com', '/v1/config'),
      );
      if (response.statusCode != 200) throw http.ClientException('No config');
      return LiveWsConfig.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    },
    afterPaint: (then) {
      // The change has asked for a frame by the end of this event.
      scheduleMicrotask(() {
        if (SchedulerBinding.instance.hasScheduledFrame) {
          SchedulerBinding.instance.addPostFrameCallback((_) => then());
        }
      });
    },
  );
  if (liveWsMode == LiveWsMode.on || liveWsMode == LiveWsMode.shadow) {
    showLiveWsReport(
      () => jsonEncode({'mode': liveWsMode.name, ...client.latency.report()}),
    );
  }
  ref.onDispose(() {
    requests.close();
    client.dispose();
  });
  return client;
});
