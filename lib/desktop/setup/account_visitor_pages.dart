import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/setup/visitor_page.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/paywall/paywall_scene.dart';

/// Inbox for a visitor: a few messages like the ones that arrive there.
class InboxVisitorPage extends ConsumerStatefulWidget {
  const InboxVisitorPage({super.key});

  @override
  ConsumerState<InboxVisitorPage> createState() => _InboxVisitorPageState();
}

class _InboxVisitorPageState extends ConsumerState<InboxVisitorPage>
    with VisitorSignIn {
  @override
  VisitorGateAction get gate => VisitorGateAction.viewInbox;

  @override
  Widget build(BuildContext context) => VisitorExamplePage(
    art: PaywallArt.dusk,
    example: (_) => const _Messages(),
    caption: 'Example message',
    words: const (
      'News from',
      'ChessEver.',
      'What’s new and tips for your chess. All it takes is a free account.',
    ),
    busy: signingIn,
    problem: signInProblem,
    onSignIn: signIn,
  );
}

/// Three messages in a pile. A press brings the next one to the front.
class _Messages extends StatefulWidget {
  const _Messages();

  @override
  State<_Messages> createState() => _MessagesState();
}

class _MessagesState extends State<_Messages> {
  static const _all = [
    (
      'New in ChessEver 24',
      'Light mode is here: switch between light and dark in Settings. Player '
          'search is much faster, and pieces are easier to grab and drag.',
      'Open Settings',
    ),
    (
      'Game reports arrive sooner',
      'The progress bar is clearer too, so you can see how far your report is.',
      'See my reports',
    ),
    (
      'Winter on the 3D board',
      'New winter themes for the 3D board. Find them in your board settings.',
      'Open board settings',
    ),
  ];

  int _front = 0;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 470),
    child: DesktopTappable(
      semanticsLabel: 'Next example message',
      onPress: () => setState(() => _front = (_front + 1) % _all.length),
      borderRadius: BorderRadius.circular(18),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: SizedBox(
          height: 256,
          child: Stack(
            children: [
              for (var back = _all.length - 1; back >= 0; back--)
                _placed((_front + back) % _all.length, back),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _placed(int i, int back) => Positioned.fill(
    key: ValueKey(i),
    top: 27,
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 260),
      opacity: const [1.0, .82, .55][back],
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        offset: Offset(0, const [.0, -.064, -.12][back]),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          scale: const [1.0, .94, .88][back],
          child: ExcludeSemantics(
            excluding: back > 0,
            child: _message(_all[i]),
          ),
        ),
      ),
    ),
  );

  Widget _message((String, String, String) message) {
    final (title, body, action) = message;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
      decoration: BoxDecoration(
        color: const Color(0xFFFBFCFD),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 34,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset(
                  'assets/pngs/new_app_logo.webp',
                  width: 26,
                  height: 26,
                  errorBuilder:
                      (_, _, _) => const SizedBox.square(dimension: 26),
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'ChessEver',
                  style: TextStyle(
                    color: Color(0xFF4B5B66),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              // Not read yet.
              const DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFF1A9FD0),
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(dimension: 9),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF14202A),
              fontSize: 19,
              height: 1.25,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Expanded(
            child: Text(
              body,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF3B4A54),
                fontSize: 14.5,
                height: 1.4,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1A24),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              action,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Profile for a visitor: a rating card like the one an account has.
class ProfileVisitorPage extends ConsumerStatefulWidget {
  const ProfileVisitorPage({super.key});

  @override
  ConsumerState<ProfileVisitorPage> createState() => _ProfileVisitorPageState();
}

class _ProfileVisitorPageState extends ConsumerState<ProfileVisitorPage>
    with VisitorSignIn {
  @override
  VisitorGateAction get gate => VisitorGateAction.openProfile;

  @override
  Widget build(BuildContext context) => VisitorExamplePage(
    art: PaywallArt.night,
    example: _Rating.new,
    caption: 'Example profile',
    words: const (
      'Your games,',
      'your rating.',
      'Every game you play on ChessEver, with a rating for each clock.',
    ),
    note: 'Your profile is free. Starting games is part of Premium.',
    busy: signingIn,
    problem: signInProblem,
    onSignIn: signIn,
  );
}

class _Rating extends StatefulWidget {
  const _Rating(this.height);

  /// The page's, which the curve follows.
  final double height;

  @override
  State<_Rating> createState() => _RatingState();
}

class _RatingState extends State<_Rating> {
  static const _clocks = [
    (
      name: 'Bullet',
      gain: 22,
      games: 64,
      curve: [1500, 1460, 1472, 1440, 1465, 1430, 1452, 1470, 1455, 1488],
      score: (48, 7, 45),
    ),
    (
      name: 'Blitz',
      gain: 58,
      games: 128,
      curve: [1500, 1532, 1518, 1561, 1549, 1590, 1577, 1608, 1596, 1642],
      score: (54, 9, 37),
    ),
    (
      name: 'Rapid',
      gain: 31,
      games: 52,
      curve: [1500, 1548, 1590, 1577, 1622, 1660, 1648, 1690, 1684, 1715],
      score: (58, 12, 30),
    ),
  ];

  static const _quiet = TextStyle(color: Color(0xFFB9C6CF), fontSize: 13);

  int _at = 1;

  @override
  Widget build(BuildContext context) {
    final clock = _clocks[_at];
    final (won, drawn, lost) = clock.score;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: PaywallCard(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(19),
                ),
                child: Row(
                  spacing: 4,
                  children: [
                    for (final (i, each) in _clocks.indexed)
                      Expanded(child: _tab(each.name, i)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${clock.curve.last}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 46,
                      height: 1.05,
                      letterSpacing: -.9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '+${clock.gain} this month',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF7FDC9B),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${clock.games} games',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _quiet,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: (widget.height * .13).clamp(60, 120),
                child: CustomPaint(painter: _Curve(clock.curve)),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    spacing: 3,
                    children: [
                      for (final (share, color) in [
                        (won, const Color(0xFF7FDC9B)),
                        (drawn, const Color(0xFF8B93A7)),
                        (lost, const Color(0xFFEB5757)),
                      ])
                        Expanded(
                          flex: share,
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text('Won $won%', style: _quiet),
                  Text('Drawn $drawn%', style: _quiet),
                  Text('Lost $lost%', style: _quiet),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(String name, int i) {
    final on = i == _at;
    return Semantics(
      selected: on,
      child: DesktopTappable(
        semanticsLabel: name,
        onPress: () => setState(() => _at = i),
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Colors.white : const Color(0x00FFFFFF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            name,
            style: TextStyle(
              color: on ? const Color(0xFF0B1A24) : const Color(0xFFC9D8E0),
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// A rating over time.
class _Curve extends CustomPainter {
  const _Curve(this.ratings);

  final List<int> ratings;

  @override
  void paint(Canvas canvas, Size size) {
    final low = ratings.reduce(math.min) - 12;
    final high = ratings.reduce(math.max) + 12;
    final line = Path();
    for (final (i, rating) in ratings.indexed) {
      final x = i / (ratings.length - 1) * size.width;
      final y = size.height * (1 - (rating - low) / (high - low));
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final area =
        Path.from(line)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
    canvas
      ..drawPath(
        area,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x612CC4F2), Color(0x002CC4F2)],
          ).createShader(Offset.zero & size),
      )
      ..drawPath(
        line,
        Paint()
          ..color = const Color(0xFF2CC4F2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_Curve old) => old.ratings != ratings;
}
