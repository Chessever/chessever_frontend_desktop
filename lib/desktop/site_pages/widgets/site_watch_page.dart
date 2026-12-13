import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_directory.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_directory.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/theme/app_theme.dart';

final _watchTheme = FThemeData(
  colors: FThemes.zinc.dark.colors,
  typography: FThemes.zinc.dark.typography,
  style: FThemes.zinc.dark.style.copyWith(borderRadius: BorderRadius.zero),
);

bool isSiteWatchPage(SitePage page) =>
    page == SitePage.watch || page == SitePage.creators;

class SiteWatchPage extends StatelessWidget {
  const SiteWatchPage({
    super.key,
    required this.page,
    required this.onLink,
    required this.onOpenWebsite,
  });

  final SitePage page;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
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
                      header: page == SitePage.watch,
                      label: page == SitePage.watch ? 'Watch' : null,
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
                      child: Row(
                        spacing: 28,
                        children: [
                          for (final (label, href, selected) in [
                            ('About', '/watch/about', false),
                            ('Streams', '/watch', page == SitePage.watch),
                            (
                              'Creators',
                              '/watch/creators',
                              page == SitePage.creators,
                            ),
                          ])
                            Semantics(
                              selected: selected,
                              child: DesktopKeyboardAction(
                                onPress: () => onLink(href),
                                focusRingRadius: 0,
                                label: label,
                                child: Container(
                                  alignment: Alignment.center,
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
                        ],
                      ),
                    ),
                    if (page == SitePage.watch)
                      SiteWatchDirectory(
                        onLink: onLink,
                        onOpenWebsite: onOpenWebsite,
                      )
                    else
                      SiteCreatorsDirectory(
                        onLink: onLink,
                        onOpenWebsite: onOpenWebsite,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
  );
}
