import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_feedback_dialog.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

const _narrowGuideWidth = 520.0;

class DesktopWhatsNewHomePane extends StatelessWidget {
  const DesktopWhatsNewHomePane({
    super.key,
    required this.feedbackScreenshotKey,
  });

  final GlobalKey feedbackScreenshotKey;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < _narrowGuideWidth;
    return Container(
      color: context.chessColors.background,
      alignment: Alignment.center,
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: narrow ? 16 : 40,
            vertical: 32,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kIsWeb
                      ? 'Welcome to ChessEver on the web'
                      // Apple rejects "for Mac" beside the app name
                      // (App Review guideline 5.2.5), and a store offers
                      // finished apps, not a beta.
                      : isMacAppStore || isMicrosoftStore
                      ? 'Welcome to ChessEver'
                      : 'Welcome to ChessEver Desktop Beta',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 12),
                _FeedbackIntro(feedbackScreenshotKey: feedbackScreenshotKey),
                const SizedBox(height: 28),
                Text(
                  'Quick start and shortcuts',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                const _PowerTipsList(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedbackIntro extends StatelessWidget {
  const _FeedbackIntro({required this.feedbackScreenshotKey});

  final GlobalKey feedbackScreenshotKey;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      color: context.chessColors.secondary,
      fontSize: 14,
      height: 1.55,
    );
    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          TextSpan(
            text:
                kIsWeb
                    ? 'ChessEver on the web is new, and we are improving it quickly. If something feels confusing, slow, missing, or not useful enough, please send us '
                    : isMacAppStore || isMicrosoftStore
                    ? 'Follow live tournaments, analyze games, and organize your chess library. If you need help or have a suggestion, please send us '
                    : 'ChessEver Desktop is still in beta, and we are improving it quickly. If something feels confusing, slow, missing, or not useful enough, please send us ',
          ),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: CursorAware(
              mode: CursorMode.hover,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap:
                    () => DesktopFeedbackDialog.show(
                      context,
                      screenshotKey: feedbackScreenshotKey,
                    ),
                child: Text(
                  'feedback',
                  style: TextStyle(
                    color: context.chessColors.accent,
                    fontSize: 14,
                    height: 1.55,
                    fontWeight: FontWeight.w800,
                    decoration: TextDecoration.underline,
                    decorationColor: context.chessColors.accent,
                  ),
                ),
              ),
            ),
          ),
          const TextSpan(text: '.'),
        ],
      ),
    );
  }
}

class _PowerTipsList extends StatelessWidget {
  const _PowerTipsList();

  static const _tips = [
    _PowerTipData(
      shortcut: 'Home and Events',
      text:
          'Click or tap an event or game once to open it. You can also open a game with one click from the board’s game list.',
    ),
    _PowerTipData(
      shortcut: 'Follow a tournament',
      text:
          'Browse Major Events or choose All Events to include the FIDE calendar. Open a tournament and choose Games, Standings, or Schedule when available. Game cards show each player’s clock when a time is available.',
    ),
    _PowerTipData(
      shortcut: 'Phone browsers',
      text:
          'Use Today to browse live events. Swipe between event sections and tap the event’s back arrow to return to where you opened it. In Standings, choose Detailed table from the event menu to see round results and tiebreaks.',
    ),
    _PowerTipData(
      shortcut: 'Phone game views',
      text:
          'Use Game view in the Home menu or the board button on an event’s Games tab to switch between a two-column grid, single boards, and compact pairings.',
    ),
    _PowerTipData(
      shortcut: 'Open tabs',
      text:
          'Find an open workspace by its page or event name in the tab strip, or under Open tabs in the phone menu. Browser tab titles can also show the event section, such as Games or Schedule.',
    ),
    _PowerTipData(
      shortcut: 'Watch and creators',
      text:
          'Use More → Watch to filter broadcasts by language and expand a card for viewing links. In More → Chess Creators, filter the rankings and expand a creator to see their accounts.',
    ),
    _PowerTipData(
      shortcut: 'Guides and archives',
      text:
          'Open Settings → Important links for Learn guides and the Chess.com Events results and prize archive.',
    ),
    _PowerTipData(
      shortcut: 'Right-drag',
      text:
          'Draw an arrow. Hold Ctrl or Shift for red, Alt or Cmd for blue, or combine them for yellow. Board actions are in ⋯.',
    ),
    _PowerTipData(
      shortcut: 'Drag tab',
      text:
          'Drag a game tab out to use it in a separate window, especially useful with two screens.',
    ),
    _PowerTipData(
      shortcut: 'Ctrl/Cmd + click',
      text: 'Open a game or tab separately, where supported.',
    ),
    _PowerTipData(
      shortcut: 'Ctrl/Cmd + Shift + F',
      text: 'Search for games, players, or events from any workspace.',
    ),
    _PowerTipData(
      shortcut: 'Ctrl/Cmd + F',
      text: 'Search within the current view where available.',
    ),
    _PowerTipData(shortcut: 'O', text: 'Open Explorer from the board.'),
    _PowerTipData(
      shortcut: '↑ / ↓',
      text: 'After clicking a game in Explorer, move between games.',
    ),
    _PowerTipData(shortcut: '← / →', text: 'Move through the current game.'),
    _PowerTipData(
      shortcut: 'Enter',
      text: 'Insert/open the selected Explorer game.',
    ),
    _PowerTipData(
      shortcut: 'Shift + ↑ / ↓',
      text: 'Move between Notation, Tree, and Games.',
    ),
    _PowerTipData(
      shortcut: 'Ctrl/Cmd + ↑ / ↓',
      text: 'Go to the previous/next game.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // A browser tab cannot be dragged out into its own window.
    final tips = [
      for (final tip in _tips)
        if ((!kIsWeb || tip.shortcut != 'Drag tab') &&
            // The store edition explains only itself, not the browser.
            (kIsWeb ||
                !isMacAppStore ||
                !(tip.shortcut.startsWith('Phone ') ||
                    tip.shortcut == 'Open tabs')))
          tip,
    ];
    return Column(
      children: [
        for (var i = 0; i < tips.length; i++) ...[
          _PowerTip(tip: tips[i]),
          if (i != tips.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _PowerTip extends StatelessWidget {
  const _PowerTip({required this.tip});

  final _PowerTipData tip;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < _narrowGuideWidth;
    final description = Text(
      tip.text,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 13,
        height: 1.45,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Flex(
        direction: narrow ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ShortcutPill(shortcut: tip.shortcut),
          const SizedBox(width: 12, height: 6),
          if (narrow) description else Expanded(child: description),
        ],
      ),
    );
  }
}

class _ShortcutPill extends StatelessWidget {
  const _ShortcutPill({required this.shortcut});

  final String shortcut;

  @override
  Widget build(BuildContext context) {
    // One fixed width, so every tip's text starts on the same line no matter
    // how long its shortcut is.
    return Container(
      width: 144,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Text(
        shortcut,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.muted,
          fontSize: 11,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _PowerTipData {
  const _PowerTipData({required this.shortcut, required this.text});

  final String shortcut;
  final String text;
}
