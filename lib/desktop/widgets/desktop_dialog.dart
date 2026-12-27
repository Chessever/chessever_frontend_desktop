import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Desktop replacement for Material's `showDialog`, routed through
/// [showDesktopFDialog] so dialog chrome (barrier, transitions) lives in the same
/// design system as the rest of the desktop port instead of next to it.
///
/// Per `docs/agents/desktop-ui.md`, desktop chrome (sidebar, dialogs, dropdowns, tooltips)
/// use forui. Resolve the barrier from the caller and the content from the
/// dialog's own context so an open dialog follows theme changes.
///
/// [useRootNavigator] defaults to `true` to match Material's `showDialog`,
/// keeping dialogs above the whole shell (the export progress dialog also
/// pops itself via the root navigator).
///
/// Bodies are expected to lay themselves out — most existing dialogs wrap
/// their content in `Center(Container(...))`. Pass [width] or [constraints]
/// to size a body that does not.
Future<T?> showDesktopDialog<T>(
  BuildContext context, {
  WidgetBuilder? builder,
  Widget? child,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  double? width,
  BoxConstraints? constraints,
}) {
  assert(
    (builder == null) != (child == null),
    'showDesktopDialog requires exactly one of builder or child.',
  );
  return showDesktopFDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext, style, animation) {
      Widget content = child ?? Builder(builder: builder!);
      if (width != null) {
        content = SizedBox(width: width, child: content);
      } else if (constraints != null) {
        content = ConstrainedBox(constraints: constraints, child: content);
      }
      return FTheme(data: dialogContext.chessColors.forui, child: content);
    },
  );
}

/// forui's [showFDialog] over a page that stays dimmed.
///
/// forui dims with a backdrop filter. On some pages the browser drops it once
/// the opening animation ends, and the dialog lies flat on the page. This
/// route paints the same color instead.
Future<T?> showDesktopFDialog<T>({
  required BuildContext context,
  required Widget Function(BuildContext, FDialogStyle, Animation<double>)
  builder,
  bool useRootNavigator = false,
  bool barrierDismissible = true,
  bool useSafeArea = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = FLocalizations.of(context) ?? FDefaultLocalizations();
  final theme = context.theme;
  return navigator.push(
    _DimmedDialogRoute<T>(
      backdrop: context.chessColors.forui.colors.barrier,
      style: FDialogRouteStyle(motion: theme.dialogRouteStyle.motion),
      builder:
          (context, animation) =>
              builder(context, theme.dialogStyle, animation),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierDismissible: barrierDismissible,
      barrierLabel: localizations.barrierLabel,
      barrierOnTapHint: localizations.barrierOnTapHint(
        localizations.dialogSemanticsLabel,
      ),
      useSafeArea: useSafeArea,
    ),
  );
}

/// forui's bottom [showFSheet] over a page that stays dimmed; see
/// [showDesktopFDialog].
Future<T?> showDesktopBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required double mainAxisMaxRatio,
  bool useRootNavigator = false,
  String? barrierLabel,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = FLocalizations.of(context) ?? FDefaultLocalizations();
  final style = context.chessColors.forui.modalSheetStyle;
  return navigator.push(
    _DimmedSheetRoute<T>(
      backdrop: context.chessColors.forui.colors.barrier,
      style: FModalSheetStyle(
        motion: style.motion,
        flingVelocity: style.flingVelocity,
        closeProgressThreshold: style.closeProgressThreshold,
      ),
      side: FLayout.btt,
      builder: builder,
      mainAxisMaxRatio: mainAxisMaxRatio,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: barrierLabel ?? localizations.barrierLabel,
      barrierOnTapHint: localizations.barrierOnTapHint(
        localizations.sheetSemanticsLabel,
      ),
      useSafeArea: true,
    ),
  );
}

Widget _dimmed(ModalRoute<Object?> route, Color backdrop, Widget barrier) {
  final color = ColorTween(
    begin: backdrop.withAlpha(0),
    end: backdrop,
  ).chain(CurveTween(curve: route.barrierCurve)).animate(route.animation!);
  return AnimatedBuilder(
    animation: color,
    child: barrier,
    builder: (_, child) => ColoredBox(color: color.value!, child: child),
  );
}

class _DimmedDialogRoute<T> extends FDialogRoute<T> {
  _DimmedDialogRoute({
    required this.backdrop,
    required super.style,
    required super.builder,
    required super.capturedThemes,
    required super.barrierDismissible,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.useSafeArea,
  });

  final Color backdrop;

  @override
  Widget buildModalBarrier() =>
      _dimmed(this, backdrop, super.buildModalBarrier());
}

class _DimmedSheetRoute<T> extends FModalSheetRoute<T> {
  _DimmedSheetRoute({
    required this.backdrop,
    required super.style,
    required super.side,
    required super.builder,
    required super.mainAxisMaxRatio,
    required super.capturedThemes,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.useSafeArea,
  });

  final Color backdrop;

  @override
  Widget buildModalBarrier() =>
      _dimmed(this, backdrop, super.buildModalBarrier());
}
