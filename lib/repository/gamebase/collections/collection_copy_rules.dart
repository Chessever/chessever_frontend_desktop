/// Who may copy a collection's games and who may save them (Trello #1457
/// item 5, `docs/collections-marketplace/CONTRACT.md` §8).
///
/// The server sends `copyRules` (with its defaults filled in) and, for this
/// viewer, `canCopy` and `canSave` on every collection detail. The app acts
/// on the server's verdicts folded through the §12 top switch (see below):
/// the copy and save groups themselves are shown, never evaluated here to
/// decide who this reader is. A missing or null verdict is false, which is
/// what every collection board did before the rules existed.
///
/// `copyRules.access` is the top switch (restricted unless the owner opened
/// it), and an open collection may decide per game (`scope: perGame`,
/// `metadata.gameAccess`). The server folds all of it into `canCopy`,
/// `canSave` and each game card's `copy`, and the client still fails closed
/// locally: the one effective gate is `Collection.effectiveCanCopy` /
/// `effectiveCanSave` plus `collectionGameCopyLevel` (`collections_models.dart`),
/// so an older server that answers `canCopy: true` with no (or a restricted)
/// `access` never opens a copy here.
///
/// CONTRACT §10 adds **what** a copy holds: the copy level, per collection
/// (`copyRules.analysis`) and per game (the game card's `copy`, or the PGN
/// route's `X-Collection-Copy` header).
library;

import 'package:flutter/foundation.dart';

/// The three reader groups one action is allowed for. A reader may be in
/// several groups; any group that allows the action allows it.
@immutable
class CollectionActionGroups {
  const CollectionActionGroups({
    required this.free,
    required this.premium,
    required this.buyers,
  });

  /// Signed-in readers who can read the collection, without Premium.
  final bool free;

  /// Premium members (a rewarded session counts as free).
  final bool premium;

  /// Readers who own the collection.
  final bool buyers;

  /// Buyers only: an author's explicit choice, never a default. A book
  /// with no stored rules must not send this out as if it were chosen.
  static const CollectionActionGroups buyersOnly = CollectionActionGroups(
    free: false,
    premium: false,
    buyers: true,
  );

  /// Nobody: the default for both actions when a collection names none.
  /// A new or rule-less book sends no permissive groups; the owner opens
  /// the PGN and names who may copy or save it.
  static const CollectionActionGroups nobody = CollectionActionGroups(
    free: false,
    premium: false,
    buyers: false,
  );

  /// [raw] read over [fallback]: a missing or unreadable flag keeps the
  /// fallback's value.
  static CollectionActionGroups parse(
    Object? raw, {
    CollectionActionGroups fallback = nobody,
  }) {
    if (raw is! Map) return fallback;
    bool read(String key, bool otherwise) {
      final value = raw[key];
      return value is bool ? value : otherwise;
    }

    return CollectionActionGroups(
      free: read('free', fallback.free),
      premium: read('premium', fallback.premium),
      buyers: read('buyers', fallback.buyers),
    );
  }

  Map<String, bool> toJson() => {
    'free': free,
    'premium': premium,
    'buyers': buyers,
  };

  @override
  bool operator ==(Object other) =>
      other is CollectionActionGroups &&
      other.free == free &&
      other.premium == premium &&
      other.buyers == buyers;

  @override
  int get hashCode => Object.hash(free, premium, buyers);
}

/// What a copy of a collection game carries (CONTRACT §10): Copy PGN,
/// share, export, the saved and the liked copy.
enum CollectionCopyLevel {
  /// The game as published: moves, comments, variations, NAGs.
  full,

  /// The headers and the main line only.
  moves,

  /// Nothing: copy and save are off for this game for every reader.
  none;

  /// The wire value (`"full"`, `"moves"`, `"none"`), or null for a missing
  /// or unknown one.
  static CollectionCopyLevel? tryParse(Object? raw) {
    if (raw is! String) return null;
    return switch (raw.trim().toLowerCase()) {
      'full' => full,
      'moves' => moves,
      'none' => none,
      _ => null,
    };
  }

  String get wireName => name;
}

/// The HTTP header `GET /:slug/games/:id/pgn` answers with (CONTRACT §10.1).
const String collectionCopyLevelHeader = 'X-Collection-Copy';

/// A game's effective copy level: its own answer (the card's `copy`, else
/// the PGN route's header), else the collection's `analysis`, else `full`,
/// which is what an older server means.
CollectionCopyLevel resolveCollectionCopyLevel({
  Object? game,
  CollectionCopyLevel? collection,
}) =>
    CollectionCopyLevel.tryParse(game) ??
    collection ??
    CollectionCopyLevel.full;

/// Whether a collection's PGN may leave ChessEver at all (Berkay,
/// 2026-12-09): the top switch of `copyRules`. Every collection is
/// restricted by default; only its owner or a superadmin opens it, and the
/// server enforces it.
enum CollectionPgnAccess {
  /// Nobody but the owner copies, exports or saves the games.
  restricted,

  /// [CollectionCopyRules.scope] decides who may.
  open;

