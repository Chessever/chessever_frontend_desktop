class GroupBroadcast {
  static const String lichessDataHubWriter = 'lichess_data_hub';
  static const String chesseverDirectWriter = 'chessever_direct';

  final String id;
  final DateTime createdAt;
  final String name;
  final List<String> search;
  final int? maxAvgElo;
  final DateTime? dateStart;
  final DateTime? dateEnd;
  final String? timeControl;
  final String broadcastWriter;
  final DateTime? pinnedAt;
  final String? location;

  GroupBroadcast({
    required this.id,
    required this.createdAt,
    required this.name,
    required this.search,
    this.maxAvgElo,
    this.dateStart,
    this.dateEnd,
    this.timeControl,
    String? broadcastWriter,
    this.pinnedAt,
    this.location,
  }) : broadcastWriter = normalizeBroadcastWriter(broadcastWriter);

  factory GroupBroadcast.fromJson(Map<String, dynamic> json) => GroupBroadcast(
    id: json['id'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    name: json['name'] as String,
    search: _parseStringList(json['search']),
    maxAvgElo: _parseInt(json['max_avg_elo']),
    dateStart:
        json['date_start'] == null
            ? null
            : DateTime.parse(json['date_start'] as String),
    dateEnd:
        json['date_end'] == null
            ? null
            : DateTime.parse(json['date_end'] as String),
    timeControl: json['time_control'] as String?,
    broadcastWriter: json['broadcast_writer']?.toString(),
    pinnedAt: DateTime.tryParse(json['pinned_at']?.toString() ?? ''),
    location: _parseLocation(json),
  );

  static String normalizeBroadcastWriter(Object? value) =>
      value == chesseverDirectWriter
          ? chesseverDirectWriter
          : lichessDataHubWriter;

  String get writerAttributionLabel =>
      broadcastWriter == chesseverDirectWriter
          ? 'Powered by ChessEver'
          : 'Powered by Lichess';

  Map<String, dynamic> toJson() => {
    'id': id,
    'created_at': createdAt.toIso8601String(),
    'name': name,
    'search': search,
    'max_avg_elo': maxAvgElo,
    'date_start': dateStart?.toIso8601String(),
    'date_end': dateEnd?.toIso8601String(),
    'time_control': timeControl,
    'broadcast_writer': broadcastWriter,
    'pinned_at': pinnedAt?.toUtc().toIso8601String(),
    if (location != null) 'location': location,
  };

  @override
  String toString() =>
      'GroupBroadcast($id, $name, search:$search, elo:$maxAvgElo)';
}

int? _parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

List<String> _parseStringList(dynamic value) {
  if (value is List) {
    return value.map((item) => item.toString()).toList();
  }
  return <String>[];
}

String? _parseLocation(Map<String, dynamic> json) {
  final direct = json['location'];
  if (direct is String) {
    final trimmed = direct.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }

  final tours = json['tours'];
  if (tours is List) {
    for (final tour in tours) {
      if (tour is! Map) continue;
      final tourLocation = tour['location'];
      if (tourLocation is String) {
        final trimmed = tourLocation.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
      final info = tour['info'];
      if (info is Map) {
        final infoLocation = info['location'];
        if (infoLocation is String) {
          final trimmed = infoLocation.trim();
          if (trimmed.isNotEmpty) return trimmed;
        }
      }
    }
  }

  return null;
}
