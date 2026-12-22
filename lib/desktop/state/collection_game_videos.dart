/// The analysis videos a published collection carries, as the board plays them.
///
/// A video's address arrives only with the entitled games response, beside
/// the PGN. It travels with the board tab, keyed by collection game id, so no
/// lookup is ever made for a collection game and nothing about it leaves the
/// device. What the reader may see is judged again whenever the account or
/// the membership changes ([CollectionGameVideos.videoFor]).
library;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/desktop/state/desktop_window_role.dart';
import 'package:chessever/repository/gamebase/collections/collections_models.dart';
import 'package:chessever/utils/youtube_video.dart';

/// Who is reading right now, as far as a collection's videos care.
typedef CollectionVideoViewer = ({String? accountId, bool premium});

/// The live viewer. In a detached board window whose main window signed out
/// or switched accounts, nobody: that window's own session is superseded.
final collectionVideoViewerProvider = Provider<CollectionVideoViewer>((ref) {
  final accountId = ref.watch(
    desktopEntitlementProvider.select(
      (e) => e.hasPermanentAccount ? e.accountId : null,
    ),
  );
  final membership = ref.watch(desktopPremiumAccessProvider);
  final rewarded = kIsWeb && ref.watch(verifiedCollectionPassProvider) != null;
  final superseded =
      ref.watch(desktopWindowRoleProvider) == DesktopWindowRole.detached &&
      ref.watch(desktopAccountIdentityProvider.select((i) => i.staleSession));
  if (superseded) return (accountId: null, premium: false);
  return (
    accountId: accountId,
    // Only a known "not Premium" closes what the server opened. A check that
    // is running or could not finish does not, as on the collection's page.
    premium: rewarded || membership != DesktopAccess.premiumRequired,
  );
});

/// The author's video for one game of a collection.
@immutable
class CollectionGameVideo {
  const CollectionGameVideo({
    required this.gameId,
    required this.url,
    required this.author,
  });

  final String gameId;

  /// A YouTube address with its playback settings, normalized.
  final String url;
  final String author;

  /// Null unless [card] came with its PGN (the entitled response) and a
  /// YouTube address: a public preview card never supplies a video.
  static CollectionGameVideo? fromCard(CollectionGameCard card) {
    if (card.pgn?.trim().isNotEmpty != true) return null;
    return _parse(card.id, card.videoUrl, card.annotator);
  }

  static CollectionGameVideo? _parse(
    String gameId,
    Object? url,
    Object? author,
  ) {
    if (gameId.isEmpty || url is! String) return null;
    try {
      final name = author is String ? author.trim() : '';
      final label = name.isEmpty ? 'Video analysis' : name;
      return CollectionGameVideo(
        gameId: gameId,
        url: YoutubeVideo.parse(url).url.toString(),
        author: label.length > 100 ? label.substring(0, 100) : label,
      );
    } on FormatException {
      return null;
    }
  }

  /// Names the game, so a choice made on one game never selects another's.
  String get streamId => 'collection-video:$gameId';

  /// The stream in the shape the video panel reads.
  Map<String, dynamic> toStream() => {
    'id': streamId,
    'kind': 'analysis',
    'provider': 'youtube',
    'sourceId': YoutubeVideo.parse(url).id,
    'url': url,
    'label': author,
    'authorName': author,
  };

  @override
  bool operator ==(Object other) =>
      other is CollectionGameVideo &&
      other.gameId == gameId &&
      other.url == url &&
      other.author == author;

  @override
  int get hashCode => Object.hash(gameId, url, author);
}

/// Every video of the games a board tab can step through, with what opened
/// them.
@immutable
class CollectionGameVideos {
  const CollectionGameVideos({
    required this.byGameId,
    this.public = false,
    this.accountId,
    this.needsPremium = false,
  });

  final Map<String, CollectionGameVideo> byGameId;

  /// The collection is free to everyone, signed in or not.
  final bool public;

  /// The account the server answered. No other account sees the videos.
  final String? accountId;

  /// A Premium membership (or the browser's ad pass) is what opened the
  /// collection, so the videos go when it does. False for a buyer, and for
  /// an account the server lets in without Premium, such as the author.
  final bool needsPremium;

  /// The videos of [games] among [gameIds], or null when there are none.
  /// [owned] says this account bought [collection].
  static CollectionGameVideos? of(
    Iterable<CollectionGameCard> games, {
    required Set<String> gameIds,
    required Collection collection,
    required CollectionVideoViewer viewer,
    required bool owned,
  }) {
    final videos = <String, CollectionGameVideo>{};
    for (final card in games) {
      if (!gameIds.contains(card.id)) continue;
      final video = CollectionGameVideo.fromCard(card);
      if (video != null) videos[card.id] = video;
    }
    if (videos.isEmpty) return null;
    return CollectionGameVideos(
      byGameId: Map.unmodifiable(videos),
      public: collection.mode == CollectionMode.free,
      accountId: viewer.accountId,
      needsPremium: !owned && collection.mode.premiumReads && viewer.premium,
    );
  }

  /// The video of the game [id] if [viewer] may still watch it.
  CollectionGameVideo? videoFor(String? id, CollectionVideoViewer viewer) {
    if (id == null) return null;
    if (!public) {
      if (accountId == null || viewer.accountId != accountId) return null;
      if (needsPremium && !viewer.premium) return null;
    }
    return byGameId[id];
  }

  Map<String, Object?> toJson() => {
    'public': public,
    'accountId': accountId,
    'needsPremium': needsPremium,
    'games': {
      for (final video in byGameId.values)
        video.gameId: {'url': video.url, 'author': video.author},
    },
  };

  static CollectionGameVideos? fromJson(Object? json) {
    if (json is! Map || json['games'] is! Map) return null;
    final videos = <String, CollectionGameVideo>{};
    (json['games'] as Map).forEach((id, raw) {
      if (id is! String || raw is! Map) return;
      final video = CollectionGameVideo._parse(id, raw['url'], raw['author']);
      if (video != null) videos[id] = video;
    });
    if (videos.isEmpty) return null;
    final accountId = json['accountId'];
    return CollectionGameVideos(
      byGameId: Map.unmodifiable(videos),
      public: json['public'] == true,
      accountId: accountId is String ? accountId : null,
      // Anything but an explicit "no" keeps the stricter rule.
      needsPremium: json['needsPremium'] != false,
    );
  }
}
