import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chessever/desktop/services/board_share_service.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/services/error_reporter.dart';
import 'package:chessever/desktop/share/share_card_palette.dart';
import 'package:chessever/desktop/share/share_poster.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart'
    show loadPremiumSerif;
import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Draws a share poster to PNG bytes, 1080 pixels wide.
///
/// It is mounted for a few frames in the root overlay, at 1% opacity and out
/// of reach of clicks, so photos and flags paint through the engine's own
/// frames. A detached render does one synchronous pass and loses them.
Future<Uint8List?> captureSharePoster(
  BuildContext context, {
  required Widget poster,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final palette = ShareCardPalette.forBrightness(Theme.of(context).brightness);
  await loadPremiumSerif();
  if (!overlay.mounted) return null;
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder:
        (_) => Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                // Never 0: that skips painting and leaves nothing to read.
                opacity: 0.01,
                child: RepaintBoundary(
                  key: key,
                  child: ShareCardScope(palette: palette, child: poster),
                ),
              ),
            ),
          ),
        ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    final poster = key.currentContext;
    if (poster != null && poster.mounted) {
      await _imagesReady(poster);
    }
    // A decoded image paints on the frame after the one that asked for it.
    for (var frame = 0; frame < 3; frame++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
    final boundary = key.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    entry.remove();
  }
}

/// Waits until every photo and flag of [poster] is decoded. In the browser each
/// is a request of its own, so a picture taken after a fixed delay loses the
/// slow ones. One that never arrives does not stop the share.
Future<void> _imagesReady(BuildContext poster) async {
  final loads = <Future<void>>[];
  void visit(Element element) {
    if (element.widget case final Image image) {
      loads.add(precacheImage(image.image, element, onError: (_, _) {}));
    }
    element.visitChildren(visit);
  }

  poster.visitChildElements(visit);
  await Future.wait(
    loads,
  ).timeout(const Duration(seconds: 5), onTimeout: () => const []);
}

/// The three ways a page can be sent, as entries any menu can list.
enum SharePictureAction { copyLink, copyImage, saveImage }

List<DesktopContextMenuEntry<T>> sharePictureMenuEntries<T>({
  required T copyLink,
  required T copyImage,
  required T saveImage,
  bool hasLink = true,
}) => [
  DesktopContextMenuItem(
    value: copyLink,
    icon: Icons.link_rounded,
    label: 'Copy link',
    enabled: hasLink,
  ),
  DesktopContextMenuItem(
    value: copyImage,
    icon: Icons.image_outlined,
    label: 'Copy image',
  ),
  DesktopContextMenuItem(
    value: saveImage,
    icon: Icons.save_alt_rounded,
    label: 'Save image...',
  ),
];

/// Opens [sharePictureMenuEntries] at [position] and carries out the one
/// picked. [poster] loads what the picture needs and builds it.
Future<void> showSharePictureMenu(
  BuildContext context, {
  required Offset position,
  required FutureOr<String?> Function() link,
  required Future<Widget?> Function() poster,
  required String fileName,
  required WebPlacement placement,
  bool hasLink = true,
}) async {
  // Begun with the menu, so a photo is most often there by the click: a
  // browser lets a page fill the clipboard only shortly after one.
  final prepared = poster()..ignore();
  final action = await showDesktopContextMenu<SharePictureAction>(
    context: context,
    position: position,
    width: 230,
    entries: sharePictureMenuEntries(
      copyLink: SharePictureAction.copyLink,
      copyImage: SharePictureAction.copyImage,
      saveImage: SharePictureAction.saveImage,
      hasLink: hasLink,
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == SharePictureAction.copyLink) {
    final url = await link();
    if (context.mounted) await copyDesktopShareUrl(context, url);
    return;
  }
  await exportSharePicture(
    context,
    poster: () => prepared,
    fileName: fileName,
    placement: placement,
    save: action == SharePictureAction.saveImage,
  );
}

/// Draws [poster] and copies it, or saves it as [fileName] when [save] is set.
Future<void> exportSharePicture(
  BuildContext context, {
  required Future<Widget?> Function() poster,
  required String fileName,
  required WebPlacement placement,
  required bool save,
}) async {
  WebEvent.shareClick.track(placement);
  Future<Uint8List> draw() async {
    final card = await poster();
    final bytes =
        card == null || !context.mounted
            ? null
            : await captureSharePoster(context, poster: card);
    return bytes ?? (throw StateError('The share picture was empty'));
  }

  try {
    if (save) {
      await BoardShareService.savePngBytesToDisk(
        await draw(),
        defaultName: '${shareFileName(fileName)}.png',
      );
    } else {
      await BoardShareService.copyPngBytesToClipboard(draw());
      if (context.mounted) showDesktopToast(context, 'Image copied');
    }
    WebEvent.shareComplete.track(placement);
  } catch (error, stackTrace) {
    // The page was left before the picture was drawn.
    if (!context.mounted) return;
    ErrorReporter.report(error, stackTrace: stackTrace, tag: 'share.picture');
    showDesktopToast(context, 'Could not create the image', error: true);
  }
}

/// "FIDE Candidates 2026: Open" as "chessever-fide-candidates-2026-open".
String shareFileName(String value) {
  final cleaned = value.trim().replaceAll(RegExp('[^A-Za-z0-9]+'), '-');
  final trimmed = cleaned.replaceAll(RegExp(r'^-+|-+$'), '').toLowerCase();
  return trimmed.isEmpty ? 'chessever' : 'chessever-$trimmed';
}

/// "Share", opening the menu under itself.
class SharePictureButton extends StatelessWidget {
  const SharePictureButton({
    super.key,
    required this.onShare,
    this.fillWidth = false,
  });

  /// Given where the menu opens.
  final ValueChanged<Offset> onShare;
  final bool fillWidth;

  @override
  Widget build(BuildContext context) => DesktopHeaderActionButton(
    label: 'Share',
    icon: Icons.ios_share_rounded,
    fillWidth: fillWidth,
    onPress: () {
      final box = context.findRenderObject() as RenderBox?;
      onShare(
        box == null
            ? Offset.zero
            : box.localToGlobal(Offset(0, box.size.height + 4)),
      );
    },
  );
}

/// The width posters are drawn at before the picture is scaled up.
const double kSharePictureWidth = kSharePosterWidth;
