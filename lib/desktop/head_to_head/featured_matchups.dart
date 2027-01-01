import 'package:chessever/desktop/head_to_head/versus_models.dart';

/// The famous matchups with a page of their own, `/head-to-head/<a>-vs-<b>`:
/// search engines list them, so their score and their latest games are free
/// for everyone, as the phone's matchup of the day is. Every other pair is
/// Premium.
///
/// The website's Worker serves the same list (`web_worker/head_to_head.json`);
/// `desktop_head_to_head_test.dart` holds the two together. To add a matchup,
/// add it to both.
const _players = <String, VersusSide>{
  'magnus-carlsen': VersusSide.player(
    fideId: 1503014,
    name: 'Carlsen, Magnus',
    title: 'GM',
    federation: 'NOR',
  ),
  'hikaru-nakamura': VersusSide.player(
    fideId: 2016192,
    name: 'Nakamura, Hikaru',
    title: 'GM',
    federation: 'USA',
  ),
  'fabiano-caruana': VersusSide.player(
    fideId: 2020009,
    name: 'Caruana, Fabiano',
    title: 'GM',
    federation: 'USA',
  ),
  'gukesh-dommaraju': VersusSide.player(
    fideId: 46616543,
    name: 'Gukesh D',
    title: 'GM',
    federation: 'IND',
  ),
  'praggnanandhaa': VersusSide.player(
    fideId: 25059530,
    name: 'Praggnanandhaa R',
    title: 'GM',
    federation: 'IND',
  ),
  'arjun-erigaisi': VersusSide.player(
    fideId: 35009192,
    name: 'Erigaisi Arjun',
    title: 'GM',
    federation: 'IND',
  ),
  'javokhir-sindarov': VersusSide.player(
    fideId: 14205483,
    name: 'Sindarov, Javokhir',
    title: 'GM',
    federation: 'UZB',
  ),
  'nodirbek-abdusattorov': VersusSide.player(
    fideId: 14204118,
    name: 'Abdusattorov, Nodirbek',
    title: 'GM',
    federation: 'UZB',
  ),
  'alireza-firouzja': VersusSide.player(
    fideId: 12573981,
    name: 'Firouzja, Alireza',
    title: 'GM',
    federation: 'FRA',
  ),
  'ian-nepomniachtchi': VersusSide.player(
    fideId: 4168119,
    name: 'Nepomniachtchi, Ian',
    title: 'GM',
    federation: 'RUS',
  ),
  'ding-liren': VersusSide.player(
    fideId: 8603677,
    name: 'Ding, Liren',
    title: 'GM',
    federation: 'CHN',
  ),
  'hans-niemann': VersusSide.player(
    fideId: 2093596,
    name: 'Niemann, Hans Moke',
    title: 'GM',
    federation: 'USA',
  ),
  'anish-giri': VersusSide.player(
    fideId: 24116068,
    name: 'Giri, Anish',
    title: 'GM',
    federation: 'NED',
  ),
  'wesley-so': VersusSide.player(
    fideId: 5202213,
    name: 'So, Wesley',
    title: 'GM',
    federation: 'USA',
  ),
  'levon-aronian': VersusSide.player(
    fideId: 13300474,
    name: 'Aronian, Levon',
    title: 'GM',
    federation: 'USA',
  ),
  'maxime-vachier-lagrave': VersusSide.player(
    fideId: 623539,
    name: 'Vachier-Lagrave, Maxime',
    title: 'GM',
    federation: 'FRA',
  ),
  'vincent-keymer': VersusSide.player(
    fideId: 12940690,
    name: 'Keymer, Vincent',
    title: 'GM',
    federation: 'GER',
  ),
  'jan-krzysztof-duda': VersusSide.player(
    fideId: 1170546,
    name: 'Duda, Jan-Krzysztof',
    title: 'GM',
    federation: 'POL',
  ),
  'daniil-dubov': VersusSide.player(
    fideId: 24126055,
    name: 'Dubov, Daniil',
    title: 'GM',
    federation: 'RUS',
  ),
  'vidit-gujrathi': VersusSide.player(
    fideId: 5029465,
    name: 'Vidit, Santosh Gujrathi',
    title: 'GM',
    federation: 'IND',
  ),
  'sergey-karjakin': VersusSide.player(
    fideId: 14109603,
    name: 'Karjakin, Sergey',
    title: 'GM',
    federation: 'RUS',
  ),
  'viswanathan-anand': VersusSide.player(
    fideId: 5000017,
    name: 'Anand, Viswanathan',
    title: 'GM',
    federation: 'IND',
  ),
  'vladimir-kramnik': VersusSide.player(
    fideId: 4101588,
    name: 'Kramnik, Vladimir',
    title: 'GM',
    federation: 'RUS',
  ),
  'veselin-topalov': VersusSide.player(
    fideId: 2900084,
    name: 'Topalov, Veselin',
    title: 'GM',
    federation: 'BUL',
  ),
  'garry-kasparov': VersusSide.player(
    fideId: 4100018,
    name: 'Kasparov, Garry',
    title: 'GM',
    federation: 'RUS',
  ),
  'anatoly-karpov': VersusSide.player(
    fideId: 4100026,
    name: 'Karpov, Anatoly',
    title: 'GM',
    federation: 'RUS',
  ),
  'nigel-short': VersusSide.player(
    fideId: 400025,
    name: 'Short, Nigel D',
    title: 'GM',
    federation: 'ENG',
  ),
  'boris-gelfand': VersusSide.player(
    fideId: 2805677,
    name: 'Gelfand, Boris',
    title: 'GM',
    federation: 'ISR',
  ),
  'judit-polgar': VersusSide.player(
    fideId: 700070,
    name: 'Polgar, Judit',
    title: 'GM',
    federation: 'HUN',
  ),
  'hou-yifan': VersusSide.player(
    fideId: 8602980,
    name: 'Hou, Yifan',
    title: 'GM',
    federation: 'CHN',
  ),
  'ju-wenjun': VersusSide.player(
    fideId: 8603006,
    name: 'Ju, Wenjun',
    title: 'GM',
    federation: 'CHN',
  ),
  'lei-tingjie': VersusSide.player(
    fideId: 8605114,
    name: 'Lei, Tingjie',
    title: 'GM',
    federation: 'CHN',
  ),
  'humpy-koneru': VersusSide.player(
    fideId: 5008123,
    name: 'Koneru, Humpy',
    title: 'GM',
    federation: 'IND',
  ),
  'aleksandra-goryachkina': VersusSide.player(
    fideId: 4147103,
    name: 'Goryachkina, Aleksandra',
    title: 'GM',
    federation: 'FID',
  ),
};

