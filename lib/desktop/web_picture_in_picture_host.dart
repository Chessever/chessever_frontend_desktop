import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/desktop_board_window_app.dart';
import 'package:chessever/desktop/services/desktop_board_window_payload.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// Draws the web build's picture-in-picture board into the browser PiP
/// window's Flutter view, beside the page's own view.
///
/// Wraps the page's root. The [ViewAnchor] is always present, holding no view
/// while PiP is closed, so opening or closing PiP never remounts the page.
class WebPictureInPictureHost extends StatelessWidget {
  const WebPictureInPictureHost({
    super.key,
    required this.child,
    this.controller,
  });

  final Widget child;

  /// Defaults to [WebPictureInPicture.instance].
  final WebPictureInPicture? controller;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller ?? WebPictureInPicture.instance;
    return ValueListenableBuilder<WebPictureInPictureSession?>(
      valueListenable: controller.session,
      child: child,
      builder: (context, session, child) {
        final view =
            session == null
                ? null
                : WidgetsBinding.instance.platformDispatcher.view(
                  id: session.window.viewId,
                );
        return ViewAnchor(
          view:
              session == null || view == null
                  ? null
                  : View(
                    key: ValueKey<int>(session.window.viewId),
                    view: view,
                    child: UncontrolledProviderScope(
                      container: session.container,
                      child: DesktopBoardWindowApp(
                        payload: const DesktopBoardWindowPayload(
                          title: 'ChessEver',
                          kind: TabKind.board,
                          pictureInPicture: true,
                        ),
                        tabId: session.tabId,
                        browserWindow: true,
                        navigatorKey: session.navigatorKey,
                      ),
                    ),
                  ),
          child: child!,
        );
      },
    );
  }
}
