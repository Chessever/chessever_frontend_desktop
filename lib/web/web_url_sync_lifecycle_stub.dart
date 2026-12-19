import 'package:chessever/desktop/news/news_links.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> startWebUrlSync(ProviderContainer container) async {}
void stopWebUrlSync() {}

bool goBackFromWebWorkspace() => false;

void replacePublicNewsArticlePath(NewsLink arrival, String canonicalPath) {}

/// A native window has no browser history: Back stays with the app.
Object? openWebOverlayEntry(void Function() close) => null;

void closeWebOverlayEntry(Object? entry) {}
