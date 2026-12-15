import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/web/web_mount.dart';

/// Keep only application navigation state, never OAuth codes/tokens, fragments
/// or a cross-origin destination. A stored value is a same-origin path only.
String? safeWebAuthReturnDestination(Uri uri) {
  final path = uri.path;
  if (!path.startsWith('/') || path.startsWith('//') || path.contains('\\')) {
    return null;
  }
  if (uri.userInfo.isNotEmpty || (!uri.hasScheme && uri.hasAuthority)) {
    return null;
  }
  if (uri.hasScheme && uri.scheme != 'https' && uri.scheme != 'http') {
    return null;
  }
  const allowed = {
    'collection',
    'color',
    'date',
    'editor',
    'explorer',
    'fen',
    'flip',
    'mode',
    'month',
    'period',
    'ply',
    'pov',
    'q',
    'search',
    'section',
    'tab',
  };
  // Only the matching event routes need these keys. Keep the original
  // browser path, including its mount, when storing and restoring it.
  final appUri = webAppUri(uri, chesseverComWebAppMount);
  final event = parseEventLocation(appUri);
  final eventKeys = {
    if (const {
      '/events',
      '/events/',
      '/',
      '/home',
      '/broadcast',
      '/broadcasts',
      '/event',
    }.contains(appUri.path)) ...const {'format', 'video', 'elo', 'status'},
    if (appUri.path == '/events' || appUri.path == '/events/') ...const {
      'filter',
      'page',
    },
    if (event != null) ...const {'edition', 'tour'},
    if (event?.section == EventSection.games) ...const {'round', 'combined'},
  };
  final query = {
    for (final entry in uri.queryParametersAll.entries)
      if (allowed.contains(entry.key) || eventKeys.contains(entry.key))
        entry.key: entry.value,
  };
  final home = const {'/', '/home', '/home/'}.contains(appUri.path);
  if (home && appUri.queryParameters['tab'] == 'for-you') query.remove('tab');
  return Uri(
    path: home && path.startsWith('/home') ? '/' : path,
    queryParameters: query.isEmpty ? null : query,
  ).toString();
}
