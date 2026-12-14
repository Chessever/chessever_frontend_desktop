import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

final broadcastWatchProvider = FutureProvider.autoDispose
    .family<BroadcastWatchData, BroadcastWatchSource>((ref, source) async {
      final client = ref.watch(broadcastVideoStreamsClientProvider);
      return BroadcastWatchData.fromJson(
        await client.readJson(broadcastWatchEndpoint(client.baseUrl, source)),
        source,
      );
    });

const watchBoardsPageSize = 24;
typedef WatchBoardsRequest = ({String tourId, String roundId, int page});
typedef WatchBoardCard = ({GamesTourModel game, GameCardData card});
typedef WatchBoardsPage = ({List<WatchBoardCard> boards, bool hasNext});

final watchBoardsProvider = FutureProvider.autoDispose
    .family<WatchBoardsPage, WatchBoardsRequest>((ref, request) async {
      final rows = await ref
          .watch(gameRepositoryProvider)
          .getCombinedRoundGamesPage(
            request.tourId,
            request.roundId,
            offset: request.page * watchBoardsPageSize,
            limit: watchBoardsPageSize + 1,
          );
      final boards = <WatchBoardCard>[];
      for (final row in rows.take(watchBoardsPageSize)) {
        if (row.tourId != request.tourId || row.roundId != request.roundId) {
          continue;
        }
        try {
          final game = GamesTourModel.fromGame(row);
          boards.add((game: game, card: GameCardData.fromGamesTourModel(game)));
        } on ArgumentError {
          // A malformed pairing does not hide other boards in the round.
        }
      }
      return (boards: boards, hasNext: rows.length > watchBoardsPageSize);
    });
