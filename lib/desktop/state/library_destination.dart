import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_tabs.dart';

/// A repeated explicit request selects the destination in an open Library.
/// A null destination selects the Library home.
final libraryDestinationRequestProvider = StateProvider<(int, String?)?>(
  (_) => null,
);

/// Opens (or focuses) the Library tab on [destination], the same way the
/// Library rail selects it. A null [destination] shows the Library home.
///
/// Takes `ref.read` or `container.read`, so a pane and the web route share
/// one opener.
void openLibraryDestination(
  T Function<T>(ProviderListenable<T> provider) read,
  String? destination,
) {
  final request = read(libraryDestinationRequestProvider.notifier);
  request.state = ((request.state?.$1 ?? 0) + 1, destination);
  read(desktopTabsProvider.notifier).open(TabKind.library);
}
