import 'dart:convert';

import 'package:chessever/utils/awarded_points.dart';
import 'package:chessever/utils/online_play.dart';

class Games {
  final String id;
  final String roundId;
  final String roundSlug;
  final String tourId;
  final String tourSlug;
  final String? tourName;
  final String? eventName;
  final String? name;
  final String? fen;
  final List<Player>? players;
  final String? lastMove;
  final int? thinkTime;
  final String? status;
  final String? pgn;
  final List<String>? search;
  final int? boardNr;
  final DateTime? lastMoveTime;
  final DateTime? gameDay;
  final int? lastClockWhite;
  final int? lastClockBlack;
  final DateTime? dateStart;
  final String? timeStart;
  final DateTime? roundStartsAt;
  final String? roundName;
  final String? eco;
  final String? openingName;
  final String?
  timeControl; // From group_broadcasts: 'standard', 'rapid', 'blitz'
  /// Raw tournament time control text (`tours.info->>'tc'`), e.g.
  /// `90 min / 40 moves + 30 min + 30 sec / move`. The only source we have for
  /// a spec-legal PGN `TimeControl` tag; [timeControl] is a speed category.
  final String? timeControlText;

  /// The FIDE list the game's own section declares: `tours.info.fideTC`
  /// (`fideTc` on older rows). `standard`, `rapid` or `blitz`. Read it with
  /// `resolveTourFidePool`: Lichess pre-fills `standard`.
  final String? fideTimeControl;

  /// The name of the game's section (`tours.name`), which can tell a cloned
  /// clock from the section's own. Selects ask for it as `section_name`;
  /// [tourName] is the same column where a list also shows it, so a row
  /// that carries only that (one cached by an older build) still has its name.
  final String? sectionName;

  /// Whether the event is played online, where the query asked for its
  /// location (Head to Head); null where it did not.
  final bool? playedOnline;
  final int? avgElo; // From tours: average ELO of the tournament

  /// `group_broadcasts.id` of the event this game belongs to, when the select
  /// embedded it. Smart events group their games by it.
  final String? groupBroadcastId;
  final int? eventMaxAvgElo;
  final DateTime? eventDateStart;
  final DateTime? eventDateEnd;

  Games({
    required this.id,
    required this.roundId,
    required this.roundSlug,
    required this.tourId,
    required this.tourSlug,
    this.tourName,
    this.eventName,
    this.name,
    this.fen,
    this.players,
    this.lastMove,
    this.thinkTime,
    this.status,
    this.pgn,
    this.search,
    this.boardNr,
    this.lastMoveTime,
    this.gameDay,
    this.lastClockWhite,
    this.lastClockBlack,
    this.dateStart,
    this.timeStart,
    this.roundStartsAt,
    this.roundName,
    this.eco,
    this.openingName,
    this.timeControl,
    this.timeControlText,
    this.fideTimeControl,
    this.sectionName,
    this.playedOnline,
    this.avgElo,
    this.groupBroadcastId,
    this.eventMaxAvgElo,
    this.eventDateStart,
    this.eventDateEnd,
  });

