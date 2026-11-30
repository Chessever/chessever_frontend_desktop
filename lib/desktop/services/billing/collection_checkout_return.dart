/// Coming back from Stripe Checkout for a collection.
///
/// Desktop: Stripe opens `<scheme>://billing/collection-success?session_id=…`
/// or `<scheme>://billing/collection-cancel`, where `<scheme>` is
/// [DesktopBuildIdentity.urlScheme] (`chessever` in a release build,
/// `chessever-development` otherwise).
///
/// Web: Stripe sends the tab back to
/// `https://app.chessever.com/collections/<slug>?purchase=success&session_id=…`
/// (or `?purchase=canceled`).
///
/// Nothing here trusts the link: it carries a session id and nothing else
/// that counts. Only the server's `confirm` answer unlocks or celebrates.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

import 'package:chessever/desktop/services/billing/collection_purchase_client.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';

/// A parsed return from Checkout.
@immutable
class CollectionCheckoutReturn {
  const CollectionCheckoutReturn.success(this.sessionId, {this.slug})
    : succeeded = true;

  const CollectionCheckoutReturn.canceled({this.slug})
    : succeeded = false,
      sessionId = null;

  /// Paid (as far as the link says): confirm [sessionId].
  final bool succeeded;

  /// The Checkout Session to confirm. Null on a cancel.
  final String? sessionId;

  /// The collection's slug, on a web return (its path names it). A label,
  /// never a grant: the confirm answer names the collection that was bought.
  final String? slug;

  @override
  bool operator ==(Object other) =>
      other is CollectionCheckoutReturn &&
      other.succeeded == succeeded &&
      other.sessionId == sessionId &&
      other.slug == slug;

  @override
  int get hashCode => Object.hash(succeeded, sessionId, slug);

  @override
  String toString() =>
      'CollectionCheckoutReturn(${succeeded ? 'success $sessionId' : 'canceled'}${slug == null ? '' : ', $slug'})';
}

/// The desktop return link, or null when [uri] is not one: a different
/// scheme (a release build never answers a development link, nor the other
/// way round), another billing path, or a success with no valid session id.
CollectionCheckoutReturn? parseDesktopCollectionCheckoutReturn(
  Uri uri, {
  String? scheme,
}) {
  if (uri.scheme != (scheme ?? DesktopBuildIdentity.current.urlScheme)) {
    return null;
  }
  if (uri.host != 'billing') return null;
  switch (uri.path) {
    case '/collection-success':
      final sessionId = uri.queryParameters['session_id'];
      if (!isCollectionCheckoutSessionId(sessionId)) return null;
      return CollectionCheckoutReturn.success(sessionId!);
    case '/collection-cancel':
      return const CollectionCheckoutReturn.canceled();
    default:
      return null;
  }
}

/// The query keys the web return adds, stripped once read.
const String kCollectionPurchaseParam = 'purchase';
const String kCollectionSessionParam = 'session_id';

/// The web return in [appUri] (an app path, the mount already stripped), or
/// null when it is not one.
CollectionCheckoutReturn? parseWebCollectionCheckoutReturn(Uri appUri) {
  final segments = appUri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length != 2 || segments.first != 'collections') return null;
  final slug = segments[1].trim();
  if (slug.isEmpty) return null;
  switch (appUri.queryParameters[kCollectionPurchaseParam]) {
    case 'success':
      final sessionId = appUri.queryParameters[kCollectionSessionParam];
      if (!isCollectionCheckoutSessionId(sessionId)) return null;
      return CollectionCheckoutReturn.success(sessionId!, slug: slug);
    case 'canceled':
    case 'cancelled':
      return CollectionCheckoutReturn.canceled(slug: slug);
    default:
      return null;
  }
}

/// [uri] without the return's query keys, every other key kept in order.
Uri stripCollectionCheckoutParams(Uri uri) {
  if (!uri.queryParameters.containsKey(kCollectionPurchaseParam) &&
      !uri.queryParameters.containsKey(kCollectionSessionParam)) {
    return uri;
  }
  final kept = <String, List<String>>{
    for (final entry in uri.queryParametersAll.entries)
      if (entry.key != kCollectionPurchaseParam &&
          entry.key != kCollectionSessionParam)
        entry.key: entry.value,
  };
  final base = uri.removeFragment().toString();
  final mark = base.indexOf('?');
  final head = mark < 0 ? base : base.substring(0, mark);
  final query = kept.isEmpty ? '' : '?${Uri(queryParameters: kept).query}';
  final fragment = uri.hasFragment ? '#${uri.fragment}' : '';
  return Uri.parse('$head$query$fragment');
}

/// Hands desktop return links to the purchase dialog that is waiting for
/// them. A link that arrives while no dialog listens (the dialog was
/// closed, or the app was started by the link) is left to the caller.
class CollectionCheckoutReturns {
  CollectionCheckoutReturns._();

  @visibleForTesting
  CollectionCheckoutReturns.forTesting();

  static final CollectionCheckoutReturns instance =
      CollectionCheckoutReturns._();

  final StreamController<CollectionCheckoutReturn> _controller =
      StreamController<CollectionCheckoutReturn>.broadcast(sync: true);

  /// Links, for an open purchase dialog.
  Stream<CollectionCheckoutReturn> get stream => _controller.stream;

  /// True when an open dialog took [link].
  bool deliver(CollectionCheckoutReturn link) {
    if (!_controller.hasListener) return false;
    _controller.add(link);
    return true;
  }
}

/// Routes a desktop return link: to the open purchase dialog when one is
/// waiting, else to [resume] (confirm with the server, then celebrate).
/// Returns the parsed link, or null when [uri] is not a collection return
/// for this build's scheme, which is then ignored.
CollectionCheckoutReturn? routeDesktopCollectionCheckoutLink(
  Uri uri, {
  required void Function(CollectionCheckoutReturn link) resume,
  String? scheme,
  CollectionCheckoutReturns? returns,
}) {
  final link = parseDesktopCollectionCheckoutReturn(uri, scheme: scheme);
  if (link == null) return null;
  if (!(returns ?? CollectionCheckoutReturns.instance).deliver(link)) {
    resume(link);
  }
  return link;
}

/// A web return read from the address bar before the app started, waiting
/// for the signed-in shell to confirm it. Read once.
class PendingCollectionCheckoutReturn {
  PendingCollectionCheckoutReturn._();

  static CollectionCheckoutReturn? _pending;

  static void set(CollectionCheckoutReturn? value) => _pending = value;

  /// The pending return, cleared as it is taken.
  static CollectionCheckoutReturn? take() {
    final value = _pending;
    _pending = null;
    return value;
  }

  @visibleForTesting
  static CollectionCheckoutReturn? get debugPeek => _pending;
}
