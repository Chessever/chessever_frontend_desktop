import 'package:chessever/desktop/performance/performance_picture.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/share/share_picture.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_hero_action_button.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:flutter/material.dart';

/// What the share pictures of a card need besides its story.
typedef PerformanceShare =
    ({
      String eventTitle,
      String initials,

      /// "Rapid"; null when the games are rated on several lists.
      String? ratingName,
      String? url,
      cg.ChessboardSettings board,
      Future<ImageProvider?> Function() photo,
    });

const _names = {
  PerformanceTab.stage: 'Stage',
  PerformanceTab.rating: 'Rating',
  PerformanceTab.place: 'Place',
  PerformanceTab.games: 'Games',
  PerformanceTab.performance: 'Performance',
};

/// The pictures a card has to offer: one for each question it answers.
List<PerformanceTab> performancePictures(
  PerformanceStory story,
  PerformanceGame? game,
) {
  final tabs = [
    for (final tab in story.tabs)
      if (switch (tab) {
        // Changes on two lists have no sum to print large.
        PerformanceTab.rating => story.ratingDiff != null,
        PerformanceTab.games => game?.score != null,
        _ => true,
      })
        tab,
  ];
  return tabs.isEmpty ? const [PerformanceTab.rating] : tabs;
}

/// The window behind Share: the pictures side by side, one of them picked.
Future<void> showPerformanceShareDialog(
  BuildContext context, {
  required PerformanceStory story,

  /// The game on the board: the one its picture shows.
  required PerformanceGame? game,
  required PerformanceShare share,
}) => showDesktopDialog<void>(
  context,
  builder:
      (dialog) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1104),
            child: _ShareWindow(
              page: context,
              story: story,
              game: game?.score == null ? story.shelf.firstOrNull : game,
              share: share,
            ),
          ),
        ),
      ),
);

class _ShareWindow extends StatefulWidget {
  const _ShareWindow({
    required this.page,
    required this.story,
    required this.game,
    required this.share,
  });

  /// The card under the window: pictures are drawn and toasts shown there.
  final BuildContext page;
  final PerformanceStory story;
  final PerformanceGame? game;
  final PerformanceShare share;

  @override
  State<_ShareWindow> createState() => _ShareWindowState();
}

class _ShareWindowState extends State<_ShareWindow> {
  late final List<PerformanceTab> _tabs = performancePictures(
    widget.story,
    widget.game,
  );
  late final Future<ImageProvider?> _loading = widget.share.photo();
  ImageProvider? _photo;
  int _picked = 0;

  @override
  void initState() {
    super.initState();
    _loading.then((photo) {
      if (mounted) setState(() => _photo = photo);
    });
  }

  Widget _picture(PerformanceTab tab, ImageProvider? photo) =>
      PerformancePicture(
        story: widget.story,
        tab: tab,
        game: tab == PerformanceTab.games ? widget.game : null,
        eventTitle: widget.share.eventTitle,
        photo: photo,
        initials: widget.share.initials,
        ratingName: widget.share.ratingName,
        board: widget.share.board,
      );

  Future<void> _export({required bool save}) async {
    final tab = _tabs[_picked];
    Navigator.of(context).pop();
    if (!widget.page.mounted) return;
    await exportSharePicture(
      widget.page,
      poster: () async => _picture(tab, await _loading),
      fileName:
          '${widget.story.fullName} ${widget.share.eventTitle} ${_names[tab]}',
      placement: WebPlacement.player,
      save: save,
    );
  }

  Future<void> _copyLink() async {
    Navigator.of(context).pop();
    if (widget.page.mounted) {
      await copyDesktopShareUrl(widget.page, widget.share.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 18.0;
              final perRow = ((box.maxWidth + gap) / (180 + gap)).floor().clamp(
                1,
                _tabs.length,
              );
              final wide = ((box.maxWidth - gap * (perRow - 1)) / perRow).clamp(
                120.0,
                250.0,
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Share',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: colors.foreground,
                          ),
                        ),
                      ),
                      DesktopDialogIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Close',
                        onPress: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final (index, tab) in _tabs.indexed)
                        _Choice(
                          label: _names[tab]!,
                          width: wide,
                          picked: index == _picked,
                          onPick: () => setState(() => _picked = index),
                          child: _picture(tab, _photo),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      if (widget.share.url != null)
                        DesktopDialogButton(
                          label: 'Copy link',
                          icon: Icons.link_rounded,
                          onPress: _copyLink,
                        ),
                      DesktopDialogButton(
                        label: 'Save picture',
                        icon: Icons.save_alt_rounded,
                        onPress: () => _export(save: true),
                      ),
                      DesktopHeroActionButton(
                        label: 'Copy picture',
                        icon: Icons.copy_rounded,
                        tone: DesktopHeroActionTone.primary,
                        onPress: () => _export(save: false),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.width,
    required this.picked,
    required this.onPick,
    required this.child,
  });

  final String label;
  final double width;
  final bool picked;
  final VoidCallback onPick;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Semantics(
      button: true,
      selected: picked,
      label: '$label picture',
      excludeSemantics: true,
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPick,
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      width: picked ? 2 : 1,
                      color: picked ? colors.accent : colors.divider,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: width,
                      height:
                          width *
                          PerformancePicture.height /
                          PerformancePicture.width,
                      child: FittedBox(child: child),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: picked ? colors.foreground : colors.metadata,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
