import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Width below which the browser uses its touch-oriented shell.
const double compactWebBreakpoint = 700;

/// Also keeps a phone switched to landscape on the touch layout.
bool isCompactWebViewport(Size size) =>
    size.width < compactWebBreakpoint ||
    (size.width < 1000 && size.height < 500);

bool isCompactWebLayout(BuildContext context) {
  final scope = context.dependOnInheritedWidgetOfExactType<_CompactWebScope>();
  return scope?.compact ??
      (kIsWeb && isCompactWebViewport(MediaQuery.sizeOf(context)));
}

/// Updates the persistent shell only when a resize changes its layout mode.
class CompactWebLayout extends StatelessWidget {
  const CompactWebLayout({
    super.key,
    this.enabled = kIsWeb,
    required this.child,
  });

  /// A browser-only entry point can explicitly scope its presentation, even
  /// when the browser layout is being exercised in a widget test.
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return LayoutBuilder(
      builder:
          (context, constraints) => _CompactWebScope(
            compact: isCompactWebViewport(constraints.biggest),
            child: child,
          ),
    );
  }
}

class _CompactWebScope extends InheritedWidget {
  const _CompactWebScope({required this.compact, required super.child});

  final bool compact;

  @override
  bool updateShouldNotify(_CompactWebScope oldWidget) =>
      compact != oldWidget.compact;
}
