import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The rules of an event as written for its page on chessever.com: how many
/// rounds, who goes on, what decides a tie. Null for an event without them.
///
/// Keyed by the event's id, else the section's: a hub can name either.
final eventRulesProvider = FutureProvider.autoDispose
    .family<String?, ({String? event, String tour})>((ref, key) async {
      try {
        return await EventRulesRepository().rulesOf(
          event: key.event,
          tour: key.tour,
        );
      } catch (error) {
        // The page still says what the rounds themselves show.
        debugPrint('Event rules: $error');
        return null;
      }
    });

class EventRulesRepository extends BaseRepository {
  Future<String?> rulesOf({
    required String? event,
    required String tour,
  }) => handleApiCall(() async {
    // Both ways a hub can name its event in one question, and of all its
    // blocks only the two that are the rules.
    final List<Map<String, dynamic>> rows = await supabase
        .from('event_hubs')
        .select(
          'group_broadcast_id,'
          'event_hub_content_blocks(block_type,payload)',
        )
        .or(
          [
            if (event != null && event.isNotEmpty)
              'group_broadcast_id.eq."$event"',
            'tour_id.eq."$tour"',
          ].join(','),
        )
        .eq('status', 'published')
        .inFilter('event_hub_content_blocks.block_type', const [
          'formatSummary',
          'formatDetail',
        ])
        .limit(4);
    final hub =
        rows.where((row) => row['group_broadcast_id'] == event).firstOrNull ??
        rows.firstOrNull;
    return hub == null ? null : eventRulesFrom(hub['event_hub_content_blocks']);
  });
}

/// The format, in short and in full, as one text.
@visibleForTesting
String? eventRulesFrom(Object? blocks) {
  if (blocks is! List) return null;
  String said(String type) {
    for (final block in blocks) {
      if (block is Map && block['block_type'] == type) {
        final payload = block['payload'];
        return payload is String ? payload.trim() : '';
      }
    }
    return '';
  }

  final parts = [
    said('formatSummary'),
    said('formatDetail'),
  ].where((text) => text.isNotEmpty);
  return parts.isEmpty ? null : parts.join('\n\n');
}
