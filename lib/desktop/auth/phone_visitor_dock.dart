import 'package:chessever/web/web_analytics.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/events/phone_event_header.dart'
    show PhoneEventAction, showPhoneEventSheet;
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_document_base.dart';
import 'package:chessever/web/web_mount.dart';

/// Keep visitor navigation outside the inert sign-in preview. A tap can
/// browse a public address without starting an anonymous app session,
/// fetching a private feed, or losing the incoming URL on browser Back.
class PhoneVisitorDock extends StatelessWidget {
  const PhoneVisitorDock({
    super.key,
    required this.location,
    required this.open,
  });

  final Uri location;
  final ValueChanged<Uri> open;

  void _menu(BuildContext context) {
    final base = webDocumentBase();
    final mobile =
        base.scheme == 'https' || base.scheme == 'http'
            ? webOwnUrl(base, SitePage.mobile.path, webMountPathOf(base))
            : SitePage.mobile.websiteUri;
    showPhoneEventSheet(context, [
      Padding(
        padding: EdgeInsets.fromLTRB(8, 16, 8, 8),
        child: Text(
          'Explore ChessEver',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      for (final item in [
        (
          FIcons.chartColumn,
          'Rankings',
          Uri.https('chessever.com', '/rankings'),
        ),
        (
          FIcons.flag,
          'Countries',
          Uri.https('chessever.com', '/chess-players/countries'),
        ),
        (FIcons.gamepad2, 'Play', Uri.https('chessever.com', '/play')),
        (FIcons.video, SitePage.watch.label, SitePage.watch.websiteUri),
        (FIcons.users, SitePage.creators.label, SitePage.creators.websiteUri),
        (FIcons.smartphone, 'Get the app', mobile),
      ])
        PhoneEventAction(
          label: item.$2,
          icon: item.$1,
          onPress: () {
            WebEvent.navigationClick.track(WebPlacement.dock);
            open(item.$3);
          },
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final root = location.pathSegments.firstOrNull;
    final section = switch (root) {
      null || '' || 'home' || 'broadcast' => PhoneDockSection.home,
      'events' || 'broadcasts' || 'calendar' => PhoneDockSection.events,
      _ => PhoneDockSection.other,
    };
    final home = Uri.https('chessever.com', '/');
    return PhoneDock(
      section: section,
      onHome: () => open(home),
      onEvents: () => open(Uri.https('chessever.com', '/events')),
      onBotvinnik: () => open(home.replace(fragment: 'botvinnik')),
      onProfile: () => _menu(context),
    );
  }
}