  Games copyWith({
    String? id,
    String? roundId,
    String? roundSlug,
    String? tourId,
    String? tourSlug,
    String? tourName,
    String? eventName,
    String? name,
    String? fen,
    List<Player>? players,
    String? lastMove,
    int? thinkTime,
    String? status,
    String? pgn,
    List<String>? search,
    int? boardNr,
    DateTime? lastMoveTime,
    DateTime? gameDay,
    int? lastClockWhite,
    int? lastClockBlack,
    DateTime? dateStart,
    String? timeStart,
    DateTime? roundStartsAt,
    String? roundName,
    String? eco,
    String? openingName,
    String? timeControl,
    String? timeControlText,
    String? fideTimeControl,
    String? sectionName,
    bool? playedOnline,
    int? avgElo,
    String? groupBroadcastId,
    int? eventMaxAvgElo,
    DateTime? eventDateStart,
    DateTime? eventDateEnd,
  }) {
    return Games(
      id: id ?? this.id,
      roundId: roundId ?? this.roundId,
      roundSlug: roundSlug ?? this.roundSlug,
      tourId: tourId ?? this.tourId,
      tourSlug: tourSlug ?? this.tourSlug,
      tourName: tourName ?? this.tourName,
      eventName: eventName ?? this.eventName,
      name: name ?? this.name,
      fen: fen ?? this.fen,
      players: players ?? this.players,
      lastMove: lastMove ?? this.lastMove,
      thinkTime: thinkTime ?? this.thinkTime,
      status: status ?? this.status,
      pgn: pgn ?? this.pgn,
      search: search ?? this.search,
      boardNr: boardNr ?? this.boardNr,
      lastMoveTime: lastMoveTime ?? this.lastMoveTime,
      gameDay: gameDay ?? this.gameDay,
      lastClockWhite: lastClockWhite ?? this.lastClockWhite,
      lastClockBlack: lastClockBlack ?? this.lastClockBlack,
      dateStart: dateStart ?? this.dateStart,
      timeStart: timeStart ?? this.timeStart,
      roundStartsAt: roundStartsAt ?? this.roundStartsAt,
      roundName: roundName ?? this.roundName,
      eco: eco ?? this.eco,
      openingName: openingName ?? this.openingName,
      timeControl: timeControl ?? this.timeControl,
      timeControlText: timeControlText ?? this.timeControlText,
      fideTimeControl: fideTimeControl ?? this.fideTimeControl,
      sectionName: sectionName ?? this.sectionName,
      playedOnline: playedOnline ?? this.playedOnline,
      avgElo: avgElo ?? this.avgElo,
      groupBroadcastId: groupBroadcastId ?? this.groupBroadcastId,
      eventMaxAvgElo: eventMaxAvgElo ?? this.eventMaxAvgElo,
      eventDateStart: eventDateStart ?? this.eventDateStart,
      eventDateEnd: eventDateEnd ?? this.eventDateEnd,
    );
  }

