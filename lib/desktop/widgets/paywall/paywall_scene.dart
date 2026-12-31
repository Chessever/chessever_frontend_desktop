import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:country_flags/country_flags.dart';
import 'package:dartchess/dartchess.dart' show Move, Side;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart'
    show isValidGameFen;
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';

part 'paywall_positions.dart';

/// The phone paywalls' pictures (`paywall_picture.dart` there): one valley in
/// three lights, and in it the thing the reader tapped. Dark in both themes.
enum PaywallArt {
  dawn(Color(0xFF0A1426)),
  night(Color(0xFF031018)),
  dusk(Color(0xFF081224));

  const PaywallArt(this.ground);

  /// The scene's darkest tone, under the words.
  final Color ground;

  String get _asset => 'assets/site_pages/scene-$name.webp';
  String get _wideAsset => 'assets/site_pages/scene-$name-wide.webp';
}

enum PaywallSubject {
  /// The flag of the country on the Countrymen page, in the scene's place.
  flag,

  /// The reader's own favorites.
  lineup,

  /// A game that plays its last moves.
  replay,

  /// One position with its score.
  board,

  /// Several games, kept together.
  stack,

  /// The two players of the game that was pressed.
  versus,
}

/// A player as the pictures' cards take one.
FavoritePlayer paywallPlayer({
  required String name,
  String? title,
  String? federation,
  int? rating,
  int? fideId,
}) => FavoritePlayer(
  id: '${fideId ?? name}',
  userId: '',
  fideId: fideId == null ? null : '$fideId',
  playerName: name,
  metadata: {
    'title': title,
    'countryCode': federation,
    'rating': (rating ?? 0) > 0 ? rating : null,
  },
  createdAt: _never,
  updatedAt: _never,
);

final _never = DateTime.utc(2000);

/// The game somebody pressed: its players, and its board where one is at hand.
@immutable
class PaywallGame {
  const PaywallGame(this.white, this.black, {this.fen, this.move});

  factory PaywallGame.of(GamesTourModel game) {
    FavoritePlayer side(PlayerCard card) => paywallPlayer(
      name: card.displayName,
      title: card.title,
      federation:
          card.countryCode.isNotEmpty ? card.countryCode : card.federation,
      rating: card.rating,
      fideId: card.fideId,
    );
    return PaywallGame(
      side(game.whitePlayer),
      side(game.blackPlayer),
      fen: isValidGameFen(game.fen ?? '') ? game.fen : null,
      move: game.lastMove,
    );
  }

  final FavoritePlayer white;
  final FavoritePlayer black;
  final String? fen;

  /// The last move, as "e2e4".
  final String? move;

  String get names =>
      '${playerSurname(white.playerName)} – ${playerSurname(black.playerName)}';

  /// "Bok against So,", over an italic second line.
  String get headline =>
      '${playerSurname(white.playerName)} against '
      '${playerSurname(black.playerName)},';

  List<FavoritePlayer> get players => [white, black];
}

/// What one paywall shows beside its offer.
@immutable
class PaywallScene {
  const PaywallScene(
    this.art,
    this.subject, {
    this.title,
    this.line,
    this.position = kPaywallMoment,
    this.stack = _savedGames,
  });

