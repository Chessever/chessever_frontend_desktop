// The opening hierarchy the phone's Opening filter browses
// (chessever-frontend `lib/widgets/game_filter/eco_filter_dropdown.dart`:
// `EcoBrowseNode`, `buildEcoBrowseTree`, `ecoFilterBrowseTree`), kept here as
// a pure model so desktop opening pickers browse the same tree. It is built
// from [browseOpeningSuggestions] over the bundled ECO catalogue; there is no
// second opening dataset.
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:flutter/foundation.dart';

/// Shared opening hierarchy used by the filter and collection catalog.
class EcoBrowseNode {
  EcoBrowseNode({
    required this.suggestion,
    required this.depth,
    required this.ancestorIds,
  });

  final OpeningSearchSuggestion suggestion;
  final int depth;
  final List<String> ancestorIds;
  final List<EcoBrowseNode> children = <EcoBrowseNode>[];
}

Map<String, List<EcoBrowseNode>> buildEcoBrowseTree(
  List<OpeningSearchSuggestion> suggestions,
) {
  final grouped = <String, List<OpeningSearchSuggestion>>{};
  for (final suggestion in suggestions) {
    final category = suggestion.filter.categoryLetter;
    if (category != null) {
      grouped.putIfAbsent(category, () => []).add(suggestion);
    }
  }

  final result = <String, List<EcoBrowseNode>>{};
  for (final entry in grouped.entries) {
    final nodesById = <String, EcoBrowseNode>{};
    final parentById = <String, OpeningSearchSuggestion?>{};
    final unique = <_BrowseFacts>[];
    final seenIds = <String>{};
    for (final suggestion in entry.value) {
      if (seenIds.add(suggestion.id)) unique.add(_BrowseFacts(suggestion));
    }
    // Only a family can be a parent; the order among them is kept, so ties
    // still go to the first one met.
    final families = [
      for (final facts in unique)
        if (facts.isFamily) facts,
    ];

    for (final child in unique) {
      final suggestion = child.suggestion;
      _BrowseFacts? nearestParent;
      for (final candidate in families) {
        if (candidate.suggestion.id == suggestion.id) continue;
        if (candidate.codeCount <= child.codeCount ||
            !child.codes.every(candidate.codeSet.contains)) {
          continue;
        }
        if (child.isFamily && !_moveCompatible(candidate, child)) continue;
        if (nearestParent == null ||
            _compareParentCandidates(candidate, nearestParent, child: child) <
                0) {
          nearestParent = candidate;
        }
      }
      parentById[suggestion.id] = nearestParent?.suggestion;
    }

    List<String> ancestorsFor(OpeningSearchSuggestion suggestion) {
      final ancestors = <String>[];
      var parent = parentById[suggestion.id];
      final visited = <String>{suggestion.id};
      while (parent != null && visited.add(parent.id)) {
        ancestors.insert(0, parent.id);
        parent = parentById[parent.id];
      }
      return ancestors;
    }

    final factsById = <String, _BrowseFacts>{
      for (final facts in unique) facts.suggestion.id: facts,
    };
    for (final facts in unique) {
      final ancestors = ancestorsFor(facts.suggestion);
      nodesById[facts.suggestion.id] = EcoBrowseNode(
        suggestion: facts.suggestion,
        depth: ancestors.length,
        ancestorIds: ancestors,
      );
    }

    final roots = <EcoBrowseNode>[];
    for (final facts in unique) {
      final node = nodesById[facts.suggestion.id]!;
      final parent = parentById[facts.suggestion.id];
      if (parent == null) {
        roots.add(node);
      } else {
        nodesById[parent.id]?.children.add(node);
      }
    }
    _sortBrowseNodes(roots, factsById);
    result[entry.key] = roots;
  }
  return result;
}

/// What the tree's rules read of one suggestion, looked up once: every
/// [GameEcoFilter] getter behind them scans the ECO families again, and the
/// parent search and the sort ask them thousands of times.
class _BrowseFacts {
  _BrowseFacts(this.suggestion)
    : isFamily = suggestion.isFamily,
      codes = suggestion.filter.exactEcoCodes,
      start = _rangeNumber(suggestion, start: true),
      end = _rangeNumber(suggestion, start: false),
      title = suggestion.fullTitle.toLowerCase() {
    codeSet = codes.toSet();
  }

  final OpeningSearchSuggestion suggestion;
  final bool isFamily;
  final List<String> codes;
  late final Set<String> codeSet;
  final int start;
  final int end;
  final String title;