  static String? _text(dynamic value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  factory Games.fromJson(Map<String, dynamic> json) {
    try {
      // Extract data from nested tours.group_broadcasts join
      String? timeControl;
      String? timeControlText;
      String? fideTimeControl;
      String? sectionName;
      bool? playedOnline;
      int? avgElo;
      int? eventMaxAvgElo;
      String? groupBroadcastId;
      DateTime? eventDateStart;
      DateTime? eventDateEnd;
      String? tourName;
      String? eventName;
      final tours = json['tours'];
      if (tours is Map<String, dynamic>) {
        tourName = tours['name'] as String?;
        timeControlText = tours['tc'] as String?;
        // Lichess writes `fideTC`; rows from before 2026 carry `fideTc`.
        fideTimeControl =
            _text(tours['fide_tc']) ?? _text(tours['fide_tc_legacy']);
        sectionName = _text(tours['section_name']) ?? _text(tourName);
        if (tours.containsKey('location')) {
          playedOnline = isPlayedOnline(
            location: tours['location'] as String?,
            names: [sectionName, json['tour_slug'] as String?],
          );
        }
        avgElo =
            tours['avg_elo'] != null ? (tours['avg_elo'] as num).toInt() : null;
        final groupBroadcasts = tours['group_broadcasts'];
        if (groupBroadcasts is Map<String, dynamic>) {
          groupBroadcastId = groupBroadcasts['id'] as String?;
          eventName = groupBroadcasts['name'] as String?;
          final startRaw = groupBroadcasts['date_start'];
          final endRaw = groupBroadcasts['date_end'];
          if (startRaw is String && startRaw.isNotEmpty) {
            eventDateStart = DateTime.tryParse(startRaw);
          }
          if (endRaw is String && endRaw.isNotEmpty) {
            eventDateEnd = DateTime.tryParse(endRaw);
          }
          eventMaxAvgElo =
              groupBroadcasts['max_avg_elo'] != null
                  ? (groupBroadcasts['max_avg_elo'] as num).toInt()
                  : null;
          timeControl = groupBroadcasts['time_control'] as String?;
        }
      }
      // Also check direct fields (for backwards compatibility)
      timeControl ??= json['time_control'] as String?;
      timeControlText ??= json['time_control_text'] as String?;
      fideTimeControl ??= _text(json['fide_tc']);
      tourName ??= json['tour_name'] as String?;
      sectionName ??= _text(json['section_name']) ?? _text(tourName);
      eventName ??= json['event_name'] as String?;
      groupBroadcastId ??= json['group_broadcast_id'] as String?;
      avgElo ??=
          json['avg_elo'] != null ? (json['avg_elo'] as num).toInt() : null;
      avgElo ??= eventMaxAvgElo;
      // Aliased embed: the base select uses `round_schedule:rounds(...)` so it
      // never collides with the `rounds!inner(...)` embed the current-smart feed
      // appends to drive its join filter.
      final roundSchedule = json['round_schedule'] ?? json['rounds'];
      final roundStartsAtRaw =
          roundSchedule is Map<String, dynamic>
              ? roundSchedule['starts_at']
              : null;
      final roundNameRaw =
          roundSchedule is Map<String, dynamic> ? roundSchedule['name'] : null;

      return Games(
        id: json['id'] as String,
        roundId: json['round_id'] as String,
        roundSlug: json['round_slug'] as String,
        tourId: json['tour_id'] as String,
        tourSlug: json['tour_slug'] as String,
        tourName: tourName,
        eventName: eventName,
        name: json['name'] as String?,
        fen: json['fen'] as String?,
        players:
            json['players'] != null
                ? (json['players'] as List)
                    .map(
                      (player) =>
                          Player.fromJson(player as Map<String, dynamic>),
                    )
                    .toList()
                : null,
        lastMove: json['last_move'] as String?,
        thinkTime:
            json['think_time'] != null
                ? (json['think_time'] as num).toInt()
                : null,
        status: json['status'] as String?,
        pgn: json['pgn'] as String?,
        search:
            json['search'] != null
                ? (json['search'] as List).map((e) => e as String).toList()
                : null,
        boardNr:
            json['board_nr'] != null ? (json['board_nr'] as num).toInt() : null,
        lastMoveTime:
            json['last_move_time'] != null
                ? DateTime.parse(json['last_move_time'] as String)
                : null,
        gameDay:
            json['game_day'] != null
                ? DateTime.parse(json['game_day'] as String)
                : null,
        lastClockWhite:
            json['last_clock_white'] != null
                ? (json['last_clock_white'] as num).toInt()
                : null,
        lastClockBlack:
            json['last_clock_black'] != null
                ? (json['last_clock_black'] as num).toInt()
                : null,
        dateStart:
            json['date_start'] != null
                ? DateTime.parse(json['date_start'] as String)
                : null,
        timeStart: json['time_start']?.toString(),
        roundStartsAt:
            roundStartsAtRaw is String && roundStartsAtRaw.isNotEmpty
                ? DateTime.parse(roundStartsAtRaw)
                : null,
        roundName: roundNameRaw is String ? roundNameRaw : null,
        eco: json['eco'] as String?,
        openingName: json['opening_name'] as String?,
        timeControl: timeControl,
        timeControlText: timeControlText,
        fideTimeControl: fideTimeControl,
        sectionName: sectionName,
        playedOnline: playedOnline,
        avgElo: avgElo,
        groupBroadcastId: groupBroadcastId,
        eventMaxAvgElo: eventMaxAvgElo,
        eventDateStart: eventDateStart,
        eventDateEnd: eventDateEnd,
      );
    } catch (e) {
      rethrow;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'round_id': roundId,
      'round_slug': roundSlug,
      'tour_id': tourId,
      'tour_slug': tourSlug,
      if (tourName != null) 'tour_name': tourName,
      if (eventName != null) 'event_name': eventName,
      if (name != null) 'name': name,
      if (fen != null) 'fen': fen,
      if (players != null) 'players': players!.map((p) => p.toJson()).toList(),
      if (lastMove != null) 'last_move': lastMove,
      if (thinkTime != null) 'think_time': thinkTime,
      if (status != null) 'status': status,
      if (pgn != null) 'pgn': pgn,
      if (search != null) 'search': search!.map((s) => s).toList(),
      if (boardNr != null) 'board_nr': boardNr,
      if (lastMoveTime != null)
        'last_move_time': lastMoveTime!.toIso8601String(),
      if (gameDay != null)
        'game_day': gameDay!.toIso8601String().split('T').first,
      if (lastClockWhite != null) 'last_clock_white': lastClockWhite,
      if (lastClockBlack != null) 'last_clock_black': lastClockBlack,
      if (dateStart != null)
        'date_start': dateStart!.toIso8601String().split('T').first,
      if (timeStart != null) 'time_start': timeStart,
      if (roundStartsAt != null || roundName != null)
        'round_schedule': {
          if (roundName != null) 'name': roundName,
          if (roundStartsAt != null)
            'starts_at': roundStartsAt!.toIso8601String(),
        },
      if (eco != null) 'eco': eco,
      if (openingName != null) 'opening_name': openingName,
      if (timeControl != null) 'time_control': timeControl,
      if (timeControlText != null) 'time_control_text': timeControlText,
      if (fideTimeControl != null) 'fide_tc': fideTimeControl,
      if (sectionName != null) 'section_name': sectionName,
      if (avgElo != null) 'avg_elo': avgElo,
      if (groupBroadcastId != null) 'group_broadcast_id': groupBroadcastId,
    };
  }
}

class SearchGame {
  final Player whitePlayer;
  final Player blackPlayer;
  final String gameTitle;

