import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'position_search_data.dart';
import 'position_search_location.dart';

const _example =
    '3r2k1/pb3ppp/1p2p1n1/1Pp1P1q1/8/P1Q1PPP1/1B1RB2P/6K1 w - - 0 1';
TextStyle _heading(BuildContext context) => TextStyle(
  fontSize: 18,
  fontWeight: FontWeight.w700,
  color: context.chessColors.foreground,
);
TextStyle _hint(BuildContext context) =>
    TextStyle(fontSize: 13, height: 1.4, color: context.chessColors.secondary);

/// Each search URL has its own state. A late response from an earlier
/// position cannot replace the current board or its matches.
class PositionSearchView extends ConsumerStatefulWidget {
  const PositionSearchView({super.key, required this.location});
  final Uri location;

  @override
  ConsumerState<PositionSearchView> createState() => _PositionSearchViewState();
}

class _PositionSearchViewState extends ConsumerState<PositionSearchView> {
  late final _input = TextEditingController(
    text: widget.location.queryParameters['fen'],
  );
  late final _fen = normalizeSearchFen(_input.text);
  String? get _referral => widget.location.queryParameters['referral'];
  final _games = <String, PositionMatch>{};
  int _page = 0;
  String? _failure;
  bool _busy = false, _more = false, _editing = false, _invalid = false;

