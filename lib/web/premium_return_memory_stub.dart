import 'package:chessever/desktop/auth/desktop_access_context.dart';

void rememberPremiumReturn({RankingGameTarget? rankingGame}) {}

({String path, String? title})? readPremiumReturn() => null;

({RankingGameTarget game, String? account})? readRankingGameReturn() => null;

void clearRankingGameReturn(RankingGameTarget game) {}

({RankingGameTarget game, String? account})? takeRankingGameReturn(
  String federation, {
  Uri? activePage,
}) => null;

void rememberPremiumCheckout(
  String interval, {
  RankingGameTarget? rankingGame,
  String? account,
  Uri? checkout,
}) {}

String? takePremiumCheckout() => null;