  SearchGame({
    required this.whitePlayer,
    required this.blackPlayer,
    required this.gameTitle,
  });

  // For string list format: ["player1_json", "player2_json", "game_title"]
  factory SearchGame.fromStringList(List<String> jsonList) {
    if (jsonList.length != 3) {
      throw ArgumentError(
        'Expected 3 elements in the list, got ${jsonList.length}',
      );
    }

    return SearchGame(
      whitePlayer: Player.fromJsonString(jsonList[0]),
      blackPlayer: Player.fromJsonString(jsonList[1]),
      gameTitle: jsonList[2],
    );
  }

  // For object format: {"whitePlayer": {...}, "blackPlayer": {...}, "gameTitle": "..."}
  factory SearchGame.fromJsonMap(Map<String, dynamic> json) {
    return SearchGame(
      whitePlayer: Player.fromJson(json['whitePlayer'] as Map<String, dynamic>),
      blackPlayer: Player.fromJson(json['blackPlayer'] as Map<String, dynamic>),
      gameTitle: json['gameTitle'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'whitePlayer': whitePlayer.toJson(),
      'blackPlayer': blackPlayer.toJson(),
      'gameTitle': gameTitle,
    };
  }
}

class Player {
  final String name;
  final String title;
  final int rating;

  /// Their rating on the site the game was played on (chess.com), as the game
  /// came with it. Only for showing inside the event: [rating] is FIDE's.
  final int? onlineRating;
  final int fideId;
  final String fed;
  final int clock;
  final String team;
  final double? customPoints;

  Player({
    required this.name,
    required this.title,
    required this.rating,
    required this.fideId,
    required this.fed,
    required this.clock,
    required this.team,
    this.customPoints,
    this.onlineRating,
  });

  factory Player.fromJsonString(String jsonString) {
    try {
      final Map<String, dynamic> json = jsonDecode(jsonString);
      return Player.fromJson(json);
    } catch (e) {
      throw FormatException(
        'Invalid JSON string for Player: $jsonString. Error: $e',
      );
    }
  }

