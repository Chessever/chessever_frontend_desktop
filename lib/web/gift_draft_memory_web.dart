import 'package:web/web.dart' as web;

/// chessever.com/gift/sent removes this key once the gift is paid for.
const _key = 'chessever.gift.draft.v1';
const _ttl = Duration(hours: 1);

void rememberGiftDraft(String draft) {
  try {
    web.window.sessionStorage.setItem(
      _key,
      '${DateTime.now().millisecondsSinceEpoch}:$draft',
    );
  } catch (_) {
    // Blocked storage must never stop checkout.
  }
}

String? takeGiftDraft() {
  try {
    final raw = web.window.sessionStorage.getItem(_key);
    if (raw == null) return null;
    web.window.sessionStorage.removeItem(_key);
    final split = raw.indexOf(':');
    final saved = split < 0 ? null : int.tryParse(raw.substring(0, split));
    if (saved == null) return null;
    final age = DateTime.now().millisecondsSinceEpoch - saved;
    if (age < 0 || age > _ttl.inMilliseconds) return null;
    return raw.substring(split + 1);
  } catch (_) {
    return null;
  }
}
