import 'package:chessever/desktop/services/broadcast_video_streams.dart';

typedef BroadcastWatchSource = ({String scope, String id});

/// The website's address of one public Watch video.
typedef BroadcastWatchLocation =
    ({BroadcastWatchSource source, String streamId});

final _watchPath = RegExp(
  r'^/watch/(group|tour|round)/([A-Za-z0-9_-]{1,200})/([A-Za-z0-9_-]{1,80})/?$',
);
final _watchScope = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

BroadcastWatchLocation? parseBroadcastWatchPath(String path) {
  final match = _watchPath.firstMatch(path);
  if (match == null) return null;
  return (source: (scope: match[1]!, id: match[2]!), streamId: match[3]!);
}

String broadcastWatchPath(BroadcastWatchLocation location) =>
    broadcastVideoWatchUri(
      scope: location.source.scope,
      scopeId: location.source.id,
      streamId: location.streamId,
    ).path;

typedef BroadcastWatchRound =
    ({String id, String name, String tourId, String tourName, bool ongoing});

class BroadcastWatchData {
  const BroadcastWatchData({
    required this.title,
    required this.playlist,
    required this.rounds,
    required this.boundRound,
    this.eventPath,
  });

  final String title;
  final ResolvedBroadcastVideoStreams playlist;
  final List<BroadcastWatchRound> rounds;
  final BroadcastWatchRound? boundRound;
  final String? eventPath;

  /// Watch embeds use the public web playlist. Desktop also respects each
  /// stream's desktop audience selection, just as the existing Board pane does.
  List<BroadcastVideoStream> availableStreams(
    BroadcastVideoClientPlatform platform,
  ) => playlist.streams
      .where(
        (stream) =>
            broadcastStreamSupportsPlatform(
              stream,
              BroadcastVideoClientPlatform.web,
            ) &&
            broadcastStreamSupportsPlatform(stream, platform),
      )
      .toList(growable: false);

  factory BroadcastWatchData.fromJson(
    Object? value,
    BroadcastWatchSource requested,
  ) {
    if (value is! Map) throw const FormatException('Invalid Watch page');
    final playlist = ResolvedBroadcastVideoStreams.fromJson(value);
    final source = playlist.source;
    if (source?.scope != requested.scope || source?.id != requested.id) {
      throw const FormatException('Watch source does not match the address');
    }
    final rounds = <String, BroadcastWatchRound>{};
    String? eventPath;
    final tours = value['tours'];
    if (tours is List) {
      for (final section in tours.whereType<Map>()) {
        final tour = section['tour'];
        if (tour is! Map) continue;
        final tourId = _readId(tour['id']);
        if (tourId == null) continue;
        final tourName = _readText(tour['name']) ?? 'Event';
        if (_readId(tour['slug']) case final slug?) {
          eventPath ??= Uri(pathSegments: ['', 'broadcast', slug, tourId]).path;
        }
        if (section['rounds'] case final List entries) {
          for (final round in entries.whereType<Map>()) {
            final id = _readId(round['id']);
            if (id == null || rounds.containsKey(id)) continue;
            rounds[id] = (
              id: id,
              name: _readText(round['name']) ?? 'Round',
              tourId: tourId,
              tourName: tourName,
              ongoing: round['ongoing'] == true,
            );
          }
        }
      }
    }

    // Only show a board section if the Watch catalog binds this video to a
    // known round. A round URL can bind itself when no explicit id is provided.
    final roundId =
        value['roundId'] ?? (requested.scope == 'round' ? requested.id : null);
    return BroadcastWatchData(
      title: _readText(value['title']) ?? 'Watch',
      playlist: playlist,
      rounds: List.unmodifiable(rounds.values),
      boundRound: rounds[_readId(roundId)],
      eventPath: eventPath,
    );
  }

  static String? _readId(Object? value) =>
      value is String && _watchScope.hasMatch(value) ? value : null;

  static String? _readText(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}

Uri broadcastWatchEndpoint(Uri base, BroadcastWatchSource source) {
  if (!const {'group', 'tour', 'round'}.contains(source.scope) ||
      !_watchScope.hasMatch(source.id)) {
    throw ArgumentError.value(source, 'source', 'Invalid Watch source');
  }
  return base.replace(
    pathSegments: [
      ...base.pathSegments.where((segment) => segment.isNotEmpty),
      'api',
      'broadcast',
      'watch',
      source.scope,
      source.id,
    ],
  );
}
