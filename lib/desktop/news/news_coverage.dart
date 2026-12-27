import 'news_models.dart';

// Only collapse high-confidence result recaps. A shared event, players or
// publication date alone also describes previews, interviews and analysis.
final _punctuation = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _angle = RegExp(
  r'\b(analysis|analy[sz]ed|annotated|interview|preview|opinion|reaction|explained|how|why|highlights|puzzle|lessons|commentary|predictions?)\b',
);
final _result = RegExp(
  r'\b(wins?|won|beats?|defeats?|eliminates?|reaches|reach|advances?|qualif(?:y|ies)|clinches?)\b',
);
final _advance = RegExp(
  r'^(.+?) and (.+?) (?:reach|advance to|qualify for) (?:the )?(.+?) (quarterfinals|semifinals|finals)$',
);
final _wins = RegExp(
  r'^(\S+) (?:beats|defeats|eliminates|ousts) \S+ (?:and )?(\S+) '
  r'(?:beats|defeats|eliminates|ousts) \S+ (?:the )?(.+?) '
  r'(playoffs|quarterfinals|semifinals|finals) (?:are )?set$',
);

String _clean(String s) => s
    .toLowerCase()
    .replaceAll(_punctuation, ' ')
    .trim()
    .replaceAll('semi finals', 'semifinals')
    .replaceAll('quarter finals', 'quarterfinals');

String? _headline(FeedNews article) {
  if (article.groupArticleCount > 1 ||
      article.publisher.isAuxiliary ||
      article.title.contains('?')) {
    return null;
  }
  final title = _clean(article.title)
      .replaceFirst(RegExp(r'\b(?:defeats|beats|downs)\b'), 'beats')
      .replaceFirst(
        RegExp(r'\b(?:advances to|qualifies for|reaches) (?:the )?'),
        'reaches ',
      )
      .replaceFirst(RegExp(r'\b(?:wins|claims|clinches) (?:the )?'), 'wins ');
  return title.length >= 24 &&
          !_angle.hasMatch('$title ${_clean(article.summary)}') &&
          _result.hasMatch(title)
      ? title
      : null;
}

bool _sameResult(String a, String b, String summary) {
  if (a == b) return true;
  // Two winners can be named by first or last name in a shorter
  // headline. Require both complete names in the other outlet's lead.
  final advance = _advance.firstMatch(a);
  if (advance == null) return false;
  final event = advance[3]!;
  if (event.split(' ').length < 2) return false;
  final stage = advance[4]!;
  final first = advance[1]!, second = advance[2]!;
  final lead = ' ${_clean(summary)} ';
  if (!lead.contains(' $first ') || !lead.contains(' $second ')) return false;
  final wins = _wins.firstMatch(b);
  if (wins == null ||
      wins[3] != event ||
      (wins[4] != stage && !(stage == 'semifinals' && wins[4] == 'playoffs'))) {
    return false;
  }
  bool refers(String name, String short) =>
      name == short || name.split(' ').contains(short);
  return (refers(first, wins[1]!) && refers(second, wins[2]!)) ||
      (refers(first, wins[2]!) && refers(second, wins[1]!));
}

/// Partner key -> original. Called before filtering, across all loaded pages.
Map<String, FeedNews> coverageParents(List<FeedNews> articles) {
  final titles = <FeedNews, String>{
    for (final article in articles)
      if (_headline(article) case final title?) article: title,
  };
  final originals =
      titles.keys.where((a) => a.publisher == NewsPublisher.chessever).toList();
  final parents = <String, FeedNews>{};
  for (final partner in titles.keys.where((a) => a.publisher.isPartner)) {
    final candidates =
        originals
            .where(
              (own) =>
                  own.publishedAt.difference(partner.publishedAt).abs() <=
                      const Duration(hours: 18) &&
                  (_sameResult(
                        titles[own]!,
                        titles[partner]!,
                        partner.summary,
                      ) ||
                      _sameResult(titles[partner]!, titles[own]!, own.summary)),
            )
            .take(2)
            .toList();
    if (candidates.length == 1) parents[partner.key] = candidates.single;
  }
  return parents;
}