const _matchups = <(String, String)>[
  ('magnus-carlsen', 'hikaru-nakamura'),
  ('magnus-carlsen', 'gukesh-dommaraju'),
  ('magnus-carlsen', 'fabiano-caruana'),
  ('gukesh-dommaraju', 'javokhir-sindarov'),
  ('hikaru-nakamura', 'fabiano-caruana'),
  ('garry-kasparov', 'anatoly-karpov'),
  ('magnus-carlsen', 'hans-niemann'),
  ('magnus-carlsen', 'praggnanandhaa'),
  ('magnus-carlsen', 'alireza-firouzja'),
  ('magnus-carlsen', 'viswanathan-anand'),
  ('magnus-carlsen', 'ian-nepomniachtchi'),
  ('magnus-carlsen', 'arjun-erigaisi'),
  ('gukesh-dommaraju', 'praggnanandhaa'),
  ('gukesh-dommaraju', 'arjun-erigaisi'),
  ('gukesh-dommaraju', 'ding-liren'),
  ('magnus-carlsen', 'javokhir-sindarov'),
  ('magnus-carlsen', 'nodirbek-abdusattorov'),
  ('magnus-carlsen', 'ding-liren'),
  ('magnus-carlsen', 'levon-aronian'),
  ('magnus-carlsen', 'wesley-so'),
  ('magnus-carlsen', 'maxime-vachier-lagrave'),
  ('magnus-carlsen', 'anish-giri'),
  ('magnus-carlsen', 'vincent-keymer'),
  ('magnus-carlsen', 'sergey-karjakin'),
  ('magnus-carlsen', 'vladimir-kramnik'),
  ('magnus-carlsen', 'daniil-dubov'),
  ('magnus-carlsen', 'jan-krzysztof-duda'),
  ('magnus-carlsen', 'veselin-topalov'),
  ('hikaru-nakamura', 'alireza-firouzja'),
  ('hikaru-nakamura', 'wesley-so'),
  ('hikaru-nakamura', 'gukesh-dommaraju'),
  ('hikaru-nakamura', 'praggnanandhaa'),
  ('hikaru-nakamura', 'arjun-erigaisi'),
  ('hikaru-nakamura', 'hans-niemann'),
  ('hikaru-nakamura', 'ian-nepomniachtchi'),
  ('hikaru-nakamura', 'levon-aronian'),
  ('hikaru-nakamura', 'maxime-vachier-lagrave'),
  ('hikaru-nakamura', 'anish-giri'),
  ('hikaru-nakamura', 'vladimir-kramnik'),
  ('fabiano-caruana', 'wesley-so'),
  ('fabiano-caruana', 'levon-aronian'),
  ('fabiano-caruana', 'maxime-vachier-lagrave'),
  ('fabiano-caruana', 'anish-giri'),
  ('fabiano-caruana', 'alireza-firouzja'),
  ('fabiano-caruana', 'ian-nepomniachtchi'),
  ('fabiano-caruana', 'gukesh-dommaraju'),
  ('fabiano-caruana', 'praggnanandhaa'),
  ('fabiano-caruana', 'arjun-erigaisi'),
  ('gukesh-dommaraju', 'nodirbek-abdusattorov'),
  ('gukesh-dommaraju', 'alireza-firouzja'),
  ('gukesh-dommaraju', 'vincent-keymer'),
  ('praggnanandhaa', 'arjun-erigaisi'),
  ('praggnanandhaa', 'nodirbek-abdusattorov'),
  ('praggnanandhaa', 'vidit-gujrathi'),
  ('praggnanandhaa', 'anish-giri'),
  ('javokhir-sindarov', 'nodirbek-abdusattorov'),
  ('javokhir-sindarov', 'praggnanandhaa'),
  ('javokhir-sindarov', 'arjun-erigaisi'),
  ('alireza-firouzja', 'maxime-vachier-lagrave'),
  ('ian-nepomniachtchi', 'ding-liren'),
  ('ian-nepomniachtchi', 'maxime-vachier-lagrave'),
  ('viswanathan-anand', 'vladimir-kramnik'),
  ('viswanathan-anand', 'veselin-topalov'),
  ('viswanathan-anand', 'garry-kasparov'),
  ('viswanathan-anand', 'anatoly-karpov'),
  ('viswanathan-anand', 'boris-gelfand'),
  ('garry-kasparov', 'vladimir-kramnik'),
  ('garry-kasparov', 'veselin-topalov'),
  ('garry-kasparov', 'nigel-short'),
  ('vladimir-kramnik', 'veselin-topalov'),
  ('judit-polgar', 'viswanathan-anand'),
  ('hou-yifan', 'ju-wenjun'),
  ('ju-wenjun', 'lei-tingjie'),
  ('ju-wenjun', 'aleksandra-goryachkina'),
  ('humpy-koneru', 'ju-wenjun'),
  ('humpy-koneru', 'hou-yifan'),
];

