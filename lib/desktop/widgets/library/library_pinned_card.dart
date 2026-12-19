import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/pressable_scale.dart';
import 'package:chessever/theme/app_theme.dart';

/// A shortcut in the Library Home pin shelf. The parent owns the actual
/// database actions, including any drag targets and the right-click menu.
class LibraryPinnedCard extends StatefulWidget {
  const LibraryPinnedCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isFolder,
    required this.selected,
    required this.onOpen,
    this.onUnpin,
    this.onMore,
    required this.unpinTooltip,
    required this.moreTooltip,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool isFolder;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback? onUnpin;
  final VoidCallback? onMore;
  final String unpinTooltip;
  final String moreTooltip;

  @override
  State<LibraryPinnedCard> createState() => _LibraryPinnedCardState();
}

class _LibraryPinnedCardState extends State<LibraryPinnedCard>
    with DeferredPointerStateMixin<LibraryPinnedCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused;
    final hasActions = widget.onUnpin != null || widget.onMore != null;
    final more = widget.onMore;
    final shortcut = DesktopTooltip(
      message: widget.title,
      child: CallbackShortcuts(
        bindings: {
          if (more != null) ...{
            const SingleActivator(LogicalKeyboardKey.contextMenu): more,
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): more,
          },
        },
        child: FTappable.static(
          selected: widget.selected,
          onPress: widget.onOpen,
          onLongPress: more,
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          child: _Cover(card: widget, active: active),
        ),
      ),
    );

    // Keep the controls beside the primary tap target, so clicking Unpin
    // can never open the database. Keep them visible as Tab moves into them.
    return Focus(
      canRequestFocus: false,
      onFocusChange: (value) => setState(() => _focused = value),
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
          onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PressableScale(
                hoveredScale: 1.005,
                pressedScale: 0.99,
                child: shortcut,
              ),
              if (hasActions && active)
                PositionedDirectional(
                  end: 6,
                  top: 6,
                  child: Column(
                    spacing: 4,
                    children: [
                      if (widget.onMore != null)
                        DesktopDialogIconButton(
                          icon: FIcons.ellipsis,
                          tooltip: widget.moreTooltip,
                          tone: DesktopDialogButtonTone.secondary,
                          onPress: widget.onMore,
                        ),
                      if (widget.onUnpin != null)
                        DesktopDialogIconButton(
                          icon: FIcons.pinOff,
                          tooltip: widget.unpinTooltip,
                          tone: DesktopDialogButtonTone.secondary,
                          onPress: widget.onUnpin,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.card, required this.active});

  final LibraryPinnedCard card;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final folder = card.isFolder;
    final dark = context.theme.colors.brightness == Brightness.dark;
    final (start, end, accent) = switch ((folder, dark)) {
      (true, true) => (
        const Color(0xff292640),
        const Color(0xff403565),
        const Color(0xffc1b4ff),
      ),
      (true, false) => (
        const Color(0xfff0effc),
        const Color(0xffd6d0f6),
        const Color(0xff56469f),
      ),
      (false, true) => (
        const Color(0xff143039),
        const Color(0xff16454c),
        const Color(0xff70e7e5),
      ),
      (false, false) => (
        const Color(0xffe5f7f7),
        const Color(0xffbceae9),
        const Color(0xff016775),
      ),
    };
    final ink =
        dark ? context.chessColors.foreground : context.chessColors.panel;
    final secondary = Color.lerp(ink, accent, 0.44)!.withValues(alpha: .82);
    final radius = BorderRadius.circular(10);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 275;
        final artWidth = (constraints.maxWidth * .66).clamp(0.0, 190.0);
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
              color:
                  card.selected
                      ? context.chessColors.accent
                      : accent.withValues(alpha: active ? .88 : .22),
              width: card.selected ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              PositionedDirectional(
                end: 0,
                bottom: 0,
                width: artWidth,
                height: constraints.maxHeight,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Checks(accent),
                    child: SvgPicture.string(
                      folder ? _rook : _knight,
                      alignment: Alignment.bottomRight,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: narrow ? 13 : 18,
                  end: artWidth * .58,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: narrow ? 15 : 18,
                        letterSpacing: -.35,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(card.icon, size: 15, color: secondary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            card.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: secondary,
                              fontSize: 12,
                              height: 1.25,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Paint the whole pattern in one draw, fading it out toward the text.
class _Checks extends CustomPainter {
  const _Checks(this.ink);

  final Color ink;
  static final _squares = _grid();

  static Path _grid() {
    final path = Path();
    for (int y = -4; y < 4; y++) {
      for (int x = -6; x < 6; x++) {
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
    canvas.rotate(-.31);
    final paint =
        Paint()
          ..shader = LinearGradient(
            colors: [ink.withValues(alpha: 0), ink.withValues(alpha: .15)],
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
  bool shouldRepaint(_Checks oldDelegate) => oldDelegate.ink != ink;
}

// Both strings are static so flutter_svg's picture cache can share artwork
// across every instance of a given kind of pin.
const _knight = '''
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

const _rook = '''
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
