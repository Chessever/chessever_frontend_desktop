import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:chessever/web/web_analytics_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/web_analytics_web.dart'
    as transport;

void syncWebAnalyticsAccount(String? id, {required bool anonymous}) =>
    transport.syncWebAccount(id, anonymous: anonymous);

/// The browser owns both the clock and the eligibility checks. Only a
/// fixed signal crosses the bridge, never a destination or timestamp.
enum WebBoardSignal {
  start,
  details,
  detailTimeout,
  detailError,
  ready,
  cancel;

  @visibleForTesting
  static bool Function(WebBoardSignal)? debugSink;

  bool send() => debugSink?.call(this) ?? transport.signalEventBoard(name);
}

/// Only fixed labels cross the browser boundary. Never accept metadata maps.
enum WebEvent {
  navigationClick('navigation_click'),
  tabSelect('tab_select'),
  sectionSelect('section_select'),
  searchOpen('search_open'),
  searchSubmit('search_submit'),
  searchResultSelect('search_result_select'),
  searchNoResults('search_no_results'),
  eventSelect('event_select'),
  roundSelect('round_select'),
  gameSelect('game_select'),
  liveGameView('live_game_view'),
  engineEnable('engine_enable'),
  engineDisable('engine_disable'),
  explorerOpen('explorer_open'),
  analysisStart('analysis_start'),
  gameReportGenerate('game_report_generate'),
  playerSelect('player_select'),
  playerFollow('player_follow'),
  playerUnfollow('player_unfollow'),
  rankingFilter('ranking_filter'),
  gameSave('game_save'),
  gameLike('game_like'),
  collectionOpen('collection_open'),
  pgnImport('pgn_import'),
  pgnExport('pgn_export'),
  repertoireSave('repertoire_save'),
  shareClick('share_click'),
  shareComplete('share_complete'),
  copyLink('copy_link'),
  copyPgn('copy_pgn'),
  copyFen('copy_fen'),
  gameStart('game_start'),
  gameComplete('game_complete'),
  rematch('rematch'),
  newsSelect('news_select'),
  articleOpen('article_open'),
  streamOpen('stream_open'),
  signInClick('sign_in_click'),
  login('login'),
  signUp('sign_up'),
  logout('logout'),
  visitorGateView('visitor_gate_view'),
  visitorGateDismiss('visitor_gate_dismiss'),
  visitorSignupStart('visitor_signup_start'),
  visitorNudgeView('visitor_nudge_view'),
  visitorNudgeClick('visitor_nudge_click'),
  setupView('setup_view'),
  setupComplete('setup_complete'),
  setupDismiss('setup_dismiss'),
  premiumClick('premium_click'),
  paywallView('paywall_view'),
  planSelect('plan_select'),
  beginCheckout('begin_checkout'),
  checkoutError('checkout_error'),
  rewardAdStart('reward_ad_start'),
  rewardAdSessionMissing('reward_ad_session_missing'),
  rewardAdModuleFailed('reward_ad_module_failed'),
  rewardAdBlocked('reward_ad_blocked'),
  rewardAdOffline('reward_ad_offline'),
  rewardAdLoadFailed('reward_ad_load_failed'),
  rewardAdTimeout('reward_ad_timeout'),
  rewardAdUnsupported('reward_ad_unsupported'),
  rewardAdNoFill('reward_ad_no_fill'),
  rewardAdPrepareFailed('reward_ad_prepare_failed'),
  rewardAdShowFailed('reward_ad_show_failed'),
  rewardAdUnavailable('reward_ad_unavailable'),
  downloadClick('download_click'),
  promotionView('promotion_view'),
  promotionClick('promotion_click'),
  promotionDismiss('promotion_dismiss'),
  webAppReady('web_app_ready'),
  featureError('feature_error');

  const WebEvent(this.label);
  final String label;

  @visibleForTesting
  static void Function(WebEvent, WebPlacement)? debugSink;

  void track(WebPlacement placement, {String? federation}) {
    assert(() {
      debugSink?.call(this, placement);
      return true;
    }());
    transport.sendWebEvent(label, placement.name, federation: federation);
  }
}

enum WebPlacement {
  sidebar,
  dock,
  tabs,
  search,
  board,
  event,
  player,
  countryRankings,
  library,
  play,
  news,
  account,
  premium,
  gift,
  collection,
  promotion,
  site,
  shell,
}

/// Only a server creation time within this completed OAuth flow qualifies.
/// No account fields or timestamps are passed to the analytics transport.
void trackWebAccountResult({
  required DateTime started,
  required DateTime completed,
  required DateTime? created,
}) {
  final registered =
      created != null &&
      !created.isBefore(started) &&
      !created.isAfter(completed);
  (registered ? WebEvent.signUp : WebEvent.login).track(WebPlacement.account);
}