  factory Player.fromJson(Map<String, dynamic> json) {
    return Player(
      name: json['name'] as String? ?? '',
      title: json['title'] as String? ?? '',
      rating: (json['rating'] as num?)?.toInt() ?? 0,
      fideId: (json['fideId'] as num?)?.toInt() ?? 0,
      fed: json['fed'] as String? ?? '',
      clock: (json['clock'] as num?)?.toInt() ?? 0,
      team: json['team'] as String? ?? '',
      customPoints: parseAwardedPoints(json['customPoints']),
      onlineRating: (json['onlineRating'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'title': title,
      'rating': rating,
      'fideId': fideId,
      'fed': fed,
      'clock': clock,
      'team': team,
      if (customPoints != null) 'customPoints': customPoints,
      if (onlineRating != null) 'onlineRating': onlineRating,
    };
  }
}

class SearchPlayer {
  final String id;
  final String name;
  final String? title;
  final int? rating;
  final int? fideId;
  final String? fed;
  final String tournamentId;
  final String tournamentName;
  final String? gameId;
  final String? roundId;
  final bool isWhitePlayer;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final String? memorialRouteId;

  const SearchPlayer({
    required this.id,
    required this.name,
    this.title,
    this.rating,
    this.fideId,
    this.fed,
    required this.tournamentId,
    required this.tournamentName,
    this.gameId,
    this.roundId,
    this.isWhitePlayer = true,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.memorialRouteId,
  });

  // Create from your existing Player model
  factory SearchPlayer.fromPlayer(
    Player player,
    String tournamentId,
    String tournamentName, {
    String? gameId,
    String? roundId,
    bool isWhitePlayer = true,
  }) {
    return SearchPlayer(
      id: '${tournamentId}_${player.fideId}_${gameId ?? ''}',
      name: player.name,
      title: player.title.isNotEmpty ? player.title : null,
      rating: player.rating > 0 ? player.rating : null,
      fideId: player.fideId > 0 ? player.fideId : null,
      fed: player.fed.isNotEmpty ? player.fed : null,
      tournamentId: tournamentId,
      tournamentName: tournamentName,
      gameId: gameId,
      roundId: roundId,
      isWhitePlayer: isWhitePlayer,
    );
  }

  factory SearchPlayer.fromSearchTerm(
    String searchTerm,
    String tournamentId,
    String tournamentName,
  ) {
    return SearchPlayer(
      id: '${tournamentId}_${searchTerm.hashCode}',
      name: searchTerm,
      tournamentId: tournamentId,
      tournamentName: tournamentName,
    );
  }

  factory SearchPlayer.fromJson(
    Map<String, dynamic> json,
    String tournamentId,
    String tournamentName,
  ) {
    return SearchPlayer(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      title: json['title']?.toString(),
      rating:
          json['rating'] != null
              ? int.tryParse(json['rating'].toString())
              : null,
      fideId:
          json['fideId'] != null
              ? int.tryParse(json['fideId'].toString())
              : null,
      fed: json['fed']?.toString(),
      tournamentId: tournamentId,
      tournamentName: tournamentName,
      gameId: json['gameId']?.toString(),
      roundId: json['roundId']?.toString(),
      isWhitePlayer: json['isWhitePlayer'] ?? true,
      gamebasePlayerId: json['gamebasePlayerId']?.toString(),
      memorialSourceIdentity: json['memorialSourceIdentity']?.toString(),
      memorialRouteId: json['memorialRouteId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'title': title,
      'rating': rating,
      'fideId': fideId,
      'fed': fed,
      'tournament_id': tournamentId,
      'tournament_name': tournamentName,
      'game_id': gameId,
      'round_id': roundId,
      'is_white_player': isWhitePlayer,
      'gamebasePlayerId': gamebasePlayerId,
      'memorialSourceIdentity': memorialSourceIdentity,
      'memorialRouteId': memorialRouteId,
    };
  }

  SearchPlayer copyWith({
    String? id,
    String? name,
    String? title,
    int? rating,
    int? fideId,
    String? fed,
    String? tournamentId,
    String? tournamentName,
    String? gameId,
    String? roundId,
    bool? isWhitePlayer,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
  }) {
    return SearchPlayer(
      id: id ?? this.id,
      name: name ?? this.name,
      title: title ?? this.title,
      rating: rating ?? this.rating,
      fideId: fideId ?? this.fideId,
      fed: fed ?? this.fed,
      tournamentId: tournamentId ?? this.tournamentId,
      tournamentName: tournamentName ?? this.tournamentName,
      gameId: gameId ?? this.gameId,
      roundId: roundId ?? this.roundId,
      isWhitePlayer: isWhitePlayer ?? this.isWhitePlayer,
      gamebasePlayerId: gamebasePlayerId ?? this.gamebasePlayerId,
      memorialSourceIdentity:
          memorialSourceIdentity ?? this.memorialSourceIdentity,
      memorialRouteId: memorialRouteId ?? this.memorialRouteId,
    );
  }

  @override
  String toString() {
    return 'SearchPlayer(id: $id, name: $name, rating: $rating, tournament: $tournamentName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchPlayer && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  // Helper getters
  String get displayName {
    if (title != null && title!.isNotEmpty) {
      return '$title $name';
    }
    return name;
  }

  String get displayRating {
    return rating?.toString() ?? 'Unrated';
  }

  String get displayFederation {
    return fed ?? 'Unknown';
  }

  bool get hasTitle => title != null && title!.isNotEmpty;

  bool get isRated => rating != null && rating! > 0;

  bool get hasFideId => fideId != null && fideId! > 0;
}
