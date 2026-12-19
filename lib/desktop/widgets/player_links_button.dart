import 'package:chessever/desktop/rankings/rankings_reader.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// One entry point even for players with multiple accounts on one service.
class PlayerLinksButton extends StatelessWidget {
  const PlayerLinksButton({
    super.key,
    required this.name,
    required this.accounts,
  });

  final String name;
  final List<PlayerPublicAccount> accounts;

  Future<void> _open(BuildContext context, Uri url) async {
    try {
      if (await launchDesktopWebUrl(url)) return;
    } catch (_) {
      // Some platforms throw if no application handles the URL.
    }
    if (context.mounted) {
      showDesktopToast(context, "Couldn't open the player link.", error: true);
    }
  }

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    outlined: true,
    onPress: () => showDesktopDialog<void>(context, builder: _links),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(FIcons.link, size: 14, color: context.chessColors.accent),
          SizedBox(width: 5),
          Text(
            'Links',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.chessColors.accent,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _links(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.all(12),
    child: Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.chessColors.divider),
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      color: context.chessColors.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                DesktopTappable(
                  semanticsLabel: 'Close player links',
                  onPress: () => Navigator.of(context).pop(),
                  hoverColor: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: 44,
                    child: Icon(
                      FIcons.x,
                      size: 18,
                      color: context.chessColors.secondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                primary: false,
                itemCount: accounts.length,
                itemBuilder: (context, index) {
                  final account = accounts[index];
                  return DesktopTappable(
                    onPress: () => _open(context, account.url),
                    hoverColor: context.chessColors.hover,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 50),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: context.chessColors.divider),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              account.label,
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(
                            FIcons.externalLink,
                            size: 16,
                            color: context.chessColors.accent,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
