import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_playback.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

bool isSiteWatchPage(SitePage page) =>
    page == SitePage.watch ||
    page == SitePage.watchAbout ||
    page == SitePage.creators;

/// Watch, About and Creators: one app page each, with the three as the
/// app's segmented tabs on the title row.
class SiteWatchPage extends HookWidget {
  const SiteWatchPage({
    super.key,
    required this.page,
    required this.onLink,
    required this.onOpenWebsite,
    this.location,
    this.scroll,
  });

  final SitePage page;
  final Uri? location;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  /// The site page's scroll controller, for the page shown.
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final embeddedAbout = useState(false);
    final showAbout = page == SitePage.watchAbout || embeddedAbout.value;
    final playback = parseBroadcastWatchPath(location?.path ?? '');
    void select(SitePage destination) {
      if (location == null && destination == SitePage.watchAbout) {
        embeddedAbout.value = true;
      } else if (destination == page && playback == null) {
        embeddedAbout.value = false;
      } else {
        onLink(destination.path);
      }
    }

    Widget tabs(BuildContext context) => SitePageTabs<SitePage>(
      tabs: const [
        DesktopSegmentedTab(value: SitePage.watchAbout, label: 'About'),
        DesktopSegmentedTab(value: SitePage.watch, label: 'Streams'),
        DesktopSegmentedTab(value: SitePage.creators, label: 'Creators'),
      ],
      selected: showAbout ? SitePage.watchAbout : page,
      onChanged: select,
    );

    // A directory kept alive under About scrolls on its own controller, so
    // the site page's controller only ever drives the page on screen.
    final shownScroll = showAbout ? null : scroll;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (playback != null)
          SitePageFrame(
            title: 'Watch',
            tabs: tabs,
            scroll: shownScroll,
            resetKey: location,
            body: SiteWatchPlayback(
              key: ValueKey(playback.source),
              location: playback,
              onLink: onLink,
            ),
          )
        else if (page == SitePage.watch)
          Visibility(
            visible: !showAbout,
            maintainState: true,
            child: SiteWatchDirectory(
              tabs: tabs,
              scroll: shownScroll,
              onLink: onLink,
              onOpenWebsite: onOpenWebsite,
            ),
          ),
        if (page == SitePage.creators)
          Visibility(
            visible: !showAbout,
            maintainState: true,
            child: SiteCreatorsDirectory(
              key: ValueKey(location),
              location: location,
              tabs: tabs,
              scroll: shownScroll,
              onLink: onLink,
              onOpenWebsite: onOpenWebsite,
            ),
          ),
        if (showAbout)
          SitePageFrame(
            title: 'Watch',
            subtitle: kWatchAboutPage.description,
            tabs: tabs,
            scroll: scroll,
            body: _WatchAbout(
              onStreams: () => select(SitePage.watch),
              onCreators: () => select(SitePage.creators),
            ),
          ),
      ],
    );
  }
}

class _WatchAbout extends StatelessWidget {
  const _WatchAbout({required this.onStreams, required this.onCreators});

  final VoidCallback onStreams, onCreators;

  static const _sections = [
    (
      'Event coverage',
      'Explore videos grouped by the ChessEver event they cover. Search by event or channel, then choose a commentary language.',
    ),
    (
      'Earlier-round videos',
      'When a video has a verified round or session, Watch shows that label and can place clearly older coverage under Earlier videos. When that chronology is unavailable, the library uses the neutral More videos label.',
    ),
    (
      'Video and boards, where associated',
      'A video with an associated round can open beside those boards. When that association is unavailable, Watch keeps the video separate rather than guessing a round.',
    ),
    (
      'Discover creators',
      'Browse chess creators and open their verified channels from the Creators directory.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 960),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxWidth < 600;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Browse chess event videos, choose your commentary language, and watch with associated boards where available.',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 17,
                  height: 1.55,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: PageGrid.space6),
              for (final (heading, body) in _sections)
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: PageGrid.space5,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: context.chessColors.divider),
                    ),
                  ),
                  child: Flex(
                    direction: compact ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: compact ? PageGrid.space2 : PageGrid.space6,
                    children: [
                      SizedBox(
                        width: compact ? null : 220,
                        child: Semantics(
                          header: true,
                          child: Text(
                            heading,
                            style: PageTitleRow.sectionStyle.copyWith(
                              color: context.chessColors.foreground,
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        flex: compact ? 0 : 1,
                        child: Text(
                          body,
                          style: kSiteBodyStyle(
                            context,
                          ).copyWith(color: context.chessColors.secondary),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: PageGrid.space2),
              Wrap(
                spacing: PageGrid.space2,
                runSpacing: PageGrid.space2,
                children: [
                  sitePagePill(
                    label: 'Explore streams',
                    icon: FIcons.tvMinimalPlay,
                    tone: DesktopToolbarPillTone.primary,
                    onPress: onStreams,
                  ),
                  sitePagePill(
                    label: 'Browse creators',
                    icon: FIcons.users,
                    onPress: onCreators,
                  ),
                ],
              ),
              const SizedBox(height: PageGrid.space6),
              Text(
                'Videos remain on their original channels. Availability depends on the provider.',
                style: TextStyle(
                  fontSize: 12,
                  color: context.chessColors.secondary,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