  int get codeCount => codes.length;
  List<String> get movePath => suggestion.movePath;

  static int _rangeNumber(
    OpeningSearchSuggestion suggestion, {
    required bool start,
  }) {
    final family = EcoOpenings.getFamily(suggestion.filter.code);
    final code =
        (start ? family?.rangeStart : family?.rangeEnd) ??
        suggestion.filter.code!;
    return int.parse(code.substring(1));
  }
}

bool _moveCompatible(_BrowseFacts candidate, _BrowseFacts child) =>
    candidate.movePath.isEmpty ||
    child.movePath.isEmpty ||
    EcoOpenings.isMovePrefix(candidate.movePath, child.movePath);

int _compareParentCandidates(
  _BrowseFacts left,
  _BrowseFacts right, {
  required _BrowseFacts child,
}) {
  final leftCompatible = _moveCompatible(left, child);
  final rightCompatible = _moveCompatible(right, child);
  if (leftCompatible != rightCompatible) return leftCompatible ? -1 : 1;
  final scopeSize = left.codeCount.compareTo(right.codeCount);
  final moveDepth = right.movePath.length.compareTo(left.movePath.length);
  if (child.isFamily) {
    if (scopeSize != 0) return scopeSize;
    if (moveDepth != 0) return moveDepth;
  } else {
    if (moveDepth != 0) return moveDepth;
    if (scopeSize != 0) return scopeSize;
  }
  return _compareBrowseSuggestions(left, right);
}

void _sortBrowseNodes(
  List<EcoBrowseNode> nodes,
  Map<String, _BrowseFacts> factsById,
) {
  nodes.sort(
    (left, right) => _compareBrowseSuggestions(
      factsById[left.suggestion.id]!,
      factsById[right.suggestion.id]!,
    ),
  );
  for (final node in nodes) {
    _sortBrowseNodes(node.children, factsById);
  }
}

int _compareBrowseSuggestions(_BrowseFacts left, _BrowseFacts right) {
  final start = left.start.compareTo(right.start);
  if (start != 0) return start;
  if (left.isFamily != right.isFamily) return left.isFamily ? -1 : 1;
  if (left.isFamily && right.isFamily) {
    final widerFirst = right.codeCount.compareTo(left.codeCount);
    if (widerFirst != 0) return widerFirst;
  }
  final end = left.end.compareTo(right.end);
  if (end != 0) return end;
  final name = left.title.compareTo(right.title);
  if (name != 0) return name;
  return left.suggestion.id.compareTo(right.suggestion.id);
}

/// The Opening dropdown's browse tree, one per app session for each
/// variant ([exactCodesOnly] leaves the families out). The catalog it is
/// built from never changes, so no popup pays for it twice; the first
/// popup to need it either finds it warmed ([warmEcoFilterBrowseTree]) or
/// builds it there and then.
Map<String, List<EcoBrowseNode>> ecoFilterBrowseTree({
  bool exactCodesOnly = false,
}) => _ecoFilterTrees[exactCodesOnly] ??= _ecoFilterTree(exactCodesOnly);

final Map<bool, Map<String, List<EcoBrowseNode>>> _ecoFilterTrees = {};
final Map<bool, Future<void>> _ecoFilterTreeWarmups = {};

Map<String, List<EcoBrowseNode>> _ecoFilterTree(bool exactCodesOnly) {
  final suggestions = browseOpeningSuggestions();
  return buildEcoBrowseTree(
    exactCodesOnly
        ? suggestions.where((s) => !s.isFamily).toList(growable: false)
        : suggestions,
  );
}

/// Builds [ecoFilterBrowseTree] on a background isolate, once per session,
/// so expanding Opening never stalls a frame. A no-op once it is built or
/// building; on the web (no isolates) the tree is built when first opened.
Future<void> warmEcoFilterBrowseTree({bool exactCodesOnly = false}) {
  if (kIsWeb || _ecoFilterTrees.containsKey(exactCodesOnly)) {
    return Future.value();
  }
  return _ecoFilterTreeWarmups[exactCodesOnly] ??= compute(
    _ecoFilterTree,
    exactCodesOnly,
    debugLabel: 'ECO browse tree',
  ).then<void>(
    (tree) => _ecoFilterTrees.putIfAbsent(exactCodesOnly, () => tree),
    // A failed warm-up only means the first picker builds the tree itself.
    onError: (Object _) => _ecoFilterTreeWarmups.remove(exactCodesOnly),
  );
}
