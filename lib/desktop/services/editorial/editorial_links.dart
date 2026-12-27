import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';

Uri? editorialLink(String? value) {
  final text = value?.trim() ?? '';
  final uri = Uri.tryParse(
    text.startsWith('/') && !text.startsWith('//')
        ? 'https://chessever.com$text'
        : text,
  );
  if (uri != null &&
      (uri.scheme == 'com.chessever.app' ||
          uri.scheme.startsWith('chessever')) &&
      desktopAttachmentLocation(uri) != null) {
    return uri;
  }
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

/// Matches mobile's article/Inbox image contract using production Storage.
/// Untrusted remote images never load automatically when a message is opened.
Uri? editorialImage(String? value) {
  final uri = editorialLink(value);
  if (uri == null || uri.scheme != 'https' || uri.port != 443) return null;
  if (uri.host == 'oelbsuggrzyqwzmvidju.supabase.co') {
    return uri.path.startsWith('/storage/v1/object/public/') ||
            uri.path.startsWith('/storage/v1/render/image/public/')
        ? uri
        : null;
  }
  return const {
        'chessever.com',
        'www.chessever.com',
        'i.ytimg.com',
      }.contains(uri.host)
      ? uri
      : null;
}

bool _internal(Uri uri) => isDesktopAttachmentOrigin(uri);

String? _pagePath(Uri uri) => desktopAttachmentLocation(
  uri,
)?.location.path.replaceFirst(RegExp(r'^/app(?=/)'), '');

/// Reports and Play are Premium; public hubs retain their content guards.
bool desktopEditorialPageRequiresPremium(Uri uri) =>
    _internal(uri) && const {'/reports', '/play'}.contains(_pagePath(uri));

typedef DesktopEditorialLinkOpener = Future<void> Function(BuildContext, Uri);
typedef DesktopEditorialPremiumRequest = Future<bool> Function(BuildContext);

final desktopEditorialPremiumRequestProvider =
    Provider<DesktopEditorialPremiumRequest>(
      (_) =>
          (context) =>
              showDesktopPremiumPaywall(context, surface: 'editorial_link'),
    );

final desktopEditorialNavigationProvider = Provider<DesktopEditorialLinkOpener>(
  (ref) => (context, uri) async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (desktopAttachmentLocation(uri) != null) {
      await openDesktopAttachment(uri, container);
      return;
    }
    if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) {
      showStoreEditionNoPage(context);
      return;
    }
    if ((uri.scheme != 'https' && uri.scheme != 'http' ||
            !await launchDesktopWebUrl(uri)) &&
        context.mounted) {
      showDesktopToast(
        context,
        "Couldn't open the link. Please try again.",
        error: true,
      );
    }
  },
);

final desktopEditorialCollectionOpenerProvider =
    Provider<DesktopEditorialLinkOpener>(
      (ref) => (context, uri) async {
        final container = ProviderScope.containerOf(context, listen: false);
        final slug = uri.pathSegments.lastWhere((part) => part.isNotEmpty);
        final reader = container.read(collectionsReaderProvider);
        final release = reader.holdFreshAccess(slug);
        try {
          Collection collection;
          try {
            collection = await reader.fetchCollection(slug);
          } on CollectionsRequestException catch (e) {
            if (!e.isNotSoldHere) rethrow;
            if (context.mounted) {
              showDesktopToast(
                context,
                'This collection is not available here.',
                error: true,
              );
            }
            return;
          }
          if (!context.mounted) return;
          final owned = collectionIsOwned(
            collection,
            container.read(ownedCollectionIdsProvider).valueOrNull ??
                const <String>{},
          );
          switch (collection.mode) {
            case CollectionMode.free:
              break;
            case CollectionMode.premiumOrPaid:
            case CollectionMode.paid:
            case CollectionMode.paidDiscount:
              // A sold collection opens on its storefront (cover, About,
              // contents), which carries the buy action (and, for
              // premium_or_paid, the way in with Premium). The membership
              // request is never shown here.
              break;
            case CollectionMode.premium:
              if (owned || collection.contentLocked == false) break;
              if (!await container.read(desktopEditorialPremiumRequestProvider)(
                    context,
                  ) ||
                  !context.mounted) {
                return;
              }
              collection = await reader.fetchCollection(slug);
              if (!context.mounted) return;
              if (collection.contentLocked != false) {
                showDesktopToast(
                  context,
                  'This collection is still locked. Please try again.',
                  error: true,
                );
                return;
              }
          }
          final tabId = openCollectionWorkspaceTabFromContainer(
            container,
            slug: collection.slug,
            title: collection.title,
          );
          final section =
              CollectionWorkspaceSection.values
                  .where((s) => s.name == uri.queryParameters['tab'])
                  .firstOrNull;
          if (section != null) {
            container
                .read(collectionWorkspaceSectionProvider(tabId).notifier)
                .state = section;
          }
        } finally {
          release();
        }
      },
    );

/// Markdown and buttons share one opener and one pending flow per window.
/// Canceling Premium consumes the click without opening a destination.
final desktopEditorialLinkOpenerProvider = Provider<DesktopEditorialLinkOpener>(
  (ref) {
    var opening = false;
    return (context, uri) async {
      if (opening ||
          !context.mounted ||
          editorialLink(uri.toString()) == null) {
        return;
      }
      opening = true;
      final container = ProviderScope.containerOf(context, listen: false);
      try {
        if (desktopEditorialPageRequiresPremium(uri) &&
            !await container.read(desktopEditorialPremiumRequestProvider)(
              context,
            )) {
          return;
        }
        if (!context.mounted) return;
        final path =
            _pagePath(uri)?.split('/').where((s) => s.isNotEmpty).toList() ??
            const [];
        if (_internal(uri) && path.length == 2 && path.first == 'collections') {
          await container.read(desktopEditorialCollectionOpenerProvider)(
            context,
            uri,
          );
        } else {
          await container.read(desktopEditorialNavigationProvider)(
            context,
            uri,
          );
        }
      } catch (_) {
        if (context.mounted) {
          showDesktopToast(
            context,
            "Couldn't open the link. Please try again.",
            error: true,
          );
        }
      } finally {
        opening = false;
      }
    };
  },
);