  @override
  void initState() {
    super.initState();
    _invalid = _fen == null && _input.text.isNotEmpty;
    if (_fen != null) unawaited(_load());
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy || _fen == null) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final result = await fetchPositionMatches(
        ref.read(positionSearchClientProvider),
        _fen,
        _page,
      );
      if (!mounted) return;
      setState(() {
        for (final game in result.games) {
          _games.putIfAbsent(game.id, () => game);
        }
        _more = result.hasMore;
        _page++;
        _busy = false;
      });
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _failure =
              error is TimeoutException
                  ? 'Position search timed out.'
                  : _page == 0
                  ? 'Could not load matching games.'
                  : 'Could not load more games.';
          _busy = false;
        });
      }
    }
  }

  void _search(String raw) {
    final fen = normalizeSearchFen(raw);
    if (fen == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    if (fen == _fen) {
      setState(() {
        _invalid = false;
        _editing = false;
        _input.text = fen;
      });
      if (_failure != null) unawaited(_load());
      return;
    }
    unawaited(
      openDesktopWebLocation(
        positionSearchUri(fen, referral: _referral),
        ProviderScope.containerOf(context, listen: false),
      ),
    );
  }

  void _open(String path) {
    final url = positionSearchDestination(path, _fen!, referral: _referral);
    unawaited(
      openDesktopAttachment(
        url,
        ProviderScope.containerOf(context, listen: false),
        // Back followed by tapping the same row is a deliberate revisit.
        browserNavigation: true,
        // A partner's link names a position, not one game. The game picked
        // here opens like a direct link to it, as on the old website.
        directEntry: url.queryParameters.containsKey('af_sub1'),
      ),
    );
  }

  Future<void> _copy() async {
    final link = Uri.https(
      'chessever.com',
    ).resolveUri(positionSearchUri(_fen!, referral: _referral));
    try {
      await Clipboard.setData(ClipboardData(text: link.toString()));
      if (mounted) showDesktopToast(context, 'Position search link copied.');
    } on Exception {
      if (mounted) {
        showDesktopToast(context, 'Could not copy the link.', error: true);
      }
    }
  }

  Widget _action(
    String label,
    VoidCallback onPress, {
    IconData? icon,
    bool primary = false,
  }) {
    final color =
        primary ? context.chessColors.accent : context.chessColors.foreground;
    return DesktopRankingsButton(
      onPress: onPress,
      outlined: true,
      selected: primary,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Position FEN',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: context.chessColors.foreground,
        ),
      ),
      const SizedBox(height: 8),
      FTextField(
        controller: _input,
        hint: 'Paste a FEN from your board',
        minLines: 2,
        maxLines: 4,
        autocorrect: false,
        onChange: (_) {
          if (_invalid) setState(() => _invalid = false);
        },
        onSubmit: _search,
      ),
      if (_invalid) ...[
        const SizedBox(height: 8),
        Text(
          'Enter a valid FEN with the side to move.',
          style: TextStyle(
            color:
                context.chessColors.isLight
                    ? context.chessColors.error
                    : const Color(0xffff8e8e),
            fontSize: 13,
          ),
        ),
      ],
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _action(
            'Search games',
            () => _search(_input.text),
            primary: true,
            icon: FIcons.search,
          ),
          if (_fen == null)
            _action('Try example', () => _search(_example))
          else if (_editing)
            _action(
              'Cancel',
              () => setState(() {
                _input.text = _fen;
                _editing = false;
                _invalid = false;
              }),
            ),
        ],
      ),
    ],
  );

  Widget _position(double size, bool wide) {
    final fen = _fen;
    final white = fen?.split(' ')[1] == 'w';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fen == null) ...[
          Text('Find games from a position', style: _heading(context)),
          const SizedBox(height: 6),
          Text(
            'Paste the position from a board or try the example.',
            style: _hint(context),
          ),
          const SizedBox(height: 18),
        ] else ...[
          Row(
            children: [
              Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: white ? kWhiteColor : kBackgroundColor,
                  border: Border.all(color: context.chessColors.secondary),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  white ? 'White to move' : 'Black to move',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              if (!wide && !_editing)
                _action('Edit FEN', () => setState(() => _editing = true)),
              const SizedBox(width: 6),
              DesktopTappable(
                onPress: _copy,
                semanticsLabel: 'Copy position search link',
                borderRadius: BorderRadius.circular(8),
                hoverColor: context.chessColors.hover,
                child: SizedBox.square(
                  dimension: 42,
                  child: Icon(
                    FIcons.link,
                    size: 19,
                    color: context.chessColors.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (fen == null || (!wide && _editing)) ...[
          _form(),
          const SizedBox(height: 16),
        ],
        if (fen != null) ...[
          Center(
            child: Semantics(
              image: true,
              label: 'Chess position $fen',
              child: RepertoireBoard(fen: fen, size: size),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: size,
              child: _action(
                'Open in analysis',
                () => _open('/analysis'),
                icon: FIcons.arrowUpRight,
                primary: true,
              ),
            ),
          ),
          if (wide) ...[const SizedBox(height: 22), _form()],
        ],
      ],
    );
  }

  Widget _tail() {
    if (_busy) {
      return Center(child: Text('Finding games…', style: _hint(context)));
    }
    if (_failure case final failure?) {
      return Column(
        children: [
          Text(failure, style: _hint(context)),
          const SizedBox(height: 10),
          _action('Retry', _load, icon: FIcons.refreshCw),
        ],
      );
    }
    if (_more) return Center(child: _action('Load more games', _load));
    if (_games.isEmpty) {
      return Text(
        'No matching games found. Try a different position.',
        textAlign: TextAlign.center,
        style: _hint(context),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _results({Widget? top}) {
    final games = _games.values.toList(growable: false);
    final inset = top == null ? 0.0 : 14.0;
    return ListView.builder(
      key: PageStorageKey(widget.location.toString()),
      primary: false,
      padding: EdgeInsets.fromLTRB(inset, top == null ? 0 : 10, inset, 92),
      itemCount: games.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (top != null) ...[top, const SizedBox(height: 20)],
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text('Matching games', style: _heading(context)),
                  if (games.isNotEmpty)
                    Text(
                      '${games.length}${_more ? '+' : ''} · Newest first',
                      style: _hint(context),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          );
        }
        if (index > games.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _tail(),
          );
        }
        final game = games[index - 1];
        return _MatchRow(game: game, onOpen: () => _open('/games/${game.id}'));
      },
    );
  }

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 800;
        final positionOnly = _fen == null;
        if (positionOnly) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: ListView(
                primary: false,
                padding: const EdgeInsets.all(20),
                children: [_position(0, false)],
              ),
            ),
          );
        }
        if (!wide) {
          final size = math.min(
            box.maxWidth - 28,
            (box.maxHeight * .47).clamp(210.0, 340.0),
          );
          return _results(top: _position(math.max(0.0, size), false));
        }
        final size = math.min(380.0, box.maxWidth * .365);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: size,
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [_position(size, true)],
                    ),
                  ),
                  const SizedBox(width: 32),
                  Expanded(child: _results()),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.game, required this.onOpen});
  final PositionMatch game;
  final VoidCallback onOpen;

  Widget _player(BuildContext context, PositionPlayer player, bool white) =>
      Expanded(
        child: Column(
          crossAxisAlignment:
              white ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            DesktopCompactPlayerNameText(
              name: player.name,
              textAlign: white ? TextAlign.left : TextAlign.right,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
            if (player.detail.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                player.detail,
                style: _hint(context),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final score = game.result;
    final caption = [
      game.event,
      game.date,
    ].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(12),
        ),
        child: DesktopTappable(
          onPress: onOpen,
          semanticsLabel:
              'White ${game.white.name}, Black ${game.black.name}, $score, $caption',
          hoverColor: context.chessColors.hover,
          borderRadius: BorderRadius.circular(12),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Column(
                children: [
                  Row(
                    children: [
                      _player(context, game.white, true),
                      Container(
                        width: 55,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: context.chessColors.hover,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            score,
                            style: TextStyle(
                              color: context.chessColors.foreground,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      _player(context, game.black, false),
                    ],
                  ),
                  if (caption.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      caption,
                      style: _hint(context).copyWith(fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