  /// The scene for a tapped feature. Only the ones the phone has a picture for
  /// bring words of their own; the rest keep the feature's name.
  factory PaywallScene.of(
    DesktopAccessReason reason,
    DesktopAccessContext? context, {
    bool ownCountry = true,
    PaywallGame? game,
  }) {
    final paid = reason == DesktopAccessReason.premiumPaidSource;
    // "Copy" and "Save" name the action instead (desktop_paywall_copy.dart).
    final opens =
        context?.action == DesktopAction.openContent ||
        context?.action == DesktopAction.previewNavigate;
    if (paid && context?.origin == DesktopDiscoveryOrigin.countrymen) {
      return PaywallScene(
        PaywallArt.night,
        PaywallSubject.flag,
        title:
            opens
                ? (
                  'Every game from',
                  ownCountry ? 'your country.' : 'this country.',
                )
                : null,
        line: opens ? 'Open any of them, live or finished.' : null,
      );
    }
    if (paid && context?.origin == DesktopDiscoveryOrigin.favorites) {
      return PaywallScene(
        PaywallArt.dusk,
        PaywallSubject.lineup,
        position: _emptyFavorites,
        title: opens ? ('Every game your', 'favorites play.') : null,
        line:
            opens
                ? 'Current ones are free. Premium opens the past ones.'
                : null,
      );
    }
    if (game != null &&
        (paid || reason == DesktopAccessReason.premiumEventDiscovery)) {
      return PaywallScene(
        PaywallArt.night,
        PaywallSubject.versus,
        title: (game.headline, 'move by move.'),
        line: 'And every other game in the database.',
      );
    }
    return switch (reason) {
      DesktopAccessReason.quotaFavoritePlayers => const PaywallScene(
        PaywallArt.dusk,
        PaywallSubject.lineup,
        position: _emptyLineup,
        title: ('Follow your', 'whole lineup.'),
        line: 'Add as many players as you like.',
      ),
      DesktopAccessReason.premiumEventDiscovery => const PaywallScene(
        PaywallArt.dawn,
        PaywallSubject.replay,
        title: ('Replay past', 'tournaments.'),
        line:
            'Open any game from a finished event. '
            'Live and current events stay free.',
      ),
      DesktopAccessReason.quotaCloudSavedGames ||
      DesktopAccessReason.quotaCloudDatabases => PaywallScene(
        PaywallArt.dawn,
        PaywallSubject.stack,
        stack:
            reason == DesktopAccessReason.quotaCloudDatabases
                ? _databases
                : _savedGames,
        title: ('Keep every game', 'you play.'),
        line: 'Save your games and preparation without counting slots.',
      ),
      _ => PaywallScene(
        PaywallArt.night,
        PaywallSubject.board,
        position: _positionFor(reason, context),
      ),
    };
  }

  final PaywallArt art;
  final PaywallSubject subject;

  /// Also used when the reader's favorites have not loaded.
  final PaywallMoment position;
  final PaywallStack stack;

  /// Two lines, the second one italic.
  final (String, String)? title;
  final String? line;
}

/// The scene, filling its box and dark under the words.
class PaywallBackdrop extends StatelessWidget {
  const PaywallBackdrop(
    this.scene, {
    super.key,
    this.alignment = Alignment.topCenter,
    this.wide = false,
  });

  final PaywallScene scene;

  /// Behind a whole page: a larger drawing of the scene's upper half.
  final bool wide;

  /// What a box much wider than the scene shows of it.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final ground = scene.art.ground;
    if (scene.subject == PaywallSubject.flag) return ColoredBox(color: ground);
    return ExcludeSemantics(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: ground),
            Image.asset(
              wide ? scene.art._wideAsset : scene.art._asset,
              fit: BoxFit.cover,
              alignment: alignment,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .3, .56, 1],
                  colors: [
                    ground.withValues(alpha: .16),
                    ground.withValues(alpha: 0),
                    ground.withValues(alpha: .78),
                    ground.withValues(alpha: .94),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A country's flag hanging down to the words and fading into the ground just
/// behind their first line.
class _Flag extends StatelessWidget {
  const _Flag(this.country, this.ground);

  static const _behind = 34.0;

  final String country;
  final Color ground;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: -_behind,
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _FlagCloth(country),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .36, .82, 1],
                    colors: [
                      ground.withValues(alpha: .3),
                      ground.withValues(alpha: 0),
                      ground.withValues(alpha: .76),
                      ground,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// A country's flag as cloth: soft folds of light and shade over the flat
/// artwork.
class _FlagCloth extends StatelessWidget {
  const _FlagCloth(this.country);

  final String country;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (country.length == 3)
        // FIDE codes distinguish England, Scotland and Wales, all ISO GB.
        LayoutBuilder(
          builder:
              (context, box) => FederationFlag(
                federation: country,
                width: box.maxWidth,
                height: box.maxHeight,
                borderRadius: BorderRadius.zero,
              ),
        )
      else
        CountryFlag.fromCountryCode(
          country,
          theme: const ImageTheme(
            width: double.infinity,
            height: double.infinity,
          ),
        ),
      for (final (angle, colors) in const [
        (
          .42,
          [
            Color(0x4C000000),
            Color(0x30FFFFFF),
            Color(0x27000000),
            Color(0x36FFFFFF),
            Color(0x40000000),
            Color(0x20FFFFFF),
            Color(0x3A000000),
            Color(0x2DFFFFFF),
            Color(0x59000000),
          ],
        ),
        (
          .16,
          [
            Color(0x2D000000),
            Color(0x00000000),
            Color(0x20000000),
            Color(0x19FFFFFF),
            Color(0x00000000),
            Color(0x27000000),
          ],
        ),
      ])
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1, -angle),
              end: Alignment(1, angle),
              colors: colors,
            ),
          ),
        ),
    ],
  );
}

