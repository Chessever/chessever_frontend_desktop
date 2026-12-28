import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/desktop/panes/contest_street.dart';
import 'package:chessever/desktop/panes/friend_rewards.dart' show contestPrizes;
import 'package:chessever/desktop/site_pages/widgets/gift_scene.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/widgets/federation_flag.dart';

const _card = Color(0xFF0C0C0E);
const _heart = Color(0xFFFF453A);
const _shadow = [
  BoxShadow(color: Color(0x73000000), blurRadius: 16, offset: Offset(0, 6)),
];
const _text = TextStyle(
  color: Colors.white,
  fontSize: 15.5,
  height: 1.3,
  fontWeight: FontWeight.w600,
);

/// What the visitor pressed, standing in the sheet's scene. Drawn at one size
/// and made smaller where there is less room.
class VisitorGatePicture extends StatelessWidget {
  const VisitorGatePicture(this.action, {super.key, this.about});

  final VisitorGateAction action;
  final VisitorGateAbout? about;

  /// The height the pictures are drawn for.
  static const height = 238.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: MediaQuery.withNoTextScaling(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: height),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: FittedBox(
              child: Padding(
                // Room for the round mark at a card's corner.
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: _picture(),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _picture() => switch (action.picture) {
    VisitorPicture.player when about?.player != null => _Marked(
      _heart,
      Icons.favorite_rounded,
      PaywallPlayerCard(about!.player!, 156),
    ),
    VisitorPicture.links when about?.player != null => Row(
      spacing: 20,
      children: [
        PaywallPlayerCard(about!.player!, 140),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 9,
          children: [_Pill('Chess.com'), _Pill('Lichess'), _Pill('Social')],
        ),
      ],
    ),
    VisitorPicture.player ||
    VisitorPicture.links ||
    VisitorPicture.players ||
    VisitorPicture.contest => const _Players(),
    VisitorPicture.event => switch (about?.event) {
      final event? => _Marked(
        _heart,
        Icons.favorite_rounded,
        _EventCard(event),
      ),
      null => const _Marked(
        _heart,
        Icons.favorite_rounded,
        PaywallFan(172, databases: true),
      ),
    },
    VisitorPicture.creator => _Beside(
      _Tile(
        mark: Icons.favorite_rounded,
        name: about?.name ?? 'Your creators',
        live: true,
      ),
    ),
    VisitorPicture.video => const _Beside(_Tile(name: 'Your analysis')),
    VisitorPicture.filters => const SizedBox(
      width: 400,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          _Pill('Classical', on: true),
          _Pill('Rapid'),
          _Pill('Blitz'),
          _Pill('With video', on: true),
          _Pill('2600 and up'),
          _Pill('In my country', on: true),
          _Pill('Live now'),
        ],
      ),
    ),
    VisitorPicture.game => _Marked(
      action == VisitorGateAction.likeGame ? _heart : PremiumTone.scene.accent,
      action == VisitorGateAction.likeGame
          ? Icons.favorite_rounded
          : Icons.folder_rounded,
      _GameCard(about?.game),
    ),
    VisitorPicture.games =>
      action == VisitorGateAction.createCloudFolder
          ? _Marked(
            PremiumTone.scene.accent,
            Icons.add_rounded,
            const PaywallFan(172),
            inset: 72,
          )
          : PaywallFan(
            172,
            databases: action == VisitorGateAction.browseDatabaseGames,
          ),
    VisitorPicture.likedGames => const _Marked(
      _heart,
      Icons.favorite_rounded,
      PaywallFan(172, databases: true),
      inset: 72,
    ),
    VisitorPicture.book => _Book(about?.name ?? 'My best games'),
    VisitorPicture.opening => const _Moves(_najdorf, 650),
    VisitorPicture.lastMoves => const _Moves(kPaywallFinale, 1300),
    VisitorPicture.report => const _Report(),
    VisitorPicture.toby => const _Beside(_TobyMoves()),
    VisitorPicture.chat => const _Chat(),
  };
}

/// The contest's street with its five prizes, as on its own page.
class VisitorContestStreet extends StatelessWidget {
  const VisitorContestStreet({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ContestStreet(
      width: width,
      ground: GiftScene.sky,
      houses: [
        for (final prize in contestPrizes)
          StreetHouse(place: '', prize: prize, name: ''),
      ],
      outside: '',
      fireworks: false,
      words: const SizedBox(height: 20),
    ),
  );
}

/// [child] with a round mark at its corner.
class _Marked extends StatelessWidget {
  const _Marked(this.color, this.icon, this.child, {this.inset = 0});

  final Color color;
  final IconData icon;
  final Widget child;

  /// How far the mark stands inside [child]'s box, for a middle card.
  final double inset;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned(
        top: -13,
        right: inset - 13,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: _shadow,
          ),
          child: Icon(
            icon,
            size: 26,
            color: color == _heart ? Colors.white : PremiumTone.scene.onAccent,
          ),
        ),
      ),
    ],
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.on = false});

  final String text;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final ink = on ? PremiumTone.scene.onAccent : const Color(0xFFDBE6EC);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: on ? PremiumTone.scene.accent : const Color(0xE60C0C0E),
        borderRadius: BorderRadius.circular(22),
        boxShadow: _shadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (on) Icon(Icons.check_rounded, size: 18, color: ink),
          Text(text, style: _text.copyWith(color: ink)),
        ],
      ),
    );
  }
}

