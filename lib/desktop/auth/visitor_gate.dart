import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/web_account.dart' show needsWebAccount;
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/web/visitor_gate_memory.dart';
import 'package:chessever/web/web_analytics.dart';

/// Every account-only action a signed-out chessever.com visitor can reach.
///
/// Each entry carries the copy of the one visitor sign-in sheet (and of the
/// full-pane preview in [WebAccountSignInPane]): an icon, a contextual title,
/// one sentence on why it is worth it and two or three short "a free account
/// gets you" bullets. [placement] is the fixed GA4 area its
/// `visitor_gate_*` events are reported under; only fixed labels cross the
/// browser boundary.
///
/// Signed-in readers and the native apps never see this sheet:
/// [requestVisitorGate] resolves `true` at once for them.
enum VisitorGateAction {
  likeGame(
    icon: DesktopNavIcons.likes,
    title: 'Like this game, free',
    value:
        'Likes keep the games you loved in one place and count toward the '
        'community ranking.',
    bullets: [
      'My Likes on every device',
      'Vote in the community Likes ranking',
      'Find any liked game again in seconds',
    ],
    placement: WebPlacement.board,
    surface: 'like_game',
    legacy: ['like games'],
  ),
  saveToCloudLibrary(
    icon: Icons.cloud_upload_outlined,
    title: 'Save this game to your Library, free',
    value:
        'Cloud folders keep your games and analysis safe and in sync on every '
        'device.',
    bullets: [
      'Unlimited cloud folders',
      'Your notes and lines, saved with the game',
      'Open them on desktop, phone and web',
    ],
    placement: WebPlacement.library,
    surface: 'save_cloud_library',
    legacy: ['save to your cloud library', 'save games to the cloud'],
  ),
  createCloudFolder(
    icon: Icons.create_new_folder_outlined,
    title: 'Create a cloud folder, free',
    value: 'Organise the games you study and find them on any device.',
    bullets: [
      'Folders that sync everywhere',
      'Save games straight from any board',
      'Local databases keep working too',
    ],
    placement: WebPlacement.library,
    surface: 'create_cloud_folder',
    legacy: ['create a cloud folder'],
  ),
  publishBook(
    icon: DesktopNavIcons.collections,
    title: 'Publish your book, free',
    value: 'Share annotated games as a book other players can read.',
    bullets: [
      'Turn a folder into a published book',
      'Readers see your notes and lines',
      'Edit and republish whenever you like',
    ],
    placement: WebPlacement.library,
    surface: 'publish_book',
    legacy: ['publish a book'],
  ),
  addSharedBook(
    icon: DesktopNavIcons.collections,
    title: 'Add this book to your Library, free',
    value: 'Keep shared books next to your own games on every device.',
    bullets: [
      'Shared books in your Library',
      'Updates from the author arrive on their own',
      'Read on desktop, phone and web',
    ],
    placement: WebPlacement.library,
    surface: 'add_shared_book',
    legacy: ['add this book', 'add a shared book'],
  ),
  favoritePlayer(
    icon: DesktopNavIcons.favorites,
    title: 'Follow this player, free',
    value: 'Their live games, results and news come to you.',
    bullets: [
      'Live games of the players you follow',
      'Their results and rating changes',
      'News about your favorites',
    ],
    placement: WebPlacement.player,
    surface: 'favorite_player',
    legacy: ['save favorite players', 'follow players'],
  ),
  favoriteEvent(
    icon: DesktopNavIcons.favorites,
    title: 'Save this event, free',
    value: 'Keep the events you follow one tap away, on every device.',
    bullets: [
      'Your events at the top of the list',
      'Rounds and results as they happen',
      'Synced across desktop, phone and web',
    ],
    placement: WebPlacement.event,
    surface: 'favorite_event',
    legacy: ['save favorite events', 'save this event'],
  ),
  followVideoAuthor(
    icon: DesktopNavIcons.creators,
    title: 'Follow this creator, free',
    value: 'See when the streamers and analysts you like cover a game.',
    bullets: [
      'Their videos next to the board',
      'Live streams of the events you watch',
      'One list of creators on every device',
    ],
    placement: WebPlacement.board,
    surface: 'follow_video_author',
    legacy: ['follow video authors'],
  ),
  starRepertoire(
    icon: DesktopNavIcons.repertoire,
    title: 'Star this opening, free',
    value: 'Your Repertoire collects new games in the lines you play.',
    bullets: [
      'A feed of fresh games in your lines',
      'Alerts when top players play them',
      'The same Repertoire on every device',
    ],
    placement: WebPlacement.board,
    surface: 'repertoire_star',
    legacy: ['star your repertoire'],
  ),
  openLibrary(
    icon: DesktopNavIcons.library,
    title: 'Your Library, everywhere',
    value: 'Every game you save, like or import, in one place on any device.',
    bullets: [
      'Cloud folders for the games you study',
      'My Likes and your saved analysis',
      'Books and databases next to your games',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your library'],
  ),
  openCloudLibrary(
    icon: Icons.cloud_outlined,
    title: 'Your cloud Library',
    value: 'This folder lives on a ChessEver account. Sign in to open it.',
    bullets: [
      'Cloud folders on every device',
      'Your notes and lines saved with each game',
      'Local databases keep working without an account',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your cloud library'],
  ),
  openRepertoire(
    icon: DesktopNavIcons.repertoire,
    title: 'Your Repertoire',
    value: 'Save the openings and positions you play and follow their games.',
    bullets: [
      'A feed of new games in your lines',
      'Alerts when strong players play them',
      'Synced with the ChessEver phone app',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your repertoire'],
  ),
  viewFavorites(
    icon: DesktopNavIcons.favorites,
    title: 'Your Favorites',
    value: 'Follow players and events and get their games here.',
    bullets: [
      'Live games of the players you follow',
      'Your saved events, rounds and results',
      'The same list on every device',
    ],
    placement: WebPlacement.player,
    surface: 'web_account_pane',
    legacy: ['view your favorites', 'view your saved event'],
  ),
  openProfile(
    icon: DesktopNavIcons.myProfile,
    title: 'Your games and profile',
    value: 'Your games against bots and friends, with your rating over time.',
    bullets: [
      'Every game you play, saved',
      'Your rating curve and achievements',
      'Settings that follow you everywhere',
    ],
    placement: WebPlacement.account,
    surface: 'web_account_pane',
    legacy: ['open your profile', 'see your games'],
  ),
  viewInbox(
    icon: DesktopNavIcons.inbox,
    title: 'Your Inbox',
    value: 'Round alerts, gifts and replies, in one place.',
    bullets: [
      'Alerts when your players start a round',
      'Gifts and messages from ChessEver',
      'Replies to the games you shared',
    ],
    placement: WebPlacement.account,
    surface: 'web_account_pane',
    legacy: ['view your inbox'],
  ),
  myLikes(
    icon: DesktopNavIcons.likes,
    title: 'Your liked games',
    value: 'Every game you like, saved to My Likes on every device.',
    bullets: [
      'One tap to save a game you loved',
      'Find it again from any device',
      'Your votes count in the community ranking',
    ],
    placement: WebPlacement.library,
    surface: 'my_likes',
    legacy: ['see your liked games'],
  ),
  newsFavorites(
    icon: DesktopNavIcons.news,
    title: 'News about your favorites',
    value: 'Stories about the players and events you follow, first.',
    bullets: [
      'A news feed built from your favorites',
      'Follow players and events in one tap',
      'The same favorites on every device',
    ],
    placement: WebPlacement.news,
    surface: 'news_favorites',
    legacy: ['see news about your favorites'],
  ),
  toby(
    icon: Icons.psychology_outlined,
    title: 'See what Toby predicts, free',
    value: 'Toby reads the position and tells you the move it expects next.',
    bullets: [
      'Predictions on live and finished games',
      'Works on any position you set up',
      'Free with a ChessEver account',
    ],
    placement: WebPlacement.board,
    surface: 'engine_toby_tab',
    legacy: ['see toby predicts', 'use toby'],
  ),
  botvinnik(
    icon: Icons.forum_outlined,
    title: 'Talk to Botvinnik, free',
    value: 'Ask your chess coach about any position, game or opening.',
    bullets: [
      'Your chats saved on your account',
      'A daily allowance of questions',
      'Your draft stays in the composer',
    ],
    placement: WebPlacement.board,
    surface: 'botvinnik',
    legacy: ['use botvinnik', 'talk to botvinnik'],
  ),
  exploreOpenings(
    icon: DesktopNavIcons.openingExplorer,
    title: 'Explore openings, free',
    value: 'See how masters continue from this position, move by move.',
    bullets: [
      'Move statistics from master games',
      'The games behind every move',
      'Your own trees from local databases',
    ],
    placement: WebPlacement.board,
    surface: 'explore_openings',
    legacy: ['explore openings'],
  ),
  browseDatabaseGames(
    icon: DesktopNavIcons.database,
    title: 'Browse the games database, free',
    value: 'Find every master game that reached this position.',
    bullets: [
      'Millions of games, searchable by position',
      'Open any game on the board',
      'Save the ones you study to your Library',
    ],
    placement: WebPlacement.board,
    surface: 'browse_database_games',
    legacy: ['browse database games'],
  ),
  filterEvents(
    icon: Icons.tune_rounded,
    title: 'Filter events your way, free',
    value: 'Narrow the calendar to the formats, ratings and videos you want.',
    bullets: [
      'Filters that stay set on every visit',
      'Events with video in one tap',
      'Favorites at the top of the list',
    ],
    placement: WebPlacement.event,
    surface: 'filter_events',
    legacy: ['filter events', 'filter events with video'],
  ),
  continueStudy(
    icon: Icons.school_outlined,
    title: 'Keep studying this line, free',
    value: 'Your analysis continues right where you are, with nothing lost.',
    bullets: [
      'Unlimited moves on the analysis board',
      'Save lines and notes to your Library',
      'Pick up on any device',
    ],
    placement: WebPlacement.board,
    surface: 'continue_study',
    legacy: ['continue your study'],
  ),
  analyzeGame(
    icon: DesktopNavIcons.reports,
    title: 'Analyze this game, free',
    value: 'A Game Report finds the key moments, mistakes and best moves.',
    bullets: [
      'Accuracy and key moments for both players',
      'Best moves explained on the board',
      'Reports saved to your account',
    ],
    placement: WebPlacement.board,
    surface: 'analyze_game',
    legacy: ['analyze this game', 'create reports'],
  ),
  generateGif(
    icon: Icons.gif_box_outlined,
    title: 'Make a GIF of this game, free',
    value: 'Turn the moves into an animation you can post anywhere.',
    bullets: [
      'Animated boards in seconds',
      'Share on social media or in chats',
      'Your board theme and pieces',
    ],
    placement: WebPlacement.board,
    surface: 'generate_gif',
    legacy: ['generate a gif'],
  ),
  shareVideo(
    icon: Icons.video_library_outlined,
    title: 'Share your video, free',
    value: 'Put your stream or analysis next to the game for every viewer.',
    bullets: [
      'Your video beside the board',
      'Credited to your account',
      'Readers find it from the game',
    ],
    placement: WebPlacement.board,
    surface: 'share_video',
    legacy: ['share your video'],
  ),
  starCollection(
    icon: DesktopNavIcons.collections,
    title: 'Star this collection, free',
    value: 'Keep the collections you like one tap away.',
    bullets: [
      'Starred collections in your Library',
      'New games from them as they arrive',
      'The same stars on every device',
    ],
    placement: WebPlacement.collection,
    surface: 'star_collection',
    legacy: ['star collections'],
  ),
  watchMoreGames(
    icon: DesktopNavIcons.board,
    title: 'Keep watching, free',
    value: "You've watched plenty as a guest. A free account keeps it going.",
    bullets: [
      'Unlimited live and finished games',
      'Engine analysis on every board',
      'Your likes and favorites saved',
    ],
    placement: WebPlacement.board,
    surface: 'watch_more_games',
    legacy: ['watch more games'],
  ),
  upgrade(
    icon: DesktopNavIcons.premium,
    title: 'Sign in to upgrade',
    value: 'Premium belongs to your account, so it follows you everywhere.',
    bullets: [
      'You review the price before paying',
      'Premium on desktop, phone and web',
      'Cancel any time from your account',
    ],
    placement: WebPlacement.premium,
    surface: 'premium_checkout',
    legacy: ['upgrade', 'subscribe'],
  ),
  generic(
    icon: Icons.person_outline_rounded,
    title: 'Keep your chess, everywhere',
    value: 'A free account keeps your favorites, library and analysis safe.',
    bullets: [
      'Favorites, likes and saved games',
      'Your Library and Repertoire on every device',
      'Follow players and events, get their games first',
    ],
    placement: WebPlacement.account,
    surface: 'web_account',
    legacy: [],
  );

  const VisitorGateAction({
    required this.icon,
    required this.title,
    required this.value,
    required this.bullets,
    required this.placement,
    required this.surface,
    required this.legacy,
  });

  final IconData icon;

  /// The sheet's heading, naming the action and that it is free.
  final String title;

  /// One sentence on what the visitor gets out of it.
  final String value;

  /// Two or three short "a free account gets you" lines.
  final List<String> bullets;

  /// The GA4 area of this gate's `visitor_gate_*` events.
  final WebPlacement placement;

  /// The `signInDesktopPermanentAccount` surface (Guest Upgrade analytics).
  final String surface;

  /// The free-text `requestWebAccount(context, action)` strings it replaces.
  final List<String> legacy;

  /// The catalog entry for an existing free-text action, else [generic].
  static VisitorGateAction fromLegacy(String action) {
    final key = action.trim().toLowerCase();
    for (final value in values) {
      if (value.legacy.contains(key)) return value;
    }
    return generic;
  }

  /// The catalog entry an existing `showDesktopAccountSignIn` surface stands
  /// for, so those callers get the right icon and bullets on the web.
  static VisitorGateAction? fromSurface(String surface) {
    for (final value in values) {
      if (value != generic &&
          value.surface == surface &&
          value.surface != 'web_account_pane') {
        return value;
      }
    }
    return null;
  }
}

/// The short line under the visitor sheet's buttons.
const String kVisitorGateTrustLine =
    'Free forever · No card needed · 30 seconds';

/// Test seam: overrides [needsWebAccount] for [requestVisitorGate].
@visibleForTesting
bool? debugVisitorGateNeedsAccount;

bool get _needsAccount => debugVisitorGateNeedsAccount ?? needsWebAccount;

Future<bool>? _pending;

/// Asks a signed-out visitor to sign in before [action], with the one
/// visitor sheet. Resolves `true` when the window acts for a permanent account
/// (immediately for signed-in readers and the native apps), `false` when the
/// visitor chose Not now or a sheet is already open.
///
/// [title] and [message] override the catalog copy for one call.
Future<bool> requestVisitorGate(
  BuildContext context,
  VisitorGateAction action, {
  String? title,
  String? message,
}) {
  if (!_needsAccount) return Future.value(true);
  // Held shortcuts and repeated taps must not queue sheets or replay twice.
  if (_pending != null) return Future.value(false);
  return _pending = showVisitorGateSheet(
    context,
    action,
    title: title,
    message: message,
  ).whenComplete(() => _pending = null);
}

/// The gate the visitor last started signing in from, when the browser left
/// the page for the provider (redirect sign-in) less than 15 minutes ago.
/// Reading it clears it. Always `null` outside the browser.
VisitorGateAction? takePendingVisitorGateAction() {
  final name = takePendingVisitorGate();
  if (name == null) return null;
  for (final value in VisitorGateAction.values) {
    if (value.name == name) return value;
  }
  return null;
}

/// Remembers [action] across a redirect sign-in. Called when the visitor
/// taps Google or Apple on a visitor gate.
void rememberVisitorGateAction(VisitorGateAction action) =>
    rememberPendingVisitorGate(action.name, {
      for (final value in VisitorGateAction.values) value.name,
    });
