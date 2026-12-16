import 'package:hooks_riverpod/hooks_riverpod.dart';

/// True on a browser load until WebUrlSync has routed the address the visitor
/// opened (lib/web/web_url_sync.dart). Meanwhile the shell shows no page, so
/// a deep link never builds Home (and starts its feed) before the page it
/// asked for. False everywhere else, desktop included.
final webArrivalPendingProvider = StateProvider<bool>((ref) => false);
