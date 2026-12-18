import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart' show FIcons;

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/panes/player_workspace_pane.dart'
    show PlayerSourceMark;
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart'
    show PlayerStatsSource;
import 'package:chessever/theme/app_theme.dart';

// Desaturate and dim inactive marks in one layer.
const _inactiveMark = ColorFilter.matrix([
  .2126, .7152, .0722, 0, 0, //
  .2126, .7152, .0722, 0, 0, //
  .2126, .7152, .0722, 0, 0, //
  0, 0, 0, .5, 0, //
]);

/// The host owns the active game pool across profile tabs. Paths distinguish
/// multiple accounts on the same platform, even after a sync reorders them.
class PhoneProfileSources extends StatefulWidget {
  const PhoneProfileSources({
    super.key,
    required this.sources,
    required this.selectedPath,
    required this.onSelect,
    required this.onManage,
    this.collapsed = false,
    this.showCount = true,
  });

  final List<PlayerStatsSource> sources;
  final String selectedPath;
  final ValueChanged<String> onSelect;
  final VoidCallback onManage;
  final bool collapsed;
  final bool showCount;

  @override
  State<PhoneProfileSources> createState() => _PhoneProfileSourcesState();
}

class _PhoneProfileSourcesState extends State<PhoneProfileSources> {
  final _scroll = ScrollController(keepScrollOffset: false);
  (String, double, double, double)? _visible;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // Reveal a new selection or a moved target, never undo a visitor's own
  // horizontal scroll just because the profile updated its game counts.
  void _reveal(
    String path,
    double center,
    double viewport,
    double extent,
    bool calm,
  ) {
    final target = (path, center, viewport, extent);
    if (_visible == target) return;
    final jump = _visible == null || calm;
    _visible = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _visible != target || !_scroll.hasClients) return;
      final offset = (center - viewport / 2).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (jump) {
        _scroll.jumpTo(offset);
      } else {
        _scroll.animateTo(
          offset,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sources = widget.sources;
    final index = sources.indexWhere((s) => s.path == widget.selectedPath);
    final active = index < 0 ? sources.firstOrNull : sources[index];
    final scaler = MediaQuery.textScalerOf(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final height = math.max(40.0, scaler.scale(14) * 1.25 + 12);
    final room = math.max(24.0, scaler.scale(12) * 1.3 + 4);
    final caption =
        active == null ? null : _caption(active, sources, widget.showCount);

    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.collapsed || caption == null ? 0.0 : 1.0),
      duration: calm ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: LayoutBuilder(
        builder: (context, box) {
          const all = TextStyle(
            fontFamily: 'Geist',
            fontSize: 14,
            fontWeight: FontWeight.w500,
          );
          const name = TextStyle(
            fontFamily: 'Geist',
            fontSize: 13,
            fontWeight: FontWeight.w500,
          );
          double measure(String text, TextStyle style) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            final width = painter.width.ceilToDouble();
            painter.dispose();
            return width;
          }

          final cap =
              math.max(88.0, box.maxWidth * .36) *
              math.min(1.5, scaler.scale(13) / 13);
          final totals = <PlayerWorkspaceSource, int>{};
          for (final s in sources) {
            totals.update(s.kind, (n) => n + 1, ifAbsent: () => 1);
          }
          final widths = [
            for (final s in sources)
              if (s.kind == PlayerWorkspaceSource.combined)
                24.0 + measure(kPlayerSourceAllLabel, all)
              else if (totals[s.kind]! > 1)
                50.0 + math.min(cap, measure(s.label, name))
              else
                44.0,
            46.0, // Add
          ];
          final natural = widths.reduce((a, b) => a + b);
          final spare = math.max(0.0, box.maxWidth - natural) / widths.length;
          final sizes = [for (final w in widths) w + spare];
          final selected = math.max(0, index);
          final start = sizes.take(selected).fold(0.0, (a, b) => a + b);
          final fits = natural <= box.maxWidth;
          if (fits || active == null) {
            _visible = null;
          } else {
            _reveal(
              active.path,
              start + sizes[selected] / 2,
              box.maxWidth,
              natural,
              calm,
            );
          }

          Widget segment(int i) {
            final source = i < sources.length ? sources[i] : null;
            final on = source != null && i == selected;
            final label = source?.description ?? 'Manage sources';
            final color =
                on
                    ? context.chessColors.foreground
                    : context.chessColors.secondary;
            final Widget face;
            if (source == null) {
              face = Icon(
                FIcons.plus,
                size: 22,
                color: context.chessColors.secondary,
              );
            } else if (source.kind == PlayerWorkspaceSource.combined) {
              face = Text(
                kPlayerSourceAllLabel,
                style: all.copyWith(color: color),
                maxLines: 1,
              );
            } else {
              final mark = PlayerSourceMark(source: source.kind, size: 20);
              face = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (on)
                    mark
                  else
                    ColorFiltered(colorFilter: _inactiveMark, child: mark),
                  if (totals[source.kind]! > 1) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        source.label,
                        style: name.copyWith(color: color),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              );
            }

            return SizedBox(
              key:
                  source == null
                      ? const ValueKey('profile-source-manage')
                      : ValueKey('player-source-${source.path}'),
              width: sizes[i],
              child: DesktopTooltip(
                message: label,
                child: Semantics(
                  selected: source == null ? null : on,
                  child: DesktopTappable(
                    semanticsLabel: label,
                    onPress:
                        source == null
                            ? widget.onManage
                            : () {
                              if (source.path != widget.selectedPath) {
                                widget.onSelect(source.path);
                              }
                            },
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Center(child: face),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final strip = SizedBox(
            width: math.max(natural, box.maxWidth),
            height: height,
            child: Stack(
              children: [
                if (active != null)
                  AnimatedPositionedDirectional(
                    start: start + 3,
                    top: 3,
                    bottom: 3,
                    width: sizes[selected] - 6,
                    duration:
                        calm
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: DecoratedBox(
                      key: ValueKey('source-seat'),
                      decoration: BoxDecoration(
                        color: context.chessColors.hover,
                        borderRadius: BorderRadius.all(Radius.circular(5)),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (var i = 0; i < sizes.length; i++) segment(i)],
                ),
              ],
            ),
          );
          return Container(
            key: const ValueKey('source-strip'),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: context.chessColors.popup,
              borderRadius: BorderRadius.circular(8),
            ),
            child:
                fits
                    ? strip
                    : SingleChildScrollView(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: strip,
                    ),
          );
        },
      ),
      builder:
          (context, t, strip) => SizedBox(
            height: height + t * room,
            child: Stack(
              children: [
                if (t > 0 && caption != null)
                  Positioned(
                    top: height - (1 - t) * room,
                    left: 12,
                    right: 12,
                    height: room,
                    child: Opacity(
                      opacity: t * t,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: caption.name,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (caption.detail.isNotEmpty)
                                TextSpan(text: ' · ${caption.detail}'),
                            ],
                          ),
                          key: const ValueKey('source-caption'),
                          style: TextStyle(
                            fontFamily: 'Geist',
                            fontSize: 12,
                            color: context.chessColors.secondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 0,
                  height: height,
                  child: strip!,
                ),
              ],
            ),
          ),
    );
  }
}

({String name, String detail}) _caption(
  PlayerStatsSource source,
  List<PlayerStatsSource> sources,
  bool showCount,
) {
  final (name, detail) = switch (source.kind) {
    PlayerWorkspaceSource.combined => (
      'All sources',
      {
        for (final s in sources)
          if (s.kind != PlayerWorkspaceSource.combined) s.kind.label,
      }.join(', '),
    ),
    PlayerWorkspaceSource.chessever => (
      sources.where((s) => s.kind == source.kind).length > 1
          ? source.description
          : 'ChessEver database',
      '',
    ),
    PlayerWorkspaceSource.manual => (source.label, 'PGN file'),
    _ => (source.label, source.kind.label),
  };
  return (
    name: name,
    detail: [
      if (detail.isNotEmpty) detail,
      if (showCount && source.gameCount > 0)
        playerSourceGameCountLabel(source.gameCount),
    ].join(' · '),
  );
}
