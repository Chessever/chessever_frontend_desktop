import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

/// Visual tone for Prepare workspace illustrated surfaces, matching the
/// Library Home pinned-card palette (cyan for analysis/databases, violet for
/// game collections/folders).
enum PrepareHeroTone { cyan, violet }

/// Highlight item shown beneath the empty-state hero card to explain what
/// unlocks once a player's games are downloaded locally.
class PrepareHeroHighlight {
  const PrepareHeroHighlight({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;
}

/// Subtle rotated chessboard grid matching Library Home's pinned cards.
class PrepareChecksPainter extends CustomPainter {
  const PrepareChecksPainter(this.ink, {this.maxOpacity = 0.15});

  final Color ink;
  final double maxOpacity;
  static final Path _squares = _buildGrid();

  static Path _buildGrid() {
    final path = Path();
    for (int y = -5; y < 5; y++) {
      for (int x = -7; x < 7; x++) {
        if ((x + y).isEven) {
          path.addRect(Rect.fromLTWH(x * 21, y * 21, 21, 21));
        }
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.31);
    final paint =
        Paint()
          ..shader = LinearGradient(
            colors: [
              ink.withValues(alpha: 0),
              ink.withValues(alpha: maxOpacity),
            ],
          ).createShader(
            Rect.fromCenter(
              center: Offset.zero,
              width: size.width,
              height: size.height,
            ),
          );
    canvas.drawPath(_squares, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(PrepareChecksPainter oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.maxOpacity != maxOpacity;
}

/// Illustrated empty-state hero for Prepare workspace tabs (Overview, Games),
/// sharing the Library Home visual vocabulary so empty states feel intentional
/// rather than a stretched blank void.
class PrepareEmptyHeroCard extends StatelessWidget {
  const PrepareEmptyHeroCard({
    super.key,
    required this.tone,
    required this.eyebrowIcon,
    required this.eyebrowLabel,
    required this.title,
    required this.subtitle,
    this.primaryActionLabel,
    this.primaryActionIcon,
    this.onPrimaryAction,
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
    this.highlights = const <PrepareHeroHighlight>[],
  });

  final PrepareHeroTone tone;
  final IconData eyebrowIcon;
  final String eyebrowLabel;
  final String title;
  final String subtitle;
  final String? primaryActionLabel;
  final IconData? primaryActionIcon;
  final VoidCallback? onPrimaryAction;
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;
  final List<PrepareHeroHighlight> highlights;

  @override
  Widget build(BuildContext context) {
    final dark = context.theme.colors.brightness == Brightness.dark;
    final (start, end, accent) = switch ((tone, dark)) {
      (PrepareHeroTone.violet, true) => (
        const Color(0xff292640),
        const Color(0xff403565),
        const Color(0xffc1b4ff),
      ),
      (PrepareHeroTone.violet, false) => (
        const Color(0xfff0effc),
        const Color(0xffd6d0f6),
        const Color(0xff56469f),
      ),
      (PrepareHeroTone.cyan, true) => (
        const Color(0xff143039),
        const Color(0xff16454c),
        const Color(0xff70e7e5),
      ),
      (PrepareHeroTone.cyan, false) => (
        const Color(0xffe5f7f7),
        const Color(0xffbceae9),
        const Color(0xff016775),
      ),
    };
    final ink =
        dark ? context.chessColors.foreground : context.chessColors.panel;
    final secondary = Color.lerp(ink, accent, 0.36)!.withValues(alpha: 0.86);
    const radius = BorderRadius.all(Radius.circular(12));

    return LayoutBuilder(
      builder: (context, viewport) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (viewport.maxHeight - 48).clamp(0.0, double.infinity),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, cardConstraints) {
                        final compact = cardConstraints.maxWidth < 460;
                        final artWidth =
                            compact
                                ? 0.0
                                : (cardConstraints.maxWidth * 0.38).clamp(
                                  150.0,
                                  230.0,
                                );
                        return Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [start, end],
                            ),
                          ),
                          foregroundDecoration: BoxDecoration(
                            borderRadius: radius,
                            border: Border.all(
                              color: accent.withValues(alpha: 0.30),
                            ),
                          ),
                          child: Stack(
                            children: [
                              if (!compact)
                                PositionedDirectional(
                                  end: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: artWidth,
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: PrepareChecksPainter(accent),
                                      child: Align(
                                        alignment: Alignment.bottomRight,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 16,
                                          ),
                                          child: SvgPicture.string(
                                            tone == PrepareHeroTone.violet
                                                ? _rookArt
                                                : _knightArt,
                                            width: artWidth,
                                            alignment: Alignment.bottomRight,
                                            excludeFromSemantics: true,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: EdgeInsetsDirectional.fromSTEB(
                                  24,
                                  22,
                                  compact ? 24 : artWidth * 0.72,
                                  22,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.28),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            eyebrowIcon,
                                            size: 13,
                                            color: accent,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            eyebrowLabel,
                                            style: TextStyle(
                                              color: accent,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.7,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      title,
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.35,
                                        height: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      subtitle,
                                      style: TextStyle(
                                        color: secondary,
                                        fontSize: 13,
                                        height: 1.45,
                                      ),
                                    ),
                                    if (primaryActionLabel != null ||
                                        secondaryActionLabel != null) ...[
                                      const SizedBox(height: 18),
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 8,
                                        children: [
                                          if (primaryActionLabel != null)
                                            DesktopDialogButton(
                                              label: primaryActionLabel!,
                                              icon: primaryActionIcon,
                                              tone:
                                                  DesktopDialogButtonTone
                                                      .primary,
                                              onPress: onPrimaryAction,
                                            ),
                                          if (secondaryActionLabel != null)
                                            DesktopDialogButton(
                                              label: secondaryActionLabel!,
                                              icon: secondaryActionIcon,
                                              tone:
                                                  DesktopDialogButtonTone
                                                      .secondary,
                                              onPress: onSecondaryAction,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (highlights.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, rowConstraints) {
                          final stacked = rowConstraints.maxWidth < 480;
                          if (stacked) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (int i = 0; i < highlights.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 8),
                                  _HighlightTile(
                                    item: highlights[i],
                                    accent: accent,
                                  ),
                                ],
                              ],
                            );
                          }
                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (int i = 0; i < highlights.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 10),
                                  Expanded(
                                    child: _HighlightTile(
                                      item: highlights[i],
                                      accent: accent,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HighlightTile extends StatelessWidget {
  const _HighlightTile({required this.item, required this.accent});

  final PrepareHeroHighlight item;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.hover.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.07),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(item.icon, size: 15, color: accent),
            ),
            const SizedBox(height: 10),
            Text(
              item.title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.subtitle,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Static SVG artwork matching LibraryPinnedCard so flutter_svg caches once.
const _knightArt = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 210 106">
  <defs>
    <linearGradient id="face" x1="10%" x2="90%" y1="0%" y2="100%">
      <stop stop-color="#e0fffb"/><stop offset=".46" stop-color="#7be5df"/><stop offset="1" stop-color="#37bdbb"/>
    </linearGradient>
    <linearGradient id="rim">
      <stop stop-color="#37bdbb"/><stop offset=".6" stop-color="#197f87"/><stop offset="1" stop-color="#0d5969"/>
    </linearGradient>
  </defs>
  <g transform="translate(93 3) rotate(-6 42 58)">
    <path d="M13 101c0-17 21-25 25-43l-19 9-8 6c-5 1-10-8-9-13l5-9 14-23 4-3-2-17 14 9 9-7 2 10c25 6 37 29 34 81Z" fill="url(#rim)"/>
    <path d="M45 20q31 22 27 78H13C11 81 40 70 39 49L22 59 10 69Q5 69 2 60l19-32 5-3-3-17 14 9 8-7Z" fill="url(#face)"/>
    <path d="m38 17 7-7-2 10 8 5-13-3zm-8 7-7-16 14 9zm-8 35 13-18 7-1-3 9zM8 56l5 7-4 5-6-7Z" fill="#37bdbb"/>
    <path d="M26 32l10-3-6 6-5 1zm-18 24 5-2-4 5Z" fill="#0d5969"/>
    <path d="M39 49Q44 69 13 94 52 80 41 45Z" fill="#37bdbb"/>
    <path d="M45 21Q68 35 72 82L63 63Q61 37 45 21ZM17 97q39-18 34-47 16 24-5 47Z" fill="#37bdbb"/>
    <path d="M46 97q20-21 7-51 19 22 18 51z" fill="#197f87"/>
    <path d="M53 22Q82 32 84 77 73 36 53 22Z" fill="#37bdbb"/>
    <path d="M3 59l19-31 5-3-3-14m15 38q5 13-13 29" fill="none" stroke="#e0fffb" stroke-width="1.35"/>
    <path d="M8 96h65l6 11H2Z" fill="#197f87"/>
    <path d="M8 96h58l5 11H3Z" fill="url(#face)"/>
    <path d="M8 96h58" stroke="#e0fffb" stroke-width="2"/>
  </g>
</svg>
''';

const _rookArt = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 210 106">
  <defs>
    <linearGradient id="face" x1="10%" x2="90%" y1="0%" y2="100%">
      <stop stop-color="#ece6ff"/><stop offset=".46" stop-color="#b7a6f8"/><stop offset="1" stop-color="#907bd7"/>
    </linearGradient>
    <linearGradient id="rim">
      <stop stop-color="#907bd7"/><stop offset=".6" stop-color="#604897"/><stop offset="1" stop-color="#443374"/>
    </linearGradient>
  </defs>
  <g transform="translate(95 2) rotate(10 34 54)">
    <path d="M63 99H5l10-11 4-42L9 36V12h14v10h10V12h14v24l-9 11 3 40 9 12z" fill="url(#rim)"/>
    <path d="M9 12h14v10h10V12h14v10h10V12h7v24H9Z" fill="url(#face)"/>
    <path d="M9 35h55l7-1v4L60 48H20Z" fill="#907bd7"/>
    <path d="M9 36h55l-9 9H18Z" fill="#b7a6f8"/>
    <path d="M20 47h33l3 40H16z" fill="url(#face)"/>
    <path d="m19 51 33 1-34 9z" fill="#907bd7"/>
    <path d="M16 46h41v4H16zM12 85h47v4H12z" fill="#b7a6f8"/>
    <path d="M12 88h47l9 13H3Z" fill="url(#face)"/>
    <path d="M12 15v17m23-17v8M21 54l-2 28M9 36h55" fill="none" stroke="#ece6ff" stroke-width="1.5" opacity=".7"/>
    <path d="M51 51h9l3 33H53zM64 12h7v23l-7 1z" fill="#604897"/>
    <path d="M8 96h65l6 11H2Z" fill="#604897"/>
    <path d="M8 96h58l5 11H3Z" fill="url(#face)"/>
    <path d="M8 96h58" stroke="#ece6ff" stroke-width="2"/>
  </g>
</svg>
''';
