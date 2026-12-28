import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/web_account.dart' show needsWebAccount;
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/web/visitor_gate_memory.dart';
import 'package:chessever/web/web_analytics.dart';

/// The pictures of the visitor sheet (`visitor_gate_picture.dart`): the thing
/// that was pressed, or an example of it.
enum VisitorPicture {
  player,
  players,
  links,
  event,
  creator,
  filters,
  game,
  games,
  likedGames,
  book,
  opening,
  lastMoves,
  report,
  toby,
  chat,
  video,
  contest,
}

/// What a visitor pressed, for the sheet's words and picture. Without it the
/// sheet shows an example.
@immutable
class VisitorGateAbout {
  const VisitorGateAbout({this.player, this.game, this.event, this.name});

  final FavoritePlayer? player;
  final PaywallGame? game;
  final GroupEventCardModel? event;

  /// A creator's, a book's or a collection's name.
  final String? name;
}

/// Every account-only action a signed-out chessever.com visitor can reach.
///
/// Each entry carries the copy of the one visitor sign-in sheet (and of the
/// card in [WebAccountSignInPane]): a scene and a picture, a headline in two
/// lines and what the free account gives. What it promises has to hold for a
/// free account: reports, for one, are Premium in the browser.
/// [placement] is the fixed GA4 area for its `visitor_gate_*` events.
/// Only fixed labels cross the browser boundary.
///
/// Signed-in readers and the native apps never see this sheet:
/// [requestVisitorGate] resolves `true` at once for them.
enum VisitorGateAction {
  likeGame(
    art: PaywallArt.dusk,
    picture: VisitorPicture.game,
    headline: ('Like it,', 'keep it.'),
    bullets: [
      'All your likes in one list',
      'Your vote in the community ranking',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.board,
    surface: 'like_game',
    legacy: ['like games'],
  ),
  saveToCloudLibrary(
    art: PaywallArt.dawn,
    picture: VisitorPicture.game,
    headline: ('Save it with', 'your notes.'),
    bullets: [
      'Ten saved games free',
      'Your lines and comments kept',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.library,
    surface: 'save_cloud_library',
    legacy: ['save to your cloud library', 'save games to the cloud'],
  ),
  createCloudFolder(
    art: PaywallArt.dawn,
    picture: VisitorPicture.games,
    headline: ('Give your games', 'a home.'),
    bullets: [
      'As many folders as you like',
      'Save straight from any board',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.library,
    surface: 'create_cloud_folder',
    legacy: ['create a cloud folder'],
  ),
  publishBook(
    art: PaywallArt.dawn,
    picture: VisitorPicture.book,
    headline: ('Your games,', 'as a book.'),
    bullets: [
      'Readers see your notes and lines',
      'Change it whenever you like',
      'One link to share',
    ],
    placement: WebPlacement.library,
    surface: 'publish_book',
    legacy: ['publish a book'],
  ),
  addSharedBook(
    art: PaywallArt.dawn,
    picture: VisitorPicture.book,
    headline: ('Keep this book', 'on your shelf.'),
    bullets: [
      'Next to your own games',
      'Changes from the author arrive on their own',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.library,
    surface: 'add_shared_book',
    legacy: ['add this book', 'add a shared book'],
  ),
  favoritePlayer(
    art: PaywallArt.dusk,
    picture: VisitorPicture.player,
    headline: ('Follow your', 'favorites.'),
    line: 'Know when their next game starts.',
    bullets: [
      'Live games in one place',
      'Results and rating changes',
      'Three players free',
    ],
    placement: WebPlacement.player,
    surface: 'favorite_player',
    legacy: ['save favorite players', 'follow players'],
  ),
  playerLinks(
    art: PaywallArt.dusk,
    picture: VisitorPicture.links,
    headline: ('Find players', 'online.'),
    bullets: [
      'Chess.com and Lichess accounts',
      'Social media profiles',
      'Free to see for every player',
    ],
    placement: WebPlacement.player,
    surface: 'player_links',
    legacy: ['see player accounts'],
  ),
  favoriteEvent(
    art: PaywallArt.dawn,
    picture: VisitorPicture.event,
    headline: ('Keep this event', 'close.'),
    line: 'One tap away until the last round.',
    bullets: [
      'At the top of your events',
      'Rounds and results as they happen',
      'As many events as you like',
    ],
    placement: WebPlacement.event,
    surface: 'favorite_event',
    legacy: ['save favorite events', 'save this event'],
  ),
  followVideoAuthor(
    art: PaywallArt.night,
    picture: VisitorPicture.creator,
    headline: ('Follow this', 'creator.'),
    line: 'See when a stream covers your game.',
    bullets: [
      'Videos right beside the board',
      'Live streams of the events you watch',
      'One list of creators everywhere',
    ],
    placement: WebPlacement.board,
    surface: 'follow_video_author',
    legacy: ['follow video authors'],
  ),
  starRepertoire(
    art: PaywallArt.night,
    picture: VisitorPicture.opening,
    headline: ('Follow the lines', 'you play.'),
    bullets: [
      'New games in your openings',
      'Know when strong players play them',
      'Also in the phone app',
    ],
    placement: WebPlacement.board,
    surface: 'repertoire_star',
    legacy: ['star your repertoire'],
  ),
  openLibrary(
    art: PaywallArt.dawn,
    picture: VisitorPicture.games,
    headline: ('Your Library,', 'everywhere.'),
    bullets: [
      'Folders for the games you study',
      'Your likes and saved analysis',
      'Books and databases next to your games',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your library'],
  ),
  openCloudLibrary(
    art: PaywallArt.dawn,
    picture: VisitorPicture.games,
    headline: ('Your cloud', 'Library.'),
    line: 'This folder is kept in a ChessEver account.',
    bullets: [
      'Your folders on every device',
      'Your lines and comments, kept with each game',
      'Files on this computer need no account',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your cloud library'],
  ),
  openRepertoire(
    art: PaywallArt.night,
    picture: VisitorPicture.opening,
    headline: ('Follow the lines', 'you play.'),
    bullets: [
      'New games in your openings',
      'Know when strong players play them',
      'Also in the phone app',
    ],
    placement: WebPlacement.library,
    surface: 'web_account_pane',
    legacy: ['open your repertoire'],
  ),
  viewFavorites(
    art: PaywallArt.dusk,
    picture: VisitorPicture.players,
    headline: ('Your players,', 'in one place.'),
    bullets: [
      'Live games of the players you follow',
      'Your saved events, rounds and results',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.player,
    surface: 'web_account_pane',
    legacy: ['view your favorites', 'view your saved event'],
  ),
  openProfile(
    art: PaywallArt.dusk,
    picture: VisitorPicture.lastMoves,
    headline: ('Your games', 'and ratings.'),
    bullets: [
      'Your ratings for bullet, blitz and rapid',
      'Your results over time',
      'Settings that follow you everywhere',
    ],
    placement: WebPlacement.account,
    surface: 'web_account_pane',
    legacy: ['open your profile', 'see your games'],
  ),
  inviteFriends(
    art: PaywallArt.dawn,
    picture: VisitorPicture.players,
    headline: ('Bring your', 'chess friends.'),
    bullets: [
      'A link of your own',
      '100 points for each friend who joins',
      'See who has joined',
    ],
    placement: WebPlacement.account,
    surface: 'friend_rewards',
    legacy: ['view your referrals and points'],
  ),
  inviteContest(
    art: PaywallArt.dusk,
    picture: VisitorPicture.contest,
    headline: ('Get your', 'invite link.'),
    bullets: [
      'One link for all your chess friends',
      'Each friend who joins counts as one',
      'Your place on the leaderboard',
    ],
    placement: WebPlacement.account,
    surface: 'referral_contest',
    legacy: ['join the referral contest'],
  ),
  viewInbox(
    art: PaywallArt.dawn,
    picture: VisitorPicture.chat,
    headline: ('Your', 'Inbox.'),
    bullets: [
      'What’s new on ChessEver',
      'Tips for getting more out of it',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.account,
    surface: 'web_account_pane',
    legacy: ['view your inbox'],
  ),
  myLikes(
    art: PaywallArt.dusk,
    picture: VisitorPicture.likedGames,
    headline: ('The games', 'you loved.'),
    bullets: [
      'All your likes in one list',
      'Your vote in the community ranking',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.library,
    surface: 'my_likes',
    legacy: ['see your liked games'],
  ),
  likesRanking(
    art: PaywallArt.dusk,
    picture: VisitorPicture.likedGames,
    headline: ('The games', 'everyone loves.'),
    bullets: [
      'The whole ranking, not only the top',
      'Your own votes count',
      'All your likes in one list',
    ],
    placement: WebPlacement.library,
    surface: 'likes_ranking',
    legacy: ['see the full likes ranking'],
  ),
  newsFavorites(
    art: PaywallArt.dusk,
    picture: VisitorPicture.players,
    headline: ('News about', 'your favorites.'),
    bullets: [
      'The players and events you follow, first',
      'Follow anyone in one tap',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.news,
    surface: 'news_favorites',
    legacy: ['see news about your favorites'],
  ),
  toby(
    art: PaywallArt.night,
    picture: VisitorPicture.toby,
    headline: ('What would', 'humans play?'),
    bullets: [
      'The moves people choose, not engines',
      'Works in any position',
      'Live and finished games',
    ],
    placement: WebPlacement.board,
    surface: 'engine_toby_tab',
    legacy: ['see toby predicts', 'use toby'],
  ),
  botvinnik(
    art: PaywallArt.night,
    picture: VisitorPicture.chat,
    headline: ('Ask', 'Botvinnik.'),
    bullets: [
      'Any position, game or opening',
      'Free questions every day',
      'Your chats are saved',
    ],
    placement: WebPlacement.board,
    surface: 'botvinnik',
    legacy: ['use botvinnik', 'talk to botvinnik'],
  ),
  exploreOpenings(
    art: PaywallArt.night,
    picture: VisitorPicture.opening,
    headline: ('Every move', 'from here.'),
    bullets: [
      'How often each move is played',
      'The games behind every move',
      'Trees from your own databases',
    ],
    placement: WebPlacement.board,
    surface: 'explore_openings',
    legacy: ['explore openings'],
  ),
  browseDatabaseGames(
    art: PaywallArt.night,
    picture: VisitorPicture.games,
    headline: ('Every game', 'with this position.'),
    bullets: [
      'Millions of games, searchable by position',
      'Open any game on the board',
      'Save the ones you study',
    ],
    placement: WebPlacement.board,
    surface: 'browse_database_games',
    legacy: ['browse database games'],
  ),
  filterEvents(
    art: PaywallArt.dawn,
    picture: VisitorPicture.filters,
    headline: ('Only the events', 'you want.'),
    bullets: [
      'Format, rating and video',
      'Your filters stay set',
      'Your favorites come first',
    ],
    placement: WebPlacement.event,
    surface: 'filter_events',
    legacy: ['filter events', 'filter events with video'],
  ),
  continueStudy(
    art: PaywallArt.night,
    picture: VisitorPicture.opening,
    headline: ('Your line', 'goes on.'),
    line: 'You are right where you stopped.',
    bullets: [
      'No limit on moves',
      'Nothing you played is lost',
      'Save it with your notes',
    ],
    placement: WebPlacement.board,
    surface: 'continue_study',
    legacy: ['continue your study'],
  ),
  analyzeGame(
    art: PaywallArt.dusk,
    picture: VisitorPicture.report,
    headline: ('See where it', 'was decided.'),
    bullets: [
      'Every key moment and best move',
      'Accuracy for both players',
      'Reports are part of Premium',
    ],
    placement: WebPlacement.board,
    surface: 'analyze_game',
    legacy: ['analyze this game', 'create reports'],
  ),
  generateGif(
    art: PaywallArt.dusk,
    picture: VisitorPicture.lastMoves,
    headline: ('Turn it into', 'a GIF.'),
    bullets: [
      'Ready in seconds',
      'Post it anywhere',
      'Your own board and pieces',
    ],
    placement: WebPlacement.board,
    surface: 'generate_gif',
    legacy: ['generate a gif'],
  ),
  shareVideo(
    art: PaywallArt.night,
    picture: VisitorPicture.video,
    headline: ('Your video,', 'beside the board.'),
    bullets: [
      'Everyone at this game can watch',
      'Your name is on it',
      'Streams and finished videos',
    ],
    placement: WebPlacement.board,
    surface: 'share_video',
    legacy: ['share your video'],
  ),
  starCollection(
    art: PaywallArt.night,
    picture: VisitorPicture.likedGames,
    headline: ('Keep this', 'collection close.'),
    bullets: [
      'In your Library, one tap away',
      'New games as they arrive',
      'The same on phone, computer and web',
    ],
    placement: WebPlacement.collection,
    surface: 'star_collection',
    legacy: ['star collections'],
  ),
  watchMoreGames(
    art: PaywallArt.dusk,
    picture: VisitorPicture.lastMoves,
    headline: ('Keep', 'watching.'),
    line: 'You have seen plenty as a guest.',
    bullets: [
      'Every live event, free',
      'The engine on every board',
      'Your likes and favorites kept',
    ],
    placement: WebPlacement.board,
    surface: 'watch_more_games',
    legacy: ['watch more games'],
  ),
  upgrade(
    art: PaywallArt.dawn,
    picture: VisitorPicture.games,
    headline: ('Sign in,', 'then Premium.'),
    bullets: [
      'Your plan follows you to every device',
      'You see the price before you pay',
    ],
    placement: WebPlacement.premium,
    surface: 'premium_checkout',
    legacy: ['upgrade', 'subscribe'],
  ),
  generic(
    art: PaywallArt.dawn,
    picture: VisitorPicture.players,
    headline: ('Your chess,', 'everywhere.'),
    bullets: [
      'Favorites, likes and saved games',
      'Library and Repertoire on every device',
      'Free, or keep the Premium you have',
    ],
    placement: WebPlacement.account,
    surface: 'web_account',
    legacy: [],
  );

  const VisitorGateAction({
    required this.art,
    required this.picture,
    required this.headline,
    this.line = '',
    required this.bullets,
    required this.placement,
    required this.surface,
    required this.legacy,
  });

  /// The scene behind [picture].
  final PaywallArt art;
  final VisitorPicture picture;

  /// Two lines, the second one italic.
  final (String, String) headline;

  /// One sentence under the headline, or empty.
  final String line;

  /// What the free account gives here.
  final List<String> bullets;

  /// Above [bullets].
  String get heading => switch (this) {
    upgrade => 'One account, one plan',
    analyzeGame => 'Sign in first',
    _ => 'Free with an account',
  };

  /// The small line under the sign-in buttons.
  String get note =>
      this == upgrade ? 'Checkout opens right after.' : kVisitorGateTrustLine;

  /// [headline] in one line, for screen readers and page titles.
  String get title => '${headline.$1} ${headline.$2}';

  /// [headline] for the very thing that was pressed.
  (String, String) headlineFor(VisitorGateAbout? about) {
    if (about?.player case final player?) {
      final name = playerSurname(player.playerName);
      if (this == favoritePlayer) return ('Follow', '$name.');
      if (this == playerLinks) return ('Find $name', 'online.');
    }
    if (about?.name case final name?
        when this == followVideoAuthor && name.length <= 24) {
      return ('Follow', '$name.');
    }
    return headline;
  }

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
  /// for, so those callers get the right picture and bullets on the web.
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

/// The short line under the buttons when offering a free account.
const String kVisitorGateTrustLine = 'Free account. No card needed.';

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
/// [about] is the player, game or event that was pressed.
Future<bool> requestVisitorGate(
  BuildContext context,
  VisitorGateAction action, {
  VisitorGateAbout? about,
}) => requestVisitorSheet(
  () => showVisitorGateSheet(context, action, about: about),
);

/// [requestVisitorGate] for a sheet of its own ([show]).
Future<bool> requestVisitorSheet(Future<bool> Function() show) {
  if (!_needsAccount) return Future.value(true);
  // Held shortcuts and repeated taps must not queue sheets or replay twice.
  if (_pending != null) return Future.value(false);
  return _pending = show().whenComplete(() => _pending = null);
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