/// What stands in the scene, drawn into the room its words leave.
class PaywallPicture extends StatelessWidget {
  const PaywallPicture(
    this.scene, {
    super.key,
    this.country,
    this.players = const [],
  });

  final PaywallScene scene;

  /// ISO country or FIDE federation code of the flag.
  final String? country;
  final List<FavoritePlayer> players;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: MediaQuery.withNoTextScaling(
      child: LayoutBuilder(
        builder: (context, box) {
          final room = box.biggest;
          if (scene.subject == PaywallSubject.flag) {
            return country == null
                ? const SizedBox.shrink()
                : _Flag(country!, scene.art.ground);
          }
          // The scene alone says more than a picture too small to read.
          if (room.height < 118) return const SizedBox.shrink();
          final side = math.min(room.height - 54, room.width * .5);
          return Center(
            child: switch (scene.subject) {
              PaywallSubject.lineup when players.isNotEmpty => _Lineup(
                players,
                room,
              ),
              PaywallSubject.versus when players.length == 2 => PaywallVersus(
                players,
                room,
              ),
              PaywallSubject.replay => _Replay(side),
              PaywallSubject.stack => _Stack(room, scene.stack),
              _ => _Game(scene.position, side),
            },
          );
        },
      ),
    ),
  );
}

/// The dark card in which a scene shows the app's own things.
class PaywallCard extends StatelessWidget {
  const PaywallCard({super.key, this.padding, required this.child});

  final EdgeInsets? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFF0C0C0E),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x80000000),
          blurRadius: 28,
          offset: Offset(0, 12),
        ),
      ],
    ),
    child: child,
  );
}

/// Up to three favorites, the first one in the middle and a step ahead.
class _Lineup extends StatelessWidget {
  const _Lineup(this.players, this.room);

  final List<FavoritePlayer> players;
  final Size room;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: math.min(room.width - 48, 440),
    height: math.min(room.height - 32, 240),
    child: FittedBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 10,
        children: switch (players.take(3).toList()) {
          [final first, final second, final third] => [
            PaywallPlayerCard(second, 108),
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: PaywallPlayerCard(first, 126),
            ),
            PaywallPlayerCard(third, 108),
          ],
          final fewer => [
            for (final player in fewer) PaywallPlayerCard(player, 126),
          ],
        },
      ),
    ),
  );
}

/// The two players of a game, facing each other.
class PaywallVersus extends StatelessWidget {
  const PaywallVersus(this.players, this.room, {super.key});

  final List<FavoritePlayer> players;
  final Size room;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: math.min(room.width - 48, 440),
    height: math.min(room.height - 32, 250),
    child: FittedBox(
      child: Row(
        spacing: 20,
        children: [
          PaywallPlayerCard(players.first, 150),
          Text(
            'vs',
            style: TextStyle(
              fontFamily: 'InstrumentSerif',
              fontStyle: FontStyle.italic,
              fontSize: 34,
              height: 1,
              color: PremiumTone.scene.emphasis,
            ),
          ),
          PaywallPlayerCard(players.last, 150),
        ],
      ),
    ),
  );
}

/// "Carlsen, Magnus" leads with the surname; "Magnus Carlsen" ends in it, and
/// "Praggnanandhaa R" in an initial.
String playerSurname(String fullName) {
  final name = fullName.trim();
  final comma = name.indexOf(',');
  if (comma > 0) return name.substring(0, comma).trim();
  return name
      .split(RegExp(r'\s+'))
      .lastWhere(
        (part) => part.replaceAll('.', '').length > 1,
        orElse: () => name,
      );
}

/// A favorite as a card: photo, title, flag and rating.
class PaywallPlayerCard extends ConsumerWidget {
  const PaywallPlayerCard(this.player, this.width, {super.key});

