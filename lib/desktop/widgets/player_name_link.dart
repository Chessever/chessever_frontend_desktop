import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/theme/app_theme.dart';

/// A player's name in a table or list: underlined under the mouse, and its
/// own click inside a row that opens something else.
class PlayerNameLink extends StatefulWidget {
  const PlayerNameLink({
    super.key,
    required this.playerName,
    required this.onTap,
    this.semanticLabel,
    this.maxLines = 1,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w500,
  });

  final String playerName;
  final VoidCallback onTap;

  /// Screen-reader text; defaults to opening [playerName]'s score card.
  final String? semanticLabel;
  final int maxLines;
  final double fontSize;
  final FontWeight fontWeight;

  @override
  State<PlayerNameLink> createState() => _PlayerNameLinkState();
}

class _PlayerNameLinkState extends State<PlayerNameLink> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused || _pressed;
    final color =
        _pressed
            ? context.chessColors.accent.withValues(alpha: 0.82)
            : context.chessColors.foreground;

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? 'Open ${widget.playerName} score card',
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ClickCursor(
          child: MouseRegion(
            onEnter: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onHover: (_) {
              if (!scrollHoverSuppressed && !_hovered) {
                setState(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered || _pressed) {
                setState(() {
                  _hovered = false;
                  _pressed = false;
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              child: Text(
                widget.playerName,
                maxLines: widget.maxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: widget.fontSize,
                  fontWeight: widget.fontWeight,
                  decoration:
                      active ? TextDecoration.underline : TextDecoration.none,
                  decorationColor: context.chessColors.accent,
                  decorationThickness: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
