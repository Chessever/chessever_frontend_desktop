import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_tabs.dart';

String openCurrentUserProfileTab(WidgetRef ref, {bool focus = true}) {
  return ref
      .read(desktopTabsProvider.notifier)
      .open(
        TabKind.userProfile,
        title: 'My profile',
        reuseExisting: true,
        focus: focus,
      );
}

/// Asks the profile tab to show its Prep section, the reader's own prep
/// profile: the phone's My Games. The tab takes the request and clears it.
final playProfileShowPrepRequestProvider = StateProvider<bool>((ref) => false);

/// Home's My Games: the reader's own games, from the accounts they play
/// under and the PGN they imported. It is the same own prep profile the
/// phone's My Games shows (`prep_profiles`, synced per account), so it opens
/// the profile tab on Prep rather than a second copy of it.
String openMyGamesTab(WidgetRef ref) {
  ref.read(playProfileShowPrepRequestProvider.notifier).state = true;
  return openCurrentUserProfileTab(ref);
}
