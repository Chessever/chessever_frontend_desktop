import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/theme/app_theme.dart';

/// The type sizes Repertoire uses, on the app's own tokens. One scale for
/// the pane and its dialogs.
abstract final class RepertoireType {
  static TextStyle title(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );
  static TextStyle heading(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );
  static TextStyle body(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );
  static TextStyle meta(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 12,
    height: 1.4,
  );
  static TextStyle note(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 13,
    height: 1.5,
  );
  static TextStyle count(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

/// A quiet inline confirmation that screen readers announce without moving focus.
class RepertoireAddedNote extends StatelessWidget {
  const RepertoireAddedNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_rounded, size: 16, color: context.chessColors.accent),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            message,
            style: RepertoireType.count(
              context,
            ).copyWith(color: context.chessColors.accent),
          ),
        ),
      ],
    ),
  );
}

/// A still board in the reader's own colours and pieces, the move that
/// reached it marked, no coordinates. Repertoire's every thumbnail.
class RepertoireBoard extends ConsumerWidget {
  const RepertoireBoard({
    super.key,
    required this.fen,
    required this.size,
    this.lastMove,
    this.orientation = Side.white,
    this.radius = 6,
  });

  final String? fen;
  final Move? lastMove;
  final double size;
  final Side orientation;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final position = fen;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox.square(
          dimension: size,
          child:
              position == null
                  ? ColoredBox(color: context.chessColors.hover)
                  : cg.StaticChessboard(
                    size: size,
                    fen: position,
                    orientation: orientation,
                    lastMove: lastMove,
                    settings: cg.StaticChessboardSettings.fromBoardSettings(
                      cg.ChessboardSettings(
                        enableCoordinates: false,
                        colorScheme: settings.colorScheme,
                        pieceAssets: settings.pieceAssets,
                      ),
                    ),
                  ),
        ),
      ),
    );
  }
}

/// The saved line in standard algebraic notation.
class RepertoireMoveLine extends StatelessWidget {
  const RepertoireMoveLine({super.key, required this.moves});

  final List<String> moves;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < moves.length; i++) ...[
            if (i.isEven)
              TextSpan(
                text: '${i ~/ 2 + 1}.',
                style: TextStyle(color: context.chessColors.secondary),
              ),
            TextSpan(text: '${moves[i]}${i == moves.length - 1 ? '' : ' '}'),
          ],
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        height: 1.6,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The surface every Repertoire dialog sits on: the game cards' grey, one
/// self-coloured edge and a tight shadow cast from above.
class RepertoireDialogFrame extends StatelessWidget {
  const RepertoireDialogFrame({
    super.key,
    required this.width,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(24, 22, 24, 20),
  });

  final double width;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Material(
            type: MaterialType.transparency,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.chessColors.divider),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A yes-or-no question with the app's dialog buttons. Resolves to whether
/// [confirmLabel] was chosen.
Future<bool> showRepertoireConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final result = await showDesktopDialog<bool>(
    context,
    builder:
        (dialogContext) => RepertoireDialogFrame(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: RepertoireType.heading(context)),
              const SizedBox(height: 10),
              Text(message, style: RepertoireType.note(context)),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  DesktopDialogButton(
                    label: cancelLabel,
                    onPress: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(width: 8),
                  DesktopDialogButton(
                    label: confirmLabel,
                    tone:
                        destructive
                            ? DesktopDialogButtonTone.danger
                            : DesktopDialogButtonTone.primary,
                    onPress: () => Navigator.of(dialogContext).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
  );
  return result ?? false;
}

/// A text field in the app's dialog style.
class RepertoireField extends StatelessWidget {
  const RepertoireField({
    super.key,
    required this.controller,
    required this.hint,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.maxLines = 1,
    this.monospace = false,
  });

  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final int maxLines;

  /// For a FEN or a line of moves, which is data, not prose.
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      minLines: 1,
      maxLines: maxLines,
      cursorColor: context.chessColors.accent,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        height: 1.4,
        fontFamily: monospace ? 'monospace' : null,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 13,
        ),
        filled: true,
        fillColor: context.chessColors.hover,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: context.chessColors.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: context.chessColors.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(
            color: context.chessColors.accent.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}
