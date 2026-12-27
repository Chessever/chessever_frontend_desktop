import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Public, reproducible filters only. Text searches and local table state
/// never enter a shared player URL.
typedef PlayerGamesLocation =
    ({
      GameTimeControlFilter time,
      PlayerResultFilter result,
      GameColorFilter color,
      GameEcoFilter eco,
    });

final playerGamesByTabProvider =
    StateProvider<Map<String, PlayerGamesLocation>>((_) => const {});

PlayerGamesLocation parsePlayerGamesLocation(Uri uri) {
  final query = uri.queryParameters;
  T choice<T extends Enum>(String key, List<T> values) =>
      values.asNameMap()[query[key]?.toLowerCase()] ?? values.first;
  final code = query['eco']?.toUpperCase();
  return (
    time: choice('time', GameTimeControlFilter.values),
    result: choice('result', PlayerResultFilter.values),
    color: choice('color', GameColorFilter.values),
    eco: publicPlayerEco(code),
  );
}

GameEcoFilter publicPlayerEco(String? code) =>
    code != null && RegExp(r'^[A-E][0-9]{2}$').hasMatch(code)
        ? GameEcoFilter.forCode(code)
        : GameEcoFilter.all;

PlayerGamesLocation playerGamesLocation(PlayerProfileGamesState state) => (
  time: state.filter.timeControl,
  result: state.playerResultFilter,
  color: state.filter.color,
  eco: publicPlayerEco(state.filter.eco.code),
);

String playerGamesPath(String path, PlayerGamesLocation? filters) {
  if (filters == null) return path;
  final query = {
    if (filters.time != GameTimeControlFilter.all) 'time': filters.time.name,
    if (filters.result != PlayerResultFilter.all) 'result': filters.result.name,
    if (filters.color != GameColorFilter.all) 'color': filters.color.name,
    if (filters.eco.code case final code?) 'eco': code,
  };
  return query.isEmpty
      ? path
      : Uri(path: path, queryParameters: query).toString();
}
