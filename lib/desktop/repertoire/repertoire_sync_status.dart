import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One line on how a scope's Repertoire stands with the account ("Synced
/// across your devices", "Saving…", "Saved on this device"), or null where
/// there is nothing to say (signed out, a guest). Account sync writes it.
final repertoireSyncStatusProvider = StateProvider.family<String?, String?>(
  (ref, scope) => null,
);