/// Three players everyone knows. No ratings: those would go stale here.
class _Players extends StatelessWidget {
  const _Players();

  static final _known = [
    for (final (name, federation, fideId) in const [
      ('Caruana, Fabiano', 'USA', 2020009),
      ('Carlsen, Magnus', 'NOR', 1503014),
      ('Nakamura, Hikaru', 'USA', 2016192),
    ])
      paywallPlayer(
        name: name,
        title: 'GM',
        federation: federation,
        fideId: fideId,
      ),
  ];

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: 11,
    children: [
      PaywallPlayerCard(_known[0], 124),
      Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: PaywallPlayerCard(_known[1], 144),
      ),
      PaywallPlayerCard(_known[2], 124),
    ],
  );
}

/// The pressed event as its card, with its own picture once that is here.
class _EventCard extends ConsumerWidget {
  const _EventCard(this.event);

  final GroupEventCardModel event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(eventArtworkProvider(event.id)).valueOrNull;
    final live = event.tourEventCategory == TourEventCategory.live;
    return PaywallCard(
      child: SizedBox(
        width: 330,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EventHeroArtwork(
              image: art?.imageUrl,
              location: art?.location ?? event.location,
              width: 330,
              aspect: 330 / 124,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text.copyWith(fontSize: 16.5),
                  ),
                  Text.rich(
                    TextSpan(
                      text: event.dates,
                      children: [
                        if (live)
                          TextSpan(
                            text: '${event.dates.isEmpty ? '' : '  '}● Live',
                            style: const TextStyle(color: Color(0xFF4FD1F5)),
                          ),
                      ],
                    ),
                    style: TextStyle(
                      color: PremiumTone.scene.quiet,
                      fontSize: 13.5,
                      height: 1.3,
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

/// The pressed game with its players under the board.
class _GameCard extends StatelessWidget {
  const _GameCard(this.game);

  final PaywallGame? game;

  @override
  Widget build(BuildContext context) {
    final game = this.game;
    final fen = game?.fen;
    Widget flag(String? code) => FederationFlag(
      federation: code ?? '',
      width: 18,
      height: 13,
      borderRadius: BorderRadius.circular(2),
    );
    return PaywallCard(
      padding: const EdgeInsets.all(9),
      child: SizedBox(
        width: 180,
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child:
                  // Somebody's game without a board at hand shows no other
                  // game's position under its names.
                  fen == null && game != null
                      ? const PaywallBoard(_start, null, 180)
                      : PaywallBoard(
                        fen ?? kPaywallMoment.fen,
                        fen == null ? kPaywallMoment.move : game!.move,
                        180,
                      ),
            ),
            if (game != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 18,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      spacing: 6,
                      children: [
                        flag(game.white.metadata['countryCode']?.toString()),
                        Text(game.names, style: _text.copyWith(fontSize: 13.5)),
                        flag(game.black.metadata['countryCode']?.toString()),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// A board with [other] next to it.
class _Beside extends StatelessWidget {
  const _Beside(this.other);

  final Widget other;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 14,
    children: [
      PaywallCard(
        padding: const EdgeInsets.all(9),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: PaywallBoard(kPaywallMoment.fen, kPaywallMoment.move, 172),
        ),
      ),
      other,
    ],
  );
}

/// A video as it stands beside a board.
class _Tile extends StatelessWidget {
  const _Tile({required this.name, this.mark, this.live = false});

  final String name;
  final IconData? mark;
  final bool live;

  @override
  Widget build(BuildContext context) => PaywallCard(
    child: SizedBox(
      width: 190,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 126,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2B6F8C), Color(0xFF123344)],
              ),
            ),
            child: Stack(
              children: [
                const Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xAA000000),
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (live)
                  Positioned(
                    left: 9,
                    top: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5372C),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'LIVE',
                        style: _text.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
            child: Row(
              spacing: 7,
              children: [
                if (mark != null) Icon(mark, size: 18, color: _heart),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text.copyWith(fontSize: 14.5),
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

class _Book extends StatelessWidget {
  const _Book(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Container(
    width: 168,
    height: 218,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [
          Color(0xFF0B4F68),
          Color(0xFF0B4F68),
          Color(0xFF0E6D8D),
          Color(0xFF0E6D8D),
        ],
        stops: [0, .09, .09, 1],
      ),
      borderRadius: const BorderRadius.horizontal(
        left: Radius.circular(5),
        right: Radius.circular(11),
      ),
      boxShadow: const [
        BoxShadow(color: Color(0xFFE7EDF0), offset: Offset(6, 6)),
        BoxShadow(
          color: Color(0x99000000),
          blurRadius: 30,
          offset: Offset(0, 16),
        ),
      ],
    ),
    padding: const EdgeInsets.fromLTRB(30, 16, 15, 16),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Center(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'InstrumentSerif',
                color: Colors.white,
                fontSize: 23,
                height: 1.08,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: PaywallBoard(kPaywallMoment.fen, kPaywallMoment.move, 120),
        ),
      ],
    ),
  );
}

/// The Najdorf Sicilian, move by move.
const List<PaywallMoment> _najdorf = [
  (
    fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
    move: 'e2e4',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
    move: 'c7c5',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2',
    move: 'g1f3',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp2pppp/3p4/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3',
    move: 'd7d6',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp2pppp/3p4/2p5/3PP3/5N2/PPP2PPP/RNBQKB1R b KQkq - 0 3',
    move: 'd2d4',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp2pppp/3p4/8/3pP3/5N2/PPP2PPP/RNBQKB1R w KQkq - 0 4',
    move: 'c5d4',
    cp: 0,
  ),
  (
    fen: 'rnbqkbnr/pp2pppp/3p4/8/3NP3/8/PPP2PPP/RNBQKB1R b KQkq - 0 4',
    move: 'f3d4',
    cp: 0,
  ),
  (
    fen: 'rnbqkb1r/pp2pppp/3p1n2/8/3NP3/8/PPP2PPP/RNBQKB1R w KQkq - 1 5',
    move: 'g8f6',
    cp: 0,
  ),
  (
    fen: 'rnbqkb1r/pp2pppp/3p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R b KQkq - 2 5',
    move: 'b1c3',
    cp: 0,
  ),
  (
    fen: 'rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq - 0 6',
    move: 'a7a6',
    cp: 0,
  ),
];

/// Plays [moves] once and rests on the last position, which is there from the
/// start for a reader who wants less motion.
class _Moves extends StatefulWidget {
  const _Moves(this.moves, this.every);

  final List<PaywallMoment> moves;

  /// Milliseconds a move.
  final int every;

  @override
  State<_Moves> createState() => _MovesState();
}

class _MovesState extends State<_Moves> {
  int _at = 0;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final last = widget.moves.length - 1;
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _at = last;
    } else {
      _timer ??= Timer.periodic(Duration(milliseconds: widget.every), (timer) {
        setState(() => _at = math.min(_at + 1, last));
        if (_at == last) timer.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.moves[_at];
    return PaywallCard(
      padding: const EdgeInsets.all(9),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: PaywallBoard(at.fen, at.move, 200),
      ),
    );
  }
}

/// The report of the game in the site's own screenshots.
class _Report extends StatelessWidget {
  const _Report();

  @override
  Widget build(BuildContext context) {
    Widget accuracy(String name, String value) => Text.rich(
      TextSpan(
        text: '$name  ',
        style: _text.copyWith(color: PremiumTone.scene.quiet),
        children: [
          TextSpan(
            text: value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return PaywallCard(
      padding: const EdgeInsets.fromLTRB(17, 14, 17, 17),
      child: SizedBox(
        width: 356,
        child: Column(
          spacing: 12,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [accuracy('Caruana', '93.8%'), accuracy('So', '98.2%')],
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CustomPaint(
                size: const Size(356, 118),
                painter: PremiumReportGraph(
                  line: PremiumTone.scene.accent,
                  plot: const Color(0x14FFFFFF),
                  moments: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How Toby lists the moves people would choose. An example, so it names no
/// percentages.
class _TobyMoves extends StatelessWidget {
  const _TobyMoves();

  @override
  Widget build(BuildContext context) => PaywallCard(
    padding: const EdgeInsets.fromLTRB(15, 13, 15, 16),
    child: SizedBox(
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, (move, share))
              in const [('Bd3', .82), ('Be3', .44), ('Qxd4', .2)].indexed) ...[
            if (i > 0) const SizedBox(height: 13),
            Text(move, style: _text),
            const SizedBox(height: 5),
            Container(
              height: 7,
              width: 130,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: PremiumTone.scene.track,
                borderRadius: BorderRadius.circular(4),
              ),
              child: FractionallySizedBox(
                widthFactor: share,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: PremiumTone.scene.accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Chat extends StatelessWidget {
  const _Chat();

  @override
  Widget build(BuildContext context) {
    Widget says(String text, {required bool me}) => Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 326),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: me ? PremiumTone.scene.accent : _card,
          boxShadow: _shadow,
          borderRadius: BorderRadius.circular(18).copyWith(
            bottomRight: me ? const Radius.circular(4) : null,
            bottomLeft: me ? null : const Radius.circular(4),
          ),
        ),
        child: Text(
          text,
          style: _text.copyWith(
            color: me ? PremiumTone.scene.onAccent : Colors.white,
            fontWeight: me ? FontWeight.w600 : FontWeight.w400,
            height: 1.42,
          ),
        ),
      ),
    );
    return SizedBox(
      width: 374,
      child: Column(
        spacing: 11,
        children: [
          says('Why did White play Rxc6 here?', me: true),
          says(
            'The knight on c6 holds e5 and d4 together. '
            'Once it is gone, the pawn on e5 falls.',
            me: false,
          ),
        ],
      ),
    );
  }
}
