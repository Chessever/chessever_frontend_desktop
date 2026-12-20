/// The pieces of the collection buy dialog (CONTRACT §11.6): the cover
/// mark, the two plates (Buy in the accent, Get Premium beside it) and the
/// quiet links. Built on the desktop shell's own vocabulary (rounded
/// plates, the `kPrimaryColor` accent, the hover and press springs of the
/// sidebar items) so the dialog reads like the rest of the app on macOS,
/// Windows, Linux and app.chessever.com alike.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/theme/app_theme.dart';

/// The dialog's hero: the collection's own cover, a book's 2:3 jacket or an
/// event's 5:4 picture, rounded, with a thin edge so a dark cover keeps its
/// shape on the dark dialog. A collection without a cover shows its kind's
/// mark in the accent well the catalog uses.
class CollectionPurchaseCoverMark extends StatelessWidget {
  const CollectionPurchaseCoverMark({
    super.key,
    required this.coverUrl,
    required this.kind,
    this.height = 96,
  });

  final String? coverUrl;
  final CollectionKind kind;
  final double height;

  /// Width over height for [kind]'s cover.
  static double aspectOf(CollectionKind kind) =>
      kind == CollectionKind.book ? 2 / 3 : 5 / 4;

  @override
  Widget build(BuildContext context) {
    final width = height * aspectOf(kind);
    final radius = BorderRadius.circular(10);
    final well = DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.accent.withValues(alpha: 0.12),
        borderRadius: radius,
      ),
      child: Center(
        child: Icon(
          kind == CollectionKind.event
              ? Icons.emoji_events_outlined
              : Icons.auto_stories_outlined,
          size: height * 0.34,
          color: context.chessColors.accent,
        ),
      ),
    );
    final url = coverUrl?.trim() ?? '';
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: context.chessColors.foreground.withValues(alpha: 0.12),
          ),
        ),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child:
              url.isEmpty
                  ? well
                  : CachedNetworkImage(
                    imageUrl: url,
                    width: width,
                    height: height,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => well,
                    errorWidget: (_, _, _) => well,
                    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                  ),
        ),
      ),
    );
  }
}

/// How a plate is dressed.
enum CollectionPurchasePlateTone {
  /// The one way to pay: the app's accent, filled.
  accent,

  /// The second way in (Premium): the accent tint of a selected sidebar
  /// item, never a second filled button.
  tinted,
}

/// One full-width action of the buy dialog. Keyboard, screen reader and
/// pointer reach it alike; [busy] keeps its place with a spinner and
/// [busyLabel], so the dialog never jumps while a step runs.
class CollectionPurchasePlate extends StatefulWidget {
  const CollectionPurchasePlate({
    super.key,
    required this.label,
    required this.onPress,
    this.tone = CollectionPurchasePlateTone.accent,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPress;
  final CollectionPurchasePlateTone tone;
  final IconData? icon;
  final bool busy;
  final String? busyLabel;
  final bool autofocus;

  @override
  State<CollectionPurchasePlate> createState() =>
      _CollectionPurchasePlateState();
}

class _CollectionPurchasePlateState extends State<CollectionPurchasePlate> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPress != null && !widget.busy;

  void _activate() {
    if (_enabled) widget.onPress!();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.tone == CollectionPurchasePlateTone.accent;
    final label =
        widget.busy ? (widget.busyLabel ?? widget.label) : widget.label;
    final lit = (_hovered || _focused) && _enabled;
    final Color fg;
    if (!_enabled && !widget.busy) {
      fg = context.chessColors.secondary;
    } else if (accent) {
      fg = context.chessColors.background;
    } else {
      fg = context.chessColors.accent;
    }
    Widget plateFor(double hover) {
      final Color fill;
      final Color border;
      if (!_enabled && !widget.busy) {
        fill = context.chessColors.hover;
        border = context.chessColors.divider;
      } else if (accent) {
        fill =
            Color.lerp(
              context.chessColors.accent,
              context.chessColors.foreground,
              0.14 * hover,
            )!;
        border = Colors.transparent;
      } else {
        fill = context.chessColors.accent.withValues(
          alpha: 0.10 + 0.06 * hover,
        );
        border = context.chessColors.accent.withValues(
          alpha: 0.35 + 0.2 * hover,
        );
      }
      return Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.busy) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: DesktopSpinner(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(fg),
                ),
              ),
              const SizedBox(width: 10),
            ] else if (widget.icon != null) ...[
              Icon(widget.icon, size: 17, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  height: 1.3,
                  fontWeight: accent ? FontWeight.w700 : FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Semantics(
      button: true,
      enabled: _enabled,
      label: label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: _enabled,
        autofocus: widget.autofocus,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: CursorAware(
          mode: CursorMode.hover,
          enabled: _enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            onTap: _enabled ? _activate : null,
            child: SingleMotionBuilder(
              value: _pressed ? 0.98 : 1.0,
              motion: DesktopMotion.tap,
              builder:
                  (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
              child: SingleMotionBuilder(
                value: lit ? 1.0 : 0.0,
                motion: DesktopMotion.hover,
                builder: (context, hover, _) => plateFor(hover),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet way out or aside ("Restore purchase", "Not now"): plain text, a
/// colour step on hover and focus, no fill.
class CollectionPurchaseQuietLink extends StatefulWidget {
  const CollectionPurchaseQuietLink({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  State<CollectionPurchaseQuietLink> createState() =>
      _CollectionPurchaseQuietLinkState();
}

class _CollectionPurchaseQuietLinkState
    extends State<CollectionPurchaseQuietLink> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowHoverHighlight: (value) => setState(() => _lit = value),
        onShowFocusHighlight: (value) => setState(() => _lit = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: CursorAware(
          mode: CursorMode.hover,
          enabled: enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(
                widget.label,
                style: TextStyle(
                  color:
                      !enabled
                          ? context.chessColors.foreground.withValues(
                            alpha: 0.35,
                          )
                          : _lit
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