const _root = '/head-to-head';

/// One famous matchup and its address.
class FeaturedMatchup {
  FeaturedMatchup._(String a, String b)
    : path = '$_root/$a-vs-$b',
      pair = VersusPair(_players[a]!, _players[b]!);

  final String path;
  final VersusPair pair;
}

/// In the order they are listed, the best known first.
final List<FeaturedMatchup> featuredMatchups = List.unmodifiable([
  for (final (a, b) in _matchups) FeaturedMatchup._(a, b),
]);

final _byPair = {
  for (final matchup in featuredMatchups) matchup.pair.canonicalKey: matchup,
};
final _byPath = {for (final matchup in featuredMatchups) matchup.path: matchup};

/// The famous matchup [a] and [b] are, on whichever side they stand.
FeaturedMatchup? featuredMatchupOf(VersusSide? a, VersusSide? b) =>
    a == null || b == null ? null : _byPair[VersusPair(a, b).canonicalKey];

/// The matchup a Head to Head address names; null for the page itself and
/// for an address nobody has.
FeaturedMatchup? featuredMatchupAt(Uri uri) => _byPath[_normal(uri)];

/// Whether [uri] is Head to Head: the page, one of its matchups, or one of
/// the addresses it had before (`/app/head-to-head`, the phone's
/// `/app/versus`, and their old Countries).
bool isHeadToHeadLocation(Uri uri) {
  final path = _normal(uri);
  return path == _root || _byPath.containsKey(path);
}

String _normal(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.firstOrNull == 'app') segments.removeAt(0);
  if (segments.firstOrNull == 'versus') segments[0] = 'head-to-head';
  if (segments.length == 2 &&
      const {'players', 'countries'}.contains(segments[1])) {
    segments.removeLast();
  }
  return '/${segments.join('/')}';
}

/// The address of Head to Head with these two players on it.
String headToHeadPath(VersusSide? a, VersusSide? b) =>
    featuredMatchupOf(a, b)?.path ?? _root;