  /// `"open"` only; anything else (missing, null, unknown) is [restricted],
  /// so a damaged value fails closed.
  static CollectionPgnAccess parse(Object? raw) =>
      raw is String && raw.trim().toLowerCase() == 'open' ? open : restricted;

  String get wireName => name;
}

/// Where an open collection decides who may copy: the whole book at once
/// (the copy groups), or each game ([CollectionGameAccess]).
enum CollectionCopyScope {
  collection,
  perGame;

  /// `"perGame"` (the canonical writer value, [wireName]) only; anything
  /// else is [collection]. The read is case-insensitive, like the other
  /// wire values here; writers always send [wireName] exactly.
  static CollectionCopyScope parse(Object? raw) =>
      raw is String && raw.trim().toLowerCase() == 'pergame'
          ? perGame
          : collection;

  String get wireName => name;
}

/// Who may copy one game when an open collection decides per game
/// (`metadata.gameAccess`). A game with no entry is [restricted].
enum CollectionGameAccess {
  restricted,

  /// Readers who own the collection.
  buyers,

  /// Every reader who can read the book.
  everyone;

  /// The wire value, or null for a missing or unknown one. The read is
  /// case-insensitive, like the other wire values here; writers always
  /// send [wireName] exactly.
  static CollectionGameAccess? tryParse(Object? raw) {
    if (raw is! String) return null;
    return switch (raw.trim().toLowerCase()) {
      'restricted' => restricted,
      'buyers' => buyers,
      'everyone' => everyone,
      _ => null,
    };
  }

  String get wireName => name;
}

/// `copyRules`: whether the PGN may leave at all ([access]), who may copy
/// (Copy PGN, share or export the PGN) and who may save (like, save to
/// Library) a collection's games, and what a copy holds.
@immutable
class CollectionCopyRules {
  const CollectionCopyRules({
    required this.copy,
    required this.save,
    this.analysis = CollectionCopyLevel.full,
    this.access = CollectionPgnAccess.restricted,
    this.scope = CollectionCopyScope.collection,
  });

  /// Who may copy when [access] is open and [scope] is the collection.
  final CollectionActionGroups copy;

  /// Who may save. The server never lets a reader save more than they may
  /// copy.
  final CollectionActionGroups save;

  /// The collection's copy level, `full` or `moves` (CONTRACT §10). `none`
  /// is not a collection level, so it and any unknown value read as `full`.
  final CollectionCopyLevel analysis;

  /// The top switch. Missing or unknown on the wire: restricted.
  final CollectionPgnAccess access;

  /// Only meaningful while [access] is open. Kept as stored otherwise.
  final CollectionCopyScope scope;

  bool get isOpen => access == CollectionPgnAccess.open;

  /// Open, and each game says who may copy it (`metadata.gameAccess`).
  bool get isPerGame => isOpen && scope == CollectionCopyScope.perGame;

  /// What a collection without rules means: restricted access and nobody
  /// in either group. The PGN stays in ChessEver until the owner opens it
  /// and names who may copy or save; no default here may permit anyone.
  static const CollectionCopyRules defaults = CollectionCopyRules(
    copy: CollectionActionGroups.nobody,
    save: CollectionActionGroups.nobody,
  );

  /// Null when the server sent no rules (an older gamebase); a partial
  /// object is completed from [defaults], with a missing [access] read as
  /// restricted.
  static CollectionCopyRules? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final analysis = CollectionCopyLevel.tryParse(raw['analysis']);
    return CollectionCopyRules(
      copy: CollectionActionGroups.parse(raw['copy']),
      save: CollectionActionGroups.parse(raw['save']),
      analysis:
          analysis == CollectionCopyLevel.moves
              ? CollectionCopyLevel.moves
              : CollectionCopyLevel.full,
      access: CollectionPgnAccess.parse(raw['access']),
      scope: CollectionCopyScope.parse(raw['scope']),
    );
  }

  CollectionCopyRules copyWith({
    CollectionActionGroups? copy,
    CollectionActionGroups? save,
    CollectionCopyLevel? analysis,
    CollectionPgnAccess? access,
    CollectionCopyScope? scope,
  }) => CollectionCopyRules(
    copy: copy ?? this.copy,
    save: save ?? this.save,
    analysis: analysis ?? this.analysis,
    access: access ?? this.access,
    scope: scope ?? this.scope,
  );

  Map<String, Object> toJson() => {
    'copy': copy.toJson(),
    'save': save.toJson(),
    'analysis': analysis.wireName,
    'access': access.wireName,
    'scope': scope.wireName,
  };

  @override
  bool operator ==(Object other) =>
      other is CollectionCopyRules &&
      other.copy == copy &&
      other.save == save &&
      other.analysis == analysis &&
      other.access == access &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(copy, save, analysis, access, scope);
}

/// A viewer verdict from the server: only an explicit `true` allows.
/// `false`, null (the check was unavailable) and a missing field all keep
/// the action off, as before the rules existed.
bool collectionViewerVerdict(Object? raw) => raw == true;