  final FavoritePlayer player;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url =
        ref
            .watch(playerPhotoProvider(int.tryParse(player.fideId ?? '')))
            .valueOrNull;
    final title = player.metadata['title']?.toString() ?? '';
    final federation = player.metadata['countryCode']?.toString() ?? '';
    final rating = int.tryParse('${player.metadata['rating']}') ?? 0;
    // FIDE's photos hold the face in their upper part, over a good deal of
    // jacket and table.
    final near = url == null ? width : width * 1.5;
    return PaywallCard(
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            ClipRect(
              child: SizedBox.square(
                dimension: width,
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxWidth: near,
                  maxHeight: near,
                  child: PlayerInitialsAvatarCompact(
                    photoUrl: url?.replaceFirst(
                      'width=300&height=300',
                      'width=600&height=600',
                    ),
                    initials: getPlayerInitials(player.playerName),
                    size: near,
                    borderRadius: 0,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 9, 7, 10),
              child: Column(
                spacing: 5,
                children: [
                  // One height for all, also when a long name is drawn smaller.
                  SizedBox(
                    height: 18,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (title.isNotEmpty)
                              TextSpan(
                                text: '$title ',
                                style: const TextStyle(
                                  color: Color(0xFFF6C37A),
                                ),
                              ),
                            TextSpan(text: playerSurname(player.playerName)),
                          ],
                        ),
                        maxLines: 1,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: width < 120 ? 13.5 : 15,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 15,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        if (federation.isNotEmpty)
                          FederationFlag(
                            federation: federation,
                            width: 19,
                            height: 13,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        if (rating > 0)
                          Text(
                            '$rating',
                            style: TextStyle(
                              color: PremiumTone.scene.quiet,
                              fontSize: 13,
                              height: 1.1,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A position, the move that led to it and its score for White.
typedef PaywallMoment = ({String fen, String move, int cp});

typedef PaywallStack =
    ({PaywallMoment left, PaywallMoment front, PaywallMoment right});

/// The shared setup illustration. Carlsen - Mamedyarov, Total Chess 2026.

const PaywallMoment kPaywallMoment = (
  fen: '3r2k1/6bp/p3p1p1/5q2/3n1B2/Pr5P/1P2BPP1/1R1QR1K1 w - - 1 25',
  move: 'c5f5',
  cp: 144,
);

/// Game 12 of the 2026 World Championship, Gukesh - Sindarov: its last moves.
const List<PaywallMoment> kPaywallFinale = [
  (
    fen: '1k2r3/1ppbrpR1/p2pq3/7p/2PB1b1P/1PPB1P2/P1K2Q2/7R w - - 2 32',
    move: 'c6d7',
    cp: -137,
  ),
  (
    fen: '1k2r3/1ppbrpR1/p2pq3/7p/2PB1b1P/1PPB1P2/P1K3Q1/7R b - - 3 32',
    move: 'f2g2',
    cp: -460,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2pq3/2p4p/2PB1b1P/1PPB1P2/P1K3Q1/7R w - - 0 33',
    move: 'c7c5',
    cp: -307,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2pq3/2p4p/2P2b1P/1PPB1P2/P1K2BQ1/7R b - - 1 33',
    move: 'd4f2',
    cp: -478,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2p4/2p4p/2P2b1P/1PPB1P2/P1K1qBQ1/7R w - - 2 34',
    move: 'e6e2',
    cp: -454,
  ),
];

/// The website's own board, to look at only.
class PaywallBoard extends StatelessWidget {
  const PaywallBoard(this.fen, this.move, this.size, {super.key});

  static const _look = BoardSettingsNew();

  final String fen;

  /// The last move, as "e2e4", or null for none.
  final String? move;
  final double size;

  @override
  Widget build(BuildContext context) => StaticChessboard(
    size: size,
    orientation: Side.white,
    fen: fen,
    lastMove: Move.parse(move ?? ''),
    settings: StaticChessboardSettings(
      enableCoordinates: false,
      colorScheme: _look.colorScheme,
      pieceAssets: _look.pieceAssets,
      animationDuration: const Duration(milliseconds: 280),
    ),
  );
}

/// A position with its score bar.
class _Game extends StatelessWidget {
  const _Game(this.at, this.size);

  final PaywallMoment at;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Lichess's winning chances from centipawns.
    final white = 1 / (1 + math.exp(-.00368208 * at.cp));
    return PaywallCard(
      padding: const EdgeInsets.all(10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 9,
              height: size,
              child: ColoredBox(
                color: const Color(0xFF2B3036),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 280),
                    widthFactor: 1,
                    heightFactor: white,
                    child: const ColoredBox(color: Colors.white),
                  ),
                ),
              ),
            ),
            PaywallBoard(at.fen, at.move, size),
          ],
        ),
      ),
    );
  }
}

/// Plays [kPaywallFinale] once and rests on the final position, which is there from
/// the start for a reader who wants less motion.
class _Replay extends StatefulWidget {
  const _Replay(this.size);

