import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/theme/app_theme.dart';

/// Opens a [SiteSpan.href] (or any website href) as written in the copy.
typedef SiteHrefHandler = void Function(String href);

/// The reading column's body text.
TextStyle kSiteBodyStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 15.5,
  height: 1.7,
);

/// One run of website prose: plain, bold and linked spans that wrap as one
/// paragraph.
///
/// Links stay inline text (so a long link wraps like the words around it)
/// and are still reachable from the keyboard: each link owns an invisible
/// focus stop, Tab lands on it in reading order, the span itself shows the
/// focus, and Enter or Space opens it. A pointer hover changes the link's
/// colour and nothing else.
class SiteRichText extends StatefulWidget {
  const SiteRichText({
    super.key,
    required this.spans,
    required this.onLink,
    this.style,
  });

  final List<SiteSpan> spans;
  final SiteHrefHandler onLink;
  final TextStyle? style;

  @override
  State<SiteRichText> createState() => _SiteRichTextState();
}

class _SiteRichTextState extends State<SiteRichText> {
  final Map<int, TapGestureRecognizer> _recognizers = {};
  final Map<int, FocusNode> _focusNodes = {};
  int? _hovered;
  int? _focused;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant SiteRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.spans, widget.spans)) {
      _detach();
      _hovered = null;
      _focused = null;
      _attach();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _attach() {
    for (var i = 0; i < widget.spans.length; i++) {
      if (widget.spans[i].href == null) continue;
      _recognizers[i] = TapGestureRecognizer()..onTap = () => _open(i);
      final node = FocusNode(debugLabel: 'SiteRichText link $i');
      node.addListener(() {
        final focused = node.hasFocus ? i : (_focused == i ? null : _focused);
        if (focused != _focused && mounted) setState(() => _focused = focused);
      });
      _focusNodes[i] = node;
    }
  }

  void _detach() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    _recognizers.clear();
    _focusNodes.clear();
  }

  void _open(int index) {
    final href = widget.spans[index].href;
    if (href != null) widget.onLink(href);
  }

  void _hover(int? index) {
    if (_hovered != index && mounted) setState(() => _hovered = index);
  }

  TextStyle? _styleFor(int index, SiteSpan span) {
    if (span.href == null) {
      return span.bold ? const TextStyle(fontWeight: FontWeight.w700) : null;
    }
    final focused = _focused == index;
    final hovered = _hovered == index;
    final color =
        focused
            ? context.chessColors.foreground
            : hovered
            ? (context.chessColors.isLight
                ? context.chessColors.foreground
                : kSiteLinkHoverColor)
            : context.chessColors.accent;
    return TextStyle(
      color: color,
      fontWeight: span.bold ? FontWeight.w700 : null,
      decoration: TextDecoration.underline,
      decorationColor:
          focused || hovered
              ? color
              : context.chessColors.accent.withValues(alpha: 0.45),
      backgroundColor:
          focused ? context.chessColors.accent.withValues(alpha: 0.28) : null,
    );
  }

  KeyEventResult _onKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _open(index);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final text = Text.rich(
      TextSpan(
        style: widget.style ?? kSiteBodyStyle(context),
        children: [
          for (var i = 0; i < widget.spans.length; i++)
            TextSpan(
              text: widget.spans[i].text,
              style: _styleFor(i, widget.spans[i]),
              recognizer: _recognizers[i],
              mouseCursor:
                  widget.spans[i].href == null
                      ? null
                      : SystemMouseCursors.click,
              onEnter:
                  widget.spans[i].href == null
                      ? null
                      : (_) {
                        if (!scrollHoverSuppressed) _hover(i);
                      },
              onExit:
                  widget.spans[i].href == null
                      ? null
                      : (_) {
                        if (_hovered == i) _hover(null);
                      },
            ),
        ],
      ),
    );
    if (_focusNodes.isEmpty) return text;
    // The focus stops are zero-sized and stacked on the paragraph, so Tab
    // scrolls the paragraph into view. Widget order keeps them in reading
    // order; the text already reports each link to assistive tech.
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Stack(
        children: [
          text,
          for (final entry in _focusNodes.entries)
            Positioned(
              left: 0,
              top: 0,
              child: ExcludeSemantics(
                child: Focus(
                  focusNode: entry.value,
                  onKeyEvent: (_, event) => _onKey(entry.key, event),
                  child: const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A link under the pointer: lifted toward white, still the link's hue.
final Color kSiteLinkHoverColor = Color.lerp(kPrimaryColor, kWhiteColor, 0.45)!;
