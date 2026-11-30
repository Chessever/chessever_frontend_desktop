/// Who may copy a collection's games and who may save them (Trello #1457
/// item 5, `docs/collections-marketplace/CONTRACT.md` §8).
///
/// The server sends `copyRules` (with its defaults filled in) and, for this
/// viewer, `canCopy` and `canSave` on every collection detail. The app acts
/// on `canCopy` and `canSave` alone: the rules are shown, never evaluated
/// here. A missing or null verdict is false, which is what every collection
/// board did before the rules existed.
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

  /// The default for both actions when a collection names none: buyers
  /// only, so a purchase keeps what it paid for and nothing else changes.
  static const CollectionActionGroups buyersOnly = CollectionActionGroups(
    free: false,
    premium: false,
    buyers: true,
  );

  /// [raw] read over [fallback]: a missing or unreadable flag keeps the
  /// fallback's value.
  static CollectionActionGroups parse(
    Object? raw, {
    CollectionActionGroups fallback = buyersOnly,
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

/// `copyRules`: who may copy (Copy PGN, share or export the PGN) and who may
/// save (like, save to Library) a collection's games.
@immutable
class CollectionCopyRules {
  const CollectionCopyRules({required this.copy, required this.save});

  final CollectionActionGroups copy;
  final CollectionActionGroups save;

  /// What a collection without rules means (CONTRACT §8, Storage).
  static const CollectionCopyRules defaults = CollectionCopyRules(
    copy: CollectionActionGroups.buyersOnly,
    save: CollectionActionGroups.buyersOnly,
  );

  /// Null when the server sent no rules (an older gamebase); a partial
  /// object is completed from [defaults].
  static CollectionCopyRules? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return CollectionCopyRules(
      copy: CollectionActionGroups.parse(raw['copy']),
      save: CollectionActionGroups.parse(raw['save']),
    );
  }

  Map<String, Object> toJson() => {
    'copy': copy.toJson(),
    'save': save.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is CollectionCopyRules && other.copy == copy && other.save == save;

  @override
  int get hashCode => Object.hash(copy, save);
}

/// A viewer verdict from the server: only an explicit `true` allows.
/// `false`, null (the check was unavailable) and a missing field all keep
/// the action off, as before the rules existed.
bool collectionViewerVerdict(Object? raw) => raw == true;