  final double size;

  @override
  State<_Replay> createState() => _ReplayState();
}

class _ReplayState extends State<_Replay> {
  int _at = 0;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _at = kPaywallFinale.length - 1;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 1400), (timer) {
        setState(() => _at++);
        if (_at == kPaywallFinale.length - 1) timer.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Game(kPaywallFinale[_at], widget.size);
}

/// Three games, kept together.
class PaywallFan extends StatelessWidget {
  const PaywallFan(this.size, {super.key, this.databases = false});

  final double size;
  final bool databases;

  @override
  Widget build(BuildContext context) =>
      _Stack(Size(size / .34, size + 48), databases ? _databases : _savedGames);
}

class _Stack extends StatelessWidget {
  const _Stack(this.room, this.games);

  final PaywallStack games;

  final Size room;

  @override
  Widget build(BuildContext context) {
    final size = math.min(room.width * .34, room.height - 48);
    Widget card(PaywallMoment at, {double turn = 0, double dx = 0}) =>
        Transform.translate(
          offset: Offset(size * dx, turn == 0 ? 0 : size * .04),
          child: Transform.rotate(
            angle: turn,
            child: PaywallCard(
              padding: const EdgeInsets.all(7),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: PaywallBoard(at.fen, at.move, size),
              ),
            ),
          ),
        );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        card(games.left, turn: -.13, dx: -.56),
        card(games.right, turn: .13, dx: .56),
        card(games.front),
      ],
    );
  }
}

/// Words at the foot of a scene and the picture in the room above them.
///
/// Beside the offer it takes the height it is given. Above one ([offer]), the
/// picture gets what the window leaves once the words, the price and its
/// button have theirs, so neither is cut off in a phone browser.
class PaywallSceneLayout extends MultiChildRenderObjectWidget {
  PaywallSceneLayout({
    super.key,
    required Widget backdrop,
    required Widget picture,
    required Widget words,
    Widget? offer,
    this.window = 0,
    required this.least,
    this.most = double.infinity,
  }) : super(children: [backdrop, picture, words, if (offer != null) offer]);

  /// The height the dialog can show at once.
  final double window;

  /// The picture's own height.
  final double least;
  final double most;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaywallScene(window, least, most);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderPaywallScene renderObject,
  ) => renderObject.update(window, least, most);
}

class _RenderPaywallScene extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  _RenderPaywallScene(this._window, this._least, this._most);

  double _window;
  double _least;
  double _most;

  void update(double window, double least, double most) {
    if (window == _window && least == _least && most == _most) return;
    _window = window;
    _least = least;
    _most = most;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  RenderBox get _picture => childAfter(firstChild!)!;
  RenderBox get _words => childAfter(_picture)!;
  RenderBox? get _offer => childAfter(_words);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _words.getMinIntrinsicHeight(width) + _least;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _words.getMaxIntrinsicHeight(width) + _least;

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _words.getMaxIntrinsicWidth(double.infinity);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final offer = _offer;
    final own = BoxConstraints.tightFor(width: width);
    _words.layout(own, parentUsesSize: true);
    offer?.layout(own, parentUsesSize: true);
    final words = _words.size.height;
    final below = offer?.size.height ?? 0;
    final scene =
        constraints.hasTightHeight
            ? constraints.maxHeight - below
            : (_window - below).clamp(words + _least, words + _most);
    firstChild!.layout(BoxConstraints.tight(Size(width, scene)));
    _picture.layout(
      BoxConstraints.tight(Size(width, math.max(0, scene - words))),
    );
    void place(RenderBox child, double top) =>
        (child.parentData! as MultiChildLayoutParentData).offset = Offset(
          0,
          top,
        );
    place(_words, scene - words);
    if (offer != null) place(offer, scene);
    size = constraints.constrain(Size(width, scene + below));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
