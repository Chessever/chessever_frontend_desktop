import 'dart:async';
import 'dart:convert';

import 'package:chessever/repository/supabase/tour/loaded_tour_consultation_pairs.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// Asks which sections an event has now, at the least possible cost.
///
/// chessever.com answers from the edge (`web_worker/event_tours.js`), so a
/// crowd of viewers shares about one small database read in 15 s. Only when
/// that address does not answer at all is the database asked directly.
class EventToursReader {
  EventToursReader(this._client, this._repository);

  final http.Client _client;
  final TourRepository Function() _repository;

  static const Duration _limit = Duration(seconds: 7);
  static final RegExp _group = RegExp(r'^[\w-]{1,200}$');
  static const int _maxIds = 20;

  /// The ids of [groupId]'s sections, or null while this is switched off.
  Future<List<String>?> ids(String groupId) async {
    final answer = await _edge(groupId);
    if (answer == null) return _repository().getTourIdsByGroupId(groupId);
    if (answer['off'] == true) return null;
    return (answer['ids'] as List).cast<String>();
  }

  /// The full rows of [tourIds], for sections the caller does not have yet.
  Future<List<Tour>> tours(String groupId, List<String> tourIds) async {
    final answer =
        tourIds.length > _maxIds
            ? null
            : await _edge(groupId, ids: tourIds.join(','));
    if (answer == null) return _repository().getToursByIds(tourIds);
    final rows = answer['tours'];
    if (rows is! List) return const [];
    LoadedTourConsultationPairs.recordRows(rows);
    return [for (final row in rows) Tour.fromJson(row as Map<String, dynamic>)];
  }

  /// The edge's answer, or null when only the database can tell.
  Future<Map<String, dynamic>?> _edge(String groupId, {String? ids}) async {
    if (!_group.hasMatch(groupId)) return null;
    final query = Uri(
      queryParameters: {'group': groupId, if (ids != null) 'ids': ids},
    );
    final path = '/api/event-tours?${query.query}';
    final http.Response response;
    try {
      response = await _client
          .get(
            kIsWeb
                ? webOwnUrl(Uri.base, path, webMountPath)
                : Uri.parse('https://$chesseverComHost$path'),
          )
          .timeout(_limit);
    } on http.ClientException {
      return null;
    }
    // The edge is there and could not read the database. Everybody asking
    // the database directly now would only make that worse.
    if (response.statusCode >= 500) {
      throw http.ClientException('Sections unavailable');
    }
    if (response.statusCode != 200) return null;
    try {
      final answer = jsonDecode(utf8.decode(response.bodyBytes));
      return answer is Map<String, dynamic> ? answer : null;
    } on FormatException {
      return null;
    }
  }
}

final eventToursReaderProvider = Provider<EventToursReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return EventToursReader(client, () => ref.read(tourRepositoryProvider));
});
