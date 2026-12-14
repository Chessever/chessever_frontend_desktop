import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/broadcast_watch.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_playback.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

final _watchTheme = FThemeData(
  colors: FThemes.zinc.dark.colors,
  typography: FThemes.zinc.dark.typography,
  style: FThemes.zinc.dark.style.copyWith(borderRadius: BorderRadius.zero),
).copyWith(
  textFieldStyle: _watchFieldStyle,
  selectStyle: (style) => style.copyWith(selectFieldStyle: _watchFieldStyle),
);

FTextFieldStyle _watchFieldStyle(FTextFieldStyle style) => style.copyWith(
  filled: true,
  fillColor: kBlack2Color,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
);

bool isSiteWatchPage(SitePage page) =>
    page == SitePage.watch ||
    page == SitePage.watchAbout ||
    page == SitePage.creators;

class SiteWatchPage extends HookWidget {
  const SiteWatchPage({
    super.key,
    required this.page,
    required this.onLink,
    required this.onOpenWebsite,
    this.location,
  });

  final SitePage page;
  final Uri? location;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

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

    return LayoutBuilder(
      builder:
          (context, constraints) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1504),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  constraints.maxWidth < 600 ? 16 : 40,
                  constraints.maxWidth < 600 ? 18 : 32,
                  constraints.maxWidth < 600 ? 16 : 40,
                  64,
                ),
                child: FTheme(
                  data: _watchTheme,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: showAbout || page == SitePage.watch,
                        label:
                            showAbout
                                ? 'About ChessEver Watch'
                                : page == SitePage.watch
                                ? 'Watch'
                                : null,
                        child: const Text(
                          'CHESSEVER WATCH',
                          style: TextStyle(
                            color: kPrimaryColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.65,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: kDividerColor),
                          ),
                        ),
                        child: Wrap(
                          spacing: constraints.maxWidth < 600 ? 16 : 28,
                          children: [
                            for (final (label, selected, onPress) in [
                              (
                                'About',
                                showAbout,
                                () => select(SitePage.watchAbout),
                              ),
                              (
                                'Streams',
                                !showAbout && page == SitePage.watch,
                                () => select(SitePage.watch),
                              ),
                              (
                                'Creators',
                                !showAbout && page == SitePage.creators,
                                () => select(SitePage.creators),
                              ),
                            ])
                              Semantics(
                                selected: selected,
                                child: DesktopKeyboardAction(
                                  onPress: onPress,
                                  focusRingRadius: 0,
                                  label: label,
                                  child: Container(
                                    height: 40,
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color:
                                              selected
                                                  ? kPrimaryColor
                                                  : const Color(0x00000000),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          color:
                                              selected
                                                  ? kPrimaryColor
                                                  : kWhiteColor70,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (playback != null)
                        SiteWatchPlayback(
                          key: ValueKey(playback.source),
                          location: playback,
                          onLink: onLink,
                        )
                      else if (page == SitePage.watch)
                        Visibility(
                          visible: !showAbout,
                          maintainState: true,
                          child: SiteWatchDirectory(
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
                            onLink: onLink,
                            onOpenWebsite: onOpenWebsite,
                          ),
                        ),
                      if (showAbout)
                        _WatchAbout(
                          onStreams: () => select(SitePage.watch),
                          onCreators: () => select(SitePage.creators),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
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
              const SizedBox(height: 30),
              const Text(
                'Browse chess event videos, choose your commentary language, and watch with associated boards where available.',
                style: TextStyle(
                  color: kWhiteColor,
                  fontSize: 24,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 30),
              for (final (heading, body) in _sections)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: kDividerColor)),
                  ),
                  child: Flex(
                    direction: compact ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: compact ? 8 : 28,
                    children: [
                      SizedBox(
                        width: compact ? null : 220,
                        child: Semantics(
                          header: true,
                          child: Text(
                            heading,
                            style: const TextStyle(
                              fontSize: 17,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        flex: compact ? 0 : 1,
                        child: Text(
                          body,
                          style: kSiteBodyStyle.copyWith(color: kWhiteColor70),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  DesktopDialogButton(
                    label: 'Explore streams',
                    tone: DesktopDialogButtonTone.primary,
                    onPress: onStreams,
                  ),
                  DesktopDialogButton(
                    label: 'Browse creators',
                    onPress: onCreators,
                  ),
                ],
              ),
              const SizedBox(height: 28),
              const Text(
                'Videos remain on their original channels. Availability depends on the provider.',
                style: TextStyle(fontSize: 12, color: kWhiteColor70),
              ),
            ],
          );
        },
      ),
    ),
  );
}
