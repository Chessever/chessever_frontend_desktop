import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Desktop replacement for Material's `showDialog`, routed through forui's
/// [showFDialog] so dialog chrome (barrier, transitions) lives in the same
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
  return showFDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    routeStyle: (_) => context.chessColors.forui.dialogRouteStyle,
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
