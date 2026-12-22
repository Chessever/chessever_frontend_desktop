@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/reports/missed_chance_topic.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Live verification matrix for Trello #1535 (Reports search and filters).
///
/// Compares the desktop client's query path (address codec, RPC parameters,
/// `ReportsRepository.fetchPage` and its cursor) with ground-truth SQL on
/// production that is written independently of the RPC: it reads `games`,
/// `tours` and `group_broadcasts` only, never `report_search` or the RPC's
/// helpers, and folds text with its own SQL written from contract §3.1. The
/// fold step checks that SQL fold and production's `report_search_fold`
/// against `test/fixtures/report_search_fold.json`.
///
/// Skipped unless `REPORTS_MATRIX=1` and `SUPABASE_ACCESS_TOKEN` are set (the
/// token is read from the process environment, never written or printed).
/// SQL goes through the Management API's read-only endpoint, every statement
/// under a statement timeout.
///
///   REPORTS_MATRIX=1 REPORTS_MATRIX_SCOPE=all flutter test \
///     test/desktop/reports_search_matrix_live_test.dart
///
/// Scopes (comma-separated): `singles`, `pairs`, `higher`, `edges`, `fold`,
/// `smoke`, or `all` (default: every scope but `smoke`).
///
/// Every case runs at limit 30 (the app's page size) through the client path,
/// and again at limit 7 through the raw RPC when its ground truth has at most
/// 2000 rows (tie-day and undated cases always). Each case skipped at 7 is
/// logged. Results: `/tmp/reports_search_matrix_result.json`.
///
/// Other switches: `REPORTS_MATRIX_WORKERS` (default 8),
/// `REPORTS_MATRIX_CLIENT_PATH=0` (raw RPC at 30 instead of the client path),
/// `REPORTS_MATRIX_RESULT=<path>` (another result file),
/// `REPORTS_MATRIX_PLAN_ONLY=1` (setup, ground truth and the schedule with
/// its time estimate; no walks),
/// `REPORTS_MATRIX_REUSE_LEGACY=1` (reuse today's cached legacy-draw ids; the
/// ground truth re-applies the full report predicate to them anyway).
void main() {
  final enabled = Platform.environment['REPORTS_MATRIX'] == '1';
  test(
    'desktop Reports query matches production ground truth across the matrix',
    () async => _runMatrix(),
    timeout: const Timeout(Duration(hours: 4)),
    skip: enabled ? false : 'set REPORTS_MATRIX=1 to run against production',
  );
}

const _projectRef = 'oelbsuggrzyqwzmvidju';
String get _resultPath =>
    Platform.environment['REPORTS_MATRIX_RESULT'] ??
    '/tmp/reports_search_matrix_result.json';
const _fixturePath = 'test/fixtures/report_search_fold.json';

/// The app's page size, and the small page that exercises many boundaries.
const int _pageLimit = kReportsPageSize;
const int _smallLimit = 7;

/// Cases with more ground-truth rows than this run at [_smallLimit] only when
/// marked: a full walk at 7 is ~12k requests.
const int _smallLimitMaxTruth = 2000;

/// The client path downloads every row with its PGN, so it walks cases up
/// to this size; larger ones walk the RPC with the client's own parameters,
/// reading ids only, to keep the load on production small.
const int _clientPathMaxTruth = 3000;

/// Batch ground truth returns the ids of cases up to this size (count and
/// md5 always); a failing case re-reads its full id list.
const int _batchIdsMax = 20000;

const int _carlsenFideId = 1503014;

/// A word no report holds: only ever a single (its walk is the full scan).
const String _noMatchWord = 'zzzznoresult';

// ------------------------------------------------------------------ SQL I/O

Map<String, String> _envFile() {
  final file = File('.env.example');
  final map = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final eq = trimmed.indexOf('=');
    if (eq <= 0) continue;
    map[trimmed.substring(0, eq).trim()] = trimmed.substring(eq + 1).trim();
  }
  return map;
}

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";

String _sqlList(Iterable<String> values) => values.map(_sqlString).join(',');

/// Runs [sql] on the Management API's read-only endpoint under a statement
/// timeout and returns the last statement's rows.
Future<List<Map<String, dynamic>>> _sqlRows(
  http.Client client,
  String token,
  String sql, {
  Duration timeout = const Duration(minutes: 3),
}) async {
  final statementTimeout = timeout.inSeconds < 60 ? 30 : timeout.inSeconds - 15;
  // The API's edge gives up on a request after about 100 s (HTTP 524) and
  // can answer a busy moment with another 5xx: retry those with a pause.
  for (var attempt = 1; ; attempt++) {
    try {
      return await _sqlRowsOnce(client, token, sql, statementTimeout, timeout);
    } on _SqlGatewayError catch (error) {
      if (attempt >= 3) rethrow;
      stdout.writeln('  sql retry $attempt after ${error.status}');
      await Future<void>.delayed(Duration(seconds: 5 * attempt));
    }
  }
}

class _SqlGatewayError extends StateError {
  _SqlGatewayError(this.status, String message) : super(message);
  final int status;
}

Future<List<Map<String, dynamic>>> _sqlRowsOnce(
  http.Client client,
  String token,
  String sql,
  int statementTimeout,
  Duration timeout,
) async {
  final response = await client
      .post(
        Uri.parse(
          'https://api.supabase.com/v1/projects/$_projectRef/database/query/read-only',
        ),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'query': "set statement_timeout = '${statementTimeout}s';\n$sql",
        }),
      )
      .timeout(timeout + const Duration(seconds: 30));
  if (response.statusCode < 200 || response.statusCode >= 300) {
    final message =
        'Management SQL failed (${response.statusCode}): '
        '${response.body.length > 400 ? response.body.substring(0, 400) : response.body}';
    if (response.statusCode >= 500) {
      throw _SqlGatewayError(response.statusCode, message);
    }
    throw StateError(message);
  }
  final decoded = jsonDecode(response.body);
  if (decoded is! List) return const [];
  return [
    for (final row in decoded)
      if (row is Map) row.cast<String, dynamic>(),
  ];
}

Future<Map<String, dynamic>> _sqlQuery(
  http.Client client,
  String token,
  String sql, {
  Duration timeout = const Duration(minutes: 3),
}) async {
  final rows = await _sqlRows(client, token, sql, timeout: timeout);
  return rows.isEmpty ? <String, dynamic>{} : rows.first;
}

// ------------------------------------------------- Independent SQL helpers

/// The saved-report predicate (contract §1) on `games` alias [g] for
/// [statuses].
String _reportPredicate(String g, List<String> statuses) =>
    r"""{g}.status in ({statuses})
  and {g}.is_mirror = false
  and {g}.pgn like '%[\%eval %'
  and ({g}.pgn like '%$24%' or {g}.pgn ilike '%chessever_annotation%')"""
        .replaceAll('{g}', g)
        .replaceAll('{statuses}', _sqlList(statuses));

const List<String> _indexedStatuses = ['1-0', '0-1', '1/2-1/2'];
const List<String> _legacyDrawStatuses = ['½-½', '1/2'];

/// Leading and trailing white space, as Dart's `String.trim` reads it.
const String _trimChars =
    r"E' \t\n\r\f\u000b\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004"
    r"\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000"
    r"\ufeff'";

/// [expr] trimmed, null when nothing is left.
String _trim(String expr) => "nullif(btrim($expr, $_trimChars), '')";

/// Letters NFD does not decompose and the fold spells out (contract §3.1).
const List<(String, String)> _foldSpelledOut = [
  ('ß', 'ss'),
  ('ẞ', 'ss'),
  ('æ', 'ae'),
  ('œ', 'oe'),
  ('þ', 'th'),
  ('ø', 'o'),
  ('đ', 'd'),
  ('ð', 'd'),
  ('ł', 'l'),
  ('ŀ', 'l'),
  ('ı', 'i'),
  ('ħ', 'h'),
  ('ŧ', 't'),
];

/// The search fold of [expr], written from contract §3.1 alone: lower case;
/// NFD with U+0300-036F dropped; the letters above spelled out; every run of
/// characters that is neither a letter nor a digit one space; trimmed.
String _oracleFold(String expr) {
  var sql =
      "regexp_replace(normalize(lower($expr), NFD), "
      r"E'[\u0300-\u036f]', '', 'g')";
  for (final (from, to) in _foldSpelledOut) {
    sql = 'replace($sql, ${_sqlString(from)}, ${_sqlString(to)})';
  }
  return "btrim(regexp_replace($sql, '[^[:alpha:][:digit:]]+', ' ', 'g'), ' ')";
}

/// The German form: ä→ae, ö→oe, ü→ue (on the composed lower-case text),
/// then the fold.
String _oracleFoldDe(String expr) {
  var sql = 'normalize(lower($expr), NFC)';
  for (final (from, to) in const [('ä', 'ae'), ('ö', 'oe'), ('ü', 'ue')]) {
    sql = 'replace($sql, ${_sqlString(from)}, ${_sqlString(to)})';
  }
  return _oracleFold(sql);
}

String _md5Ids(List<String> ids) =>
    md5.convert(utf8.encode(ids.join(','))).toString();

String _day(DateTime day) {
  final utc = day.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

DateTime _utcDay(String day) => DateTime.parse('${day}T00:00:00Z');

// -------------------------------------------------------------------- Setup

Future<List<String>> _loadLegacyIds(http.Client client, String token) async {
  final today = _day(DateTime.now().toUtc());
  final cache = File('/tmp/reports_search_matrix_legacy_v2_$today.json');
  if (Platform.environment['REPORTS_MATRIX_REUSE_LEGACY'] == '1' &&
      cache.existsSync()) {
    stdout.writeln('matrix setup: legacy draw ids from ${cache.path}');
    return (jsonDecode(cache.readAsStringSync()) as List).cast<String>();
  }
  stdout.writeln('matrix setup: reading legacy draw report ids (one scan)…');
  final legacy = await _sqlQuery(client, token, '''
select coalesce(json_agg(g.id order by g.id collate "C"), '[]'::json) as ids
from games g
where ${_reportPredicate('g', _legacyDrawStatuses)}
''', timeout: const Duration(minutes: 15));
  final ids = (legacy['ids'] as List? ?? const []).cast<String>();
  cache.writeAsStringSync(jsonEncode(ids));
  return ids;
}

/// Picks the data-derived cases: the largest timestamp tie, an undated day,
/// a rare surname, Cyrillic, Greek and CJK names, words holding İ, ı and ș,
/// a multi-tour event and a report with an unrated side. Hand-written SQL
/// against `games`; fresh every run (the old unkeyed setup cache is ignored).
Future<Map<String, dynamic>> _loadSetup(
  http.Client client,
  String token,
  SupabaseClient supabase,
) async {
  final legacyIds = await _loadLegacyIds(client, token);
  stdout.writeln('matrix setup: picking ties, days, names and an event…');
  String nameAt(int i) =>
      "case when jsonb_typeof(b.players->$i->'name') = 'string' "
      "then b.players->$i->>'name' end";
  String ratingAt(int i) =>
      "case when jsonb_typeof(b.players->$i->'rating') = 'number' "
      "and (b.players->$i->>'rating')::numeric >= 1 "
      "and (b.players->$i->>'rating')::numeric < 1000000000 "
      "then trunc((b.players->$i->>'rating')::numeric)::integer end";
  String wordWith(String letter, String column) => '''
(select w from names n
   cross join lateral regexp_matches(n.name, '([^[:space:],;()]*$letter[^[:space:],;()]*)', 'g') m(a)
   cross join lateral (select m.a[1] as w) z
 group by w order by count(*) desc, w collate "C" limit 1) as $column''';
  final legacyValues =
      legacyIds.isEmpty ? "''" : legacyIds.map(_sqlString).join(',');
  final row = await _sqlQuery(client, token, '''
with base as materialized (
  select g.id, g.players, g.last_move_time, g.tour_id, g.game_day, g.date_start
  from games g
  where ${_reportPredicate('g', _indexedStatuses)}
  union all
  select g.id, g.players, g.last_move_time, g.tour_id, g.game_day, g.date_start
  from games g
  where g.id in ($legacyValues)
    and ${_reportPredicate('g', _legacyDrawStatuses)}
),
names as materialized (
  select b.id, x.name
  from base b
  cross join lateral (values (${nameAt(0)}), (${nameAt(1)})) x(name)
  where x.name is not null
),
tie as (
  select b.last_move_time, count(*) as n
  from base b
  where b.last_move_time is not null
  group by b.last_move_time
  order by count(*) desc, b.last_move_time desc
  limit 1
),
folded as materialized (
  select n.id, ${_oracleFold("string_agg(n.name, ' ')")} as t
  from names n
  group by n.id
),
candidates as (
  select x.w
  from (select distinct f.id, w.w
        from folded f
        cross join lateral unnest(string_to_array(f.t, ' ')) w(w)
        where w.w ~ '^[a-z]{6,12}\$') x
  group by x.w
  having count(*) between 5 and 50
  order by md5(x.w)
  limit 40
),
event_pick as (
  select t.group_broadcast_id as gb_id, count(*) as reports
  from base b
  join tours t on t.id = b.tour_id
  where t.group_broadcast_id is not null
  group by t.group_broadcast_id
  having count(distinct t.id) >= 2
)
select
  (select to_char(tie.last_move_time at time zone 'UTC',
     'YYYY-MM-DD"T"HH24:MI:SS.US"+00:00"') from tie) as tie_time,
  (select (tie.last_move_time at time zone 'UTC')::date::text from tie) as tie_day,
  (select coalesce(json_agg(b.id order by b.id collate "C"), '[]'::json)
     from base b, tie where b.last_move_time = tie.last_move_time) as tie_ids,
  (select coalesce(
       case when isfinite(b.game_day) then b.game_day end,
       case when isfinite(b.date_start) then b.date_start end,
       date '1970-01-01')::text
     from base b where b.last_move_time is null
     order by b.id collate "C" limit 1) as undated_day,
  (select coalesce(json_agg(json_build_object('word', c.w,
       'reports', (select count(*) from folded f where f.t like '%' || c.w || '%'))
       order by md5(c.w)), '[]'::json)
     from candidates c) as rare_candidates,
  (select n.name from names n where n.name ~ '[\\u0400-\\u04ff]'
     group by n.name order by count(*) desc, n.name collate "C" limit 1) as cyrillic_name,
  (select n.name from names n where n.name ~ '[\\u0370-\\u03ff\\u1f00-\\u1fff]'
     group by n.name
     order by (n.name ~ '[\\u0386\\u0388-\\u0390\\u03ac-\\u03b0\\u03cc-\\u03ce]') desc,
       count(*) desc, n.name collate "C" limit 1) as greek_name,
  (select n.name from names n
     where n.name ~ '[\\u3040-\\u30ff\\u3400-\\u4dbf\\u4e00-\\u9fff\\uac00-\\ud7af]'
     group by n.name order by count(*) desc, n.name collate "C" limit 1) as cjk_name,
  ${wordWith(r'\u0130', 'dotted_i_word')},
  ${wordWith(r'\u0131', 'dotless_i_word')},
  ${wordWith(r'\u0219', 's_comma_word')},
  (select json_build_object('id', gb.id, 'name', gb.name, 'reports', e.reports,
       'tours', (select json_agg(t2.id order by t2.id collate "C")
                 from tours t2 where t2.group_broadcast_id = gb.id))
     from event_pick e
     join group_broadcasts gb on gb.id = e.gb_id
     where (select count(*) from tours t3 where t3.group_broadcast_id = gb.id) <= 100
     order by abs(e.reports - 300), gb.id
     limit 1) as event,
  (select json_build_object('id', r.id,
       'avg', round((coalesce(r.w, 1800)::numeric + coalesce(r.b, 1800)) / 2)::integer)
     from (select b.id, ${ratingAt(0)} as w, ${ratingAt(1)} as b from base b) r
     where r.w is null or r.b is null
     order by r.id collate "C" limit 1) as unrated
''', timeout: const Duration(minutes: 10));

  final tieTime = row['tie_time'] as String;
  final tieIds = (row['tie_ids'] as List).cast<String>();
  // The cursor time exactly as the RPC returns it: the row after the tie
  // group's first id is its second.
  var rpcTieTime = tieTime;
  if (tieIds.length >= 2) {
    final next = await supabase
        .rpc(
          'search_report_games',
          params: {
            'p_after_time': tieTime,
            'p_after_id': tieIds.first,
            'p_limit': 1,
          },
        )
        .select('id,last_move_time');
    final list = (next as List).cast<Map<String, dynamic>>();
    if (list.isEmpty || list.single['id'] != tieIds[1]) {
      throw StateError(
        'the row after ${tieIds.first} is not the tie group\'s second id: $list',
      );
    }
    rpcTieTime = list.single['last_move_time'] as String;
    if (DateTime.parse(rpcTieTime) != DateTime.parse(tieTime)) {
      throw StateError('RPC tie time $rpcTieTime != $tieTime');
    }
  }
  String? rareWord;
  for (final candidate
      in (row['rare_candidates'] as List).cast<Map<String, dynamic>>()) {
    final reports = (candidate['reports'] as num).toInt();
    if (reports >= 5 && reports <= 50) {
      rareWord = candidate['word'] as String;
      break;
    }
  }
  final setup = <String, dynamic>{
    'legacy_ids': legacyIds,
    'tie_time': tieTime,
    'tie_time_rpc': rpcTieTime,
    'tie_day': row['tie_day'],
    'tie_ids': tieIds,
    'undated_day': row['undated_day'],
    'rare_word': rareWord,
    'cyrillic_name': row['cyrillic_name'],
    'greek_name': row['greek_name'],
    'cjk_name': row['cjk_name'],
    'dotted_i_word': row['dotted_i_word'],
    'dotless_i_word': row['dotless_i_word'],
    's_comma_word': row['s_comma_word'],
    'event': row['event'],
    'unrated': row['unrated'],
  };
  final summary =
      Map<String, dynamic>.from(setup)
        ..['legacy_ids'] = legacyIds.length
        ..['tie_ids'] = tieIds.length;
  stdout.writeln('matrix setup: ${jsonEncode(summary)}');
  File(
    '/tmp/reports_search_matrix_setup_v2.json',
  ).writeAsStringSync(jsonEncode(setup));
  if (tieIds.length <= _pageLimit) {
    throw StateError(
      'the largest tie group has ${tieIds.length} reports; the tie cases '
      'need more than $_pageLimit',
    );
  }
  return setup;
}

// ------------------------------------------------------------- Ground truth

/// Every saved report with the ground-truth columns, read from `games`,
/// `tours` and `group_broadcasts` only. Returns the CTE list ending in
/// `c as (...)`.
String _truthCteSql(Map<String, dynamic> setup) {
  final legacyIds = (setup['legacy_ids'] as List).cast<String>();
  final legacyValues =
      legacyIds.isEmpty ? "''" : legacyIds.map(_sqlString).join(',');
  const columns = '''
g.id, g.status, g.pgn, g.players, g.name, g.eco, g.opening_name,
         g.tour_id, g.last_move_time, g.game_day, g.date_start,
         g.report_game_classification cls''';
  String fide(String side) => '''
    case jsonb_typeof(p.$side->'fideId')
      when 'number' then case when abs((p.$side->>'fideId')::numeric) < 1e15
        then trunc((p.$side->>'fideId')::numeric)::bigint::text end
      when 'string' then substring(${_trim("p.$side->>'fideId'")} from '^([0-9]{1,15})\$')
    end''';
  String code(String side, String key) =>
      "upper(${_trim("case when jsonb_typeof(p.$side->'$key') = 'string' then p.$side->>'$key' end")})";
  String rating(String side) => '''
    case when jsonb_typeof(p.$side->'rating') = 'number'
          and (p.$side->>'rating')::numeric >= 1 and (p.$side->>'rating')::numeric < 1000000000
      then trunc((p.$side->>'rating')::numeric)::integer end''';
  String column(String expr, String tag) => '''
    case when upper(coalesce(${_trim(expr)}, '')) not in ('', '?', 'UNKNOWN')
      then ${_trim(expr)}
      else ${_trim("substring(p.pgn from '\\[$tag\\s+\"([^\"]+)\"\\]')")} end''';
  return '''
with raw as (
  select $columns
  from games g
  where ${_reportPredicate('g', _indexedStatuses)}
  union all
  select $columns
  from games g
  where g.id in ($legacyValues)
    and ${_reportPredicate('g', _legacyDrawStatuses)}
),
pj as (
  select r.*,
    case when jsonb_typeof(r.players) = 'array' and jsonb_typeof(r.players->0) = 'object'
      then r.players->0 else '{}'::jsonb end as w,
    case when jsonb_typeof(r.players) = 'array' and jsonb_typeof(r.players->1) = 'object'
      then r.players->1 else '{}'::jsonb end as b
  from raw r
),
f as (
  select p.*,
    ${fide('w')} as w_fide,
    ${fide('b')} as b_fide,
    ${code('w', 'fed')} as w_fed,
    ${code('b', 'fed')} as b_fed,
    ${code('w', 'title')} as w_title,
    ${code('b', 'title')} as b_title,
    ${rating('w')} as w_rating,
    ${rating('b')} as b_rating,
    ${column('p.eco', 'ECO')} as eco_raw,
    ${column('p.opening_name', 'Opening')} as opening_raw
  from pj p
),
c as (
  select f.id, f.last_move_time, f.tour_id,
    f.w_fide, f.b_fide, f.w_fed, f.b_fed, f.w_title, f.b_title,
    f.w_rating, f.b_rating,
    case when upper(f.eco_raw) ~ '^[A-E][0-9]{2}\$' then upper(f.eco_raw) end as eco_eff,
    case lower(btrim(coalesce(gb.time_control, '')))
      when 'standard' then 'standard' when 'classical' then 'standard'
      when 'rapid' then 'rapid' when 'blitz' then 'blitz'
      when 'bullet' then 'blitz' else 'unknown' end as tc,
    coalesce(
      case when isfinite(f.last_move_time) then (f.last_move_time at time zone 'UTC')::date end,
      case when isfinite(f.game_day) then f.game_day end,
      case when isfinite(f.date_start) then f.date_start end,
      date '1970-01-01') as day,
    case f.status when '1-0' then 'white' when '0-1' then 'black' else 'draw' end as result,
    round((coalesce(f.w_rating, 1800)::numeric + coalesce(f.b_rating, 1800)) / 2)::integer as avg_rating,
    greatest(f.w_rating, f.b_rating) as max_rating,
    case when jsonb_typeof(f.cls) = 'object'
          and jsonb_typeof(f.cls->'tags') = 'array'
          and f.cls->>'result' = f.status
          and f.cls->>'pgnHash' = md5(f.pgn)
      then coalesce(array(
        select distinct t.tag
        from jsonb_array_elements(f.cls->'tags') e(value)
        cross join lateral (select e.value #>> '{}' as tag) t
        where jsonb_typeof(e.value) = 'string' and t.tag ~ '^[a-z_]{1,40}\$'
        order by 1), '{}')
      else '{}' end as tags,
    (select case when z.d = z.p then z.p else z.p || ' ' || z.d end
     from (select coalesce(${_oracleFold('rt.raw_text')}, '') as p,
                  coalesce(${_oracleFoldDe('rt.raw_text')}, '') as d) z) as search_text
  from f
  left join tours t on t.id = f.tour_id
  left join group_broadcasts gb on gb.id = t.group_broadcast_id
  cross join lateral (select concat_ws(' ',
      case when jsonb_typeof(f.w->'name') = 'string' then f.w->>'name' end,
      case when jsonb_typeof(f.b->'name') = 'string' then f.b->>'name' end,
      f.name,
      case when upper(coalesce(f.opening_raw, '')) in ('?', 'UNKNOWN') then null else f.opening_raw end,
      case when upper(f.eco_raw) ~ '^[A-E][0-9]{2}\$' then upper(f.eco_raw) end,
      case when jsonb_typeof(f.w->'team') = 'string' then f.w->>'team' end,
      case when jsonb_typeof(f.b->'team') = 'string' then f.b->>'team' end,
      f.w_title, f.b_title, f.w_fed, f.b_fed, f.w_fide, f.b_fide,
      t.name, nullif(gb.name, t.name)) as raw_text) rt
)''';
}

List<String> _caseConditions(ReportsQuery query) {
  final conditions = <String>[];
  if (query.q.isNotEmpty) {
    final lit = _sqlString(query.q);
    // Every folded query word (plain, or its German form when both forms
    // have as many words) is a substring of the searched text.
    conditions.add('''
not exists (
  select 1
  from (
    select p as tok,
           case when cardinality(qs.pa) = cardinality(qs.da) then d else p end as tok_de
    from (
      select string_to_array(coalesce(${_oracleFold(lit)}, ''), ' ') as pa,
             string_to_array(coalesce(${_oracleFoldDe(lit)}, ''), ' ') as da
    ) qs,
    unnest(qs.pa, qs.da) u(p, d)
    where p is not null and p <> ''
  ) w
  where not (
    c.search_text like '%' || w.tok || '%'
    or (w.tok_de <> w.tok and c.search_text like '%' || w.tok_de || '%')
  )
)''');
  }
  if (query.types.isNotEmpty) {
    conditions.add('c.tags && array[${_sqlList(query.types)}]::text[]');
  }
  if (query.fideId != null) {
    final id = _sqlString('${query.fideId}');
    String resultExpr(String side) {
      if (side == 'white') {
        return "(case c.result when 'white' then 'win' when 'black' then 'loss' else 'draw' end) = any(array[${_sqlList(query.playerResults)}]::text[])";
      }
      return "(case c.result when 'black' then 'win' when 'white' then 'loss' else 'draw' end) = any(array[${_sqlList(query.playerResults)}]::text[])";
    }

    if (query.playerResults.isNotEmpty) {
      final parts = <String>[];
      if (query.color != 'black') {
        parts.add('(c.w_fide = $id and ${resultExpr('white')})');
      }
      if (query.color != 'white') {
        parts.add('(c.b_fide = $id and ${resultExpr('black')})');
      }
      conditions.add('(${parts.join(' or ')})');
    } else if (query.color == 'white') {
      conditions.add('c.w_fide = $id');
    } else if (query.color == 'black') {
      conditions.add('c.b_fide = $id');
    } else {
      conditions.add('(c.w_fide = $id or c.b_fide = $id)');
    }
  }
  if (query.results.isNotEmpty) {
    conditions.add('c.result = any(array[${_sqlList(query.results)}]::text[])');
  }
  if (query.timeControls.isNotEmpty) {
    conditions.add(
      'c.tc = any(array[${_sqlList(query.timeControls)}]::text[])',
    );
  }
  if (query.eco.isNotEmpty) {
    final parts = <String>[];
    final ranges = <String>[];
    for (final token in reportEcoTokens(query.eco)) {
      if (token == '?') {
        parts.add('c.eco_eff is null');
        continue;
      }
      final match =
          RegExp(
            r'^([A-E][0-9]{0,2})(?:-([A-E][0-9]{0,2}))?$',
          ).firstMatch(token)!;
      final lo = match.group(1)!.padRight(3, '0');
      final hi = (match.group(2) ?? match.group(1)!).padRight(3, '9');
      ranges.add('(${_sqlString(lo)},${_sqlString(hi)})');
    }
    if (ranges.isNotEmpty) {
      parts.add(
        'exists (select 1 from (values ${ranges.join(',')}) e(lo, hi) '
        'where c.eco_eff >= e.lo collate "C" and c.eco_eff <= e.hi collate "C")',
      );
    }
    if (parts.isNotEmpty) conditions.add('(${parts.join(' or ')})');
  }
  final ratingColumn =
      query.ratingBasis == 'max' ? 'c.max_rating' : 'c.avg_rating';
  if (query.ratingMin != null) {
    conditions.add('$ratingColumn >= ${query.ratingMin}');
  }
  if (query.ratingMax != null) {
    conditions.add('$ratingColumn <= ${query.ratingMax}');
  }
  if (query.feds.isNotEmpty) {
    final list = 'array[${_sqlList(query.feds)}]::text[]';
    conditions.add('(c.w_fed = any($list) or c.b_fed = any($list))');
  }
  if (query.titles.isNotEmpty) {
    final list = 'array[${_sqlList(query.titles)}]::text[]';
    conditions.add('(c.w_title = any($list) or c.b_title = any($list))');
  }
  if (query.tourIds.isNotEmpty) {
    conditions.add(
      'c.tour_id = any(array[${_sqlList(query.tourIds)}]::text[])',
    );
  }
  if (query.dateFrom != null) {
    conditions.add("c.day >= date ${_sqlString(_day(query.dateFrom!))}");
  }
  if (query.dateTo != null) {
    conditions.add("c.day <= date ${_sqlString(_day(query.dateTo!))}");
  }
  return conditions;
}

const String _truthOrder = 'last_move_time desc nulls last, id collate "C"';

String _truthAggregates({required bool capIds}) => '''
  count(*)::int as cnt,
  count(*) filter (where last_move_time is null)::int as undated,
  count(*) filter (where w_rating is null or b_rating is null)::int as unrated,
  md5(coalesce(string_agg(id, ',' order by $_truthOrder), '')) as md5,
  ${capIds ? 'case when count(*) <= $_batchIdsMax then ' : ''}coalesce(json_agg(id order by $_truthOrder), '[]'::json)${capIds ? ' end' : ''} as ids''';

/// Ground truth for one query, all ids. [extraWhere] narrows it further.
String _groundTruthSql(
  ReportsQuery query,
  Map<String, dynamic> setup, {
  String? extraWhere,
}) {
  final where = [
    ..._caseConditions(query),
    if (extraWhere != null) extraWhere,
  ].join('\n  and ');
  return '''
${_truthCteSql(setup)}
select json_build_object('count', s.cnt, 'undated', s.undated,
  'unrated', s.unrated, 'md5', s.md5, 'ids', s.ids) as result
from (
  select ${_truthAggregates(capIds: false)}
  from c
  where ${where.isEmpty ? 'true' : where}
) s
''';
}

/// Ground truth for many cases in one read-only statement: the report rows
/// are computed once (a materialized CTE) and every case aggregates them.
String _batchTruthSql(List<ReportsQuery> queries, Map<String, dynamic> setup) {
  final branches = <String>[];
  for (var i = 0; i < queries.length; i++) {
    final where = _caseConditions(queries[i]).join('\n  and ');
    branches.add('''
  select $i as idx,
  ${_truthAggregates(capIds: true)}
  from truth_base c
  where ${where.isEmpty ? 'true' : where}''');
  }
  return '''
${_truthCteSql(setup)},
truth_base as materialized (select * from c)
select json_agg(json_build_object('idx', s.idx, 'count', s.cnt,
  'undated', s.undated, 'unrated', s.unrated, 'md5', s.md5, 'ids', s.ids)
  order by s.idx) as results
from (
${branches.join('\n  union all ')}
) s;
''';
}

// ------------------------------------------------------------------- Walks

class _Walk {
  _Walk(this.ids, this.pages, this.duplicates);
  final List<String> ids;
  final int pages;
  final int duplicates;
}

/// Walks the RPC with the client's parameters, reading only ids. [start]
/// begins the walk after that cursor.
Future<_Walk> _walkRpc(
  SupabaseClient supabase,
  ReportsQuery query, {
  required int limit,
  ReportsCursor? start,
}) async {
  final ids = <String>[];
  final seen = <String>{};
  var duplicates = 0;
  var pages = 0;
  ReportsCursor? after = start;
  while (true) {
    final rows = await supabase
        .rpc(
          'search_report_games',
          params: reportSearchRpcParams(query, after: after, limit: limit),
        )
        .select('id,last_move_time');
    pages++;
    final list = (rows as List).cast<Map<String, dynamic>>();
    for (final row in list) {
      final id = row['id'] as String;
      if (!seen.add(id)) duplicates++;
      ids.add(id);
    }
    if (list.length < limit) break;
    final last = list.last;
    after = (
      lastMoveTime: last['last_move_time'] as String?,
      gameId: last['id'] as String,
    );
    if (pages > 100000) throw StateError('paging did not end');
  }
  return _Walk(ids, pages, duplicates);
}

Future<int> _countRpc(SupabaseClient supabase, ReportsQuery query) async {
  final count = await supabase.rpc(
    'count_report_games',
    params: reportSearchRpcParams(query)..remove('p_limit'),
  );
  return int.parse(count.toString());
}

/// Keeps the raw rows of the last `search_report_games` response, so a
/// client-path walk sees every row the server returned, including the ones
/// the client dropped.
class _CapturingHttpClient extends http.BaseClient {
  final http.Client _inner = http.Client();
  List<Map<String, dynamic>>? rows;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (!request.url.path.endsWith('/rpc/search_report_games')) {
      return response;
    }
    final bytes = await response.stream.toBytes();
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(utf8.decode(bytes));
      rows =
          decoded is List
              ? [
                for (final row in decoded)
                  if (row is Map) Map<String, dynamic>.from(row),
              ]
              : null;
    }
    return http.StreamedResponse(
      http.ByteStream.fromBytes(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// One worker's client path: its own anon client, capture and repository.
class _ClientPath {
  _ClientPath(String url, String anon) {
    client = SupabaseClient(
      url,
      anon,
      httpClient: capture,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    repository = ReportsRepository(client: () => client);
  }

  final _CapturingHttpClient capture = _CapturingHttpClient();
  late final SupabaseClient client;
  late final ReportsRepository repository;

  Future<void> dispose() async {
    await client.dispose();
    capture.close();
  }
}

class _ClientWalk {
  final List<String> rawIds = [];
  final List<String> itemIds = [];
  final List<String> droppedIds = [];
  final Map<String, String> badDrops = {};
  final List<String> cursorProblems = [];
  int pages = 0;
  int duplicates = 0;
  int retries = 0;
}

/// Whether the client may drop [row] for [query]: every selected type the
/// row carries is Missed Chance, and the time-scramble rule excludes it.
String? _dropReason(ReportsQuery query, Map<String, dynamic> row) {
  if (!query.types.contains('missed_chance')) {
    return 'dropped with no Missed Chance selected';
  }
  final classification = row['report_game_classification'];
  final tags = <String>{
    if (classification is Map && classification['tags'] is List)
      for (final tag in classification['tags'] as List)
        if (tag is String) tag,
  };
  final selectedTags = tags.intersection(query.types.toSet());
  if (selectedTags.isEmpty) return 'carries no selected type';
  if (!selectedTags.every((tag) => tag == 'missed_chance')) {
    return 'carries ${selectedTags.join('+')}, not only missed_chance';
  }
  final pgn = row['pgn'];
  if (pgn is! String) return 'no PGN';
  try {
    final game = GamesTourModel.fromGame(
      Games.fromJson(reportRowWithUtcDays(row)),
    );
    final selection = missedChanceTopicSelection(
      classification,
      pgn,
      timeControlText: game.timeControlText,
    );
    return selection.include ? 'the scramble rule keeps it' : null;
  } catch (error) {
    return 'unreadable row: $error';
  }
}

/// Walks [query] the way the app does: `ReportsRepository.fetchPage` at the
/// app's page size, each next page from `page.nextCursor`.
Future<_ClientWalk> _walkClient(_ClientPath path, ReportsQuery query) async {
  final walk = _ClientWalk();
  final seen = <String>{};
  ReportsCursor? after;
  while (true) {
    ReportsPage? page;
    for (var attempt = 1; ; attempt++) {
      path.capture.rows = null;
      try {
        page = await path.repository.fetchPage(
          query: query,
          pageSize: _pageLimit,
          after: after,
        );
        break;
      } on ReportsRequestException catch (error) {
        // A slow page under load; the contract's 22023 is not retryable.
        if (!error.retryable || attempt >= 3) rethrow;
        walk.retries++;
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
    final rows = path.capture.rows;
    if (rows == null) throw StateError('no RPC response was captured');
    walk.pages++;
    final itemIds = [for (final game in page.items) game.gameId];
    final itemSet = itemIds.toSet();
    for (final row in rows) {
      final id = row['id'] as String;
      if (!seen.add(id)) walk.duplicates++;
      walk.rawIds.add(id);
      if (!itemSet.contains(id)) {
        walk.droppedIds.add(id);
        final reason = _dropReason(query, row);
        if (reason != null) walk.badDrops[id] = reason;
      }
    }
    walk.itemIds.addAll(itemIds);
    final kept = [
      for (final row in rows)
        if (itemSet.contains(row['id'])) row['id'] as String,
    ];
    if (kept.length != itemIds.length || !_sameIds(kept, itemIds)) {
      walk.cursorProblems.add(
        'page ${walk.pages}: items are not the raw rows in order',
      );
    }
    final next = page.nextCursor;
    if (rows.length < _pageLimit) {
      if (next != null) {
        walk.cursorProblems.add('page ${walk.pages}: short page has a cursor');
      }
      break;
    }
    final last = rows.last;
    if (next == null ||
        next.gameId != last['id'] ||
        next.lastMoveTime != last['last_move_time']) {
      walk.cursorProblems.add(
        'page ${walk.pages}: cursor $next is not the last raw row '
        '(${last['last_move_time']}, ${last['id']})',
      );
      if (next == null) break;
    }
    after = next;
    if (walk.pages > 100000) throw StateError('paging did not end');
  }
  return walk;
}

bool _sameIds(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Compares a walked id list with the ground truth. [expectedIds] is null
/// when the batch truth only carries count and md5.
List<String> _compareIds(
  List<String> got,
  int duplicates, {
  required int expectedCount,
  required String expectedMd5,
  required List<String>? expectedIds,
  required Map<String, dynamic> record,
}) {
  final problems = <String>[];
  if (duplicates > 0) problems.add('duplicates=$duplicates');
  if (got.length != expectedCount) {
    problems.add('count ${got.length} != $expectedCount');
  }
  final gotMd5 = _md5Ids(got);
  if (gotMd5 != expectedMd5) problems.add('md5 $gotMd5 != $expectedMd5');
  if (expectedIds == null) {
    // Count and md5 only: equal md5 means nothing is missing or extra.
    record['missing'] = gotMd5 == expectedMd5 ? <String>[] : null;
    record['extra'] = gotMd5 == expectedMd5 ? <String>[] : null;
  } else {
    final expectedSet = expectedIds.toSet();
    final gotSet = got.toSet();
    final missing = expectedSet.difference(gotSet).toList();
    final extra = gotSet.difference(expectedSet).toList();
    record['missing'] = missing.take(50).toList();
    record['extra'] = extra.take(50).toList();
    if (missing.isNotEmpty) {
      problems.add('missing ${missing.length}: ${missing.take(5).toList()}');
    }
    if (extra.isNotEmpty) {
      problems.add('extra ${extra.length}: ${extra.take(5).toList()}');
    }
    if (missing.isEmpty && extra.isEmpty && !_sameIds(got, expectedIds)) {
      for (var i = 0; i < got.length && i < expectedIds.length; i++) {
        if (got[i] != expectedIds[i]) {
          problems.add('order differs at $i: ${got[i]} != ${expectedIds[i]}');
          break;
        }
      }
    }
  }
  record['duplicates'] = duplicates;
  return problems;
}

// ------------------------------------------------------------------- Cases

/// A case is built through the address, so only states a link can carry are
/// tested.
ReportsQuery _viaAddress(ReportsQuery query) =>
    parseReportsQuery(reportsQueryUri(query));

/// [b]'s dimensions over [a]'s; types are a union, and the player, colour and
/// player results travel together.
ReportsQuery _merge(ReportsQuery a, ReportsQuery b) {
  final player = b.fideId != null ? b : a;
  final rating = b.ratingMin != null || b.ratingMax != null ? b : a;
  final dates = b.dateFrom != null || b.dateTo != null ? b : a;
  return ReportsQuery(
    q: b.q.isNotEmpty ? b.q : a.q,
    types: {...a.types, ...b.types}.toList(),
    fideId: player.fideId,
    color: player.color,
    playerResults: player.playerResults,
    results: b.results.isNotEmpty ? b.results : a.results,
    timeControls: b.timeControls.isNotEmpty ? b.timeControls : a.timeControls,
    eco: b.eco.isNotEmpty ? b.eco : a.eco,
    ratingMin: rating.ratingMin,
    ratingMax: rating.ratingMax,
    ratingBasis: rating.ratingBasis,
    feds: b.feds.isNotEmpty ? b.feds : a.feds,
    titles: b.titles.isNotEmpty ? b.titles : a.titles,
    tourIds: b.tourIds.isNotEmpty ? b.tourIds : a.tourIds,
    dateFrom: dates.dateFrom,
    dateTo: dates.dateTo,
  );
}

/// Ground-truth checks a case adds to the id comparison.
typedef _TruthCheck = List<String> Function(Map<String, dynamic> truth);

Future<void> _runMatrix() async {
  final env = _envFile();
  final url = env['SUPABASE_URL']!;
  final anon = env['SUPABASE_ANON_KEY']!;
  final token = Platform.environment['SUPABASE_ACCESS_TOKEN'];
  if (token == null || token.isEmpty) {
    throw StateError('SUPABASE_ACCESS_TOKEN is required');
  }
  final scope = Platform.environment['REPORTS_MATRIX_SCOPE'] ?? 'all';
  final selected =
      scope == 'all'
          ? ['fold', 'singles', 'pairs', 'higher', 'edges']
          : [for (final s in scope.split(',')) s.trim()];
  if (selected.contains('smoke') && !selected.contains('fold')) {
    selected.insert(0, 'fold');
  }
  final workerCount =
      int.tryParse(Platform.environment['REPORTS_MATRIX_WORKERS'] ?? '') ?? 8;
  final useClientPath =
      Platform.environment['REPORTS_MATRIX_CLIENT_PATH'] != '0';
  final started = DateTime.now();

  final httpClient = http.Client();
  final supabase = SupabaseClient(
    url,
    anon,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final clientPaths = [
    for (var i = 0; i < workerCount; i++) _ClientPath(url, anon),
  ];
  addTearDown(() async {
    httpClient.close();
    await supabase.dispose();
    for (final path in clientPaths) {
      await path.dispose();
    }
  });

  final results = <Map<String, dynamic>>[];
  var failures = 0;
  var totalCases = 0;
  var totalIds = 0;

  void record(Map<String, dynamic> row, List<String> problems, String label) {
    totalCases++;
    row['problems'] = problems;
    row['pass'] = problems.isEmpty;
    results.add(row);
    if (problems.isEmpty) {
      stdout.writeln('ok   $label');
    } else {
      failures++;
      stdout.writeln('FAIL $label');
      for (final problem in problems) {
        stdout.writeln('  - $problem');
      }
    }
  }

  // ----------------------------------------------------------- Fold step
  if (selected.contains('fold')) {
    stdout.writeln('=== fold: fixture vs production and the matrix fold ===');
    final fixture =
        jsonDecode(File(_fixturePath).readAsStringSync())
            as Map<String, dynamic>;
    final entries = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    final values = [
      for (var i = 0; i < entries.length; i++)
        '($i, ${_sqlString(entries[i]['input'] as String)})',
    ].join(',\n  ');
    final rows = await _sqlRows(httpClient, token, '''
select v.i,
  public.report_search_fold(v.x) as prod,
  public.report_search_fold_de(v.x) as prod_de,
  ${_oracleFold('v.x')} as oracle,
  ${_oracleFoldDe('v.x')} as oracle_de
from (values
  $values
) v(i, x)
order by v.i
''');
    final problems = <String>[];
    if (rows.length != entries.length) {
      problems.add('${rows.length} rows for ${entries.length} fixture cases');
    }
    for (final row in rows) {
      final entry = entries[(row['i'] as num).toInt()];
      final input = jsonEncode(entry['input']);
      final fold = entry['fold'] as String;
      final foldDe = (entry['fold_de'] ?? fold) as String;
      for (final (label, got, want) in [
        ('report_search_fold', row['prod'], fold),
        ('report_search_fold_de', row['prod_de'], foldDe),
        ('matrix fold', row['oracle'], fold),
        ('matrix German fold', row['oracle_de'], foldDe),
      ]) {
        if ((got ?? '') != want) {
          problems.add(
            '$label($input) = ${jsonEncode(got)}, fixture ${jsonEncode(want)}',
          );
        }
      }
    }
    record(
      {'scope': 'fold', 'query': _fixturePath, 'expected': entries.length},
      problems,
      '[fold] ${entries.length} fixture cases',
    );
  }

  final needsData = selected.any((s) => s != 'fold');
  if (!needsData) {
    _writeSummary(results, totalCases, failures, totalIds, started);
    expect(failures, 0, reason: '$failures matrix cases failed');
    return;
  }

  final setup = await _loadSetup(httpClient, token, supabase);
  final tieDay = _utcDay(setup['tie_day'] as String);
  final undatedDay = _utcDay(setup['undated_day'] as String);
  final tieIds = (setup['tie_ids'] as List).cast<String>();
  final rareWord = setup['rare_word'] as String?;
  final event = setup['event'] as Map<String, dynamic>?;
  final eventTours =
      event == null
          ? const <String>[]
          : (event['tours'] as List).cast<String>();
  final unrated = setup['unrated'] as Map<String, dynamic>?;

  void note(String message) => stdout.writeln('note: $message');
  if (rareWord == null) note('no rare surname with 5-50 reports was found');

  final cases = <String, List<ReportsQuery>>{};
  final mustMatch = <String>{};
  final checks = <String, List<_TruthCheck>>{};
  final alwaysSmall = <String>{};

  ReportsQuery add(
    List<ReportsQuery> list,
    ReportsQuery query, {
    bool nonEmpty = false,
    _TruthCheck? check,
    bool small = false,
  }) {
    final built = _viaAddress(query);
    if (built != query) {
      note('the address changes $query into $built');
    }
    list.add(built);
    if (nonEmpty) mustMatch.add(built.queryKey);
    if (check != null) (checks[built.queryKey] ??= []).add(check);
    if (small) alwaysSmall.add(built.queryKey);
    return built;
  }

  final tieDayQuery = ReportsQuery(dateFrom: tieDay, dateTo: tieDay);
  final undatedDayQuery = ReportsQuery(
    dateFrom: undatedDay,
    dateTo: undatedDay,
  );
  List<String> tieDayCheck(Map<String, dynamic> truth) {
    final count = (truth['count'] as num).toInt();
    return [
      if (count < tieIds.length)
        'tie day holds $count reports, fewer than its tie group (${tieIds.length})',
      if (count <= _pageLimit) 'tie day holds only $count reports',
    ];
  }

  List<String> undatedDayCheck(Map<String, dynamic> truth) => [
    if (((truth['undated'] as num?) ?? 0) < 1)
      'the undated day holds no report without last_move_time',
  ];

  // Search words that exercise the fold (M6). Data-derived ones must match.
  final searchEdges = <(String, bool)>[
    ('Keßler', true),
    ('KESSLER', true),
    ('Hellebø', true),
    ('Bård', true),
    ('Müller', true),
    ('MÜLLER', true),
    ('Carlsen, Magnus', true),
    ('Carlsen,Magnus', true),
    ('GROẞ', true),
  ];
  for (final key in const [
    'dotted_i_word',
    'dotless_i_word',
    's_comma_word',
    'cyrillic_name',
    'greek_name',
    'cjk_name',
  ]) {
    final value = setup[key] as String?;
    if (value == null || value.trim().isEmpty) {
      note('production has no report player for $key; skipped');
    } else {
      searchEdges.add((value, true));
    }
  }
  // 17 distinct words joined by hyphens: the client cuts it to 16.
  const seventeen =
      'alpha-bravo-charlie-delta-echo-foxtrot-golf-hotel-india-juliett-'
      'kilo-lima-mike-november-oscar-papa-quebec';
  final cutQuery = ReportsQuery(q: seventeen);
  final cutWords =
      RegExp(
        '[a-z0-9]+',
      ).allMatches(cutQuery.q.toLowerCase()).map((m) => m.group(0)).toSet();

  List<ReportsQuery> singles() {
    final list = <ReportsQuery>[];
    add(list, ReportsQuery.empty);
    for (final (q, nonEmpty) in <(String, bool)>[
      ('carlsen', true),
      ('magnus carlsen', true),
      ('carlsen magnus', true),
      ('muller', true),
      ('mueller', true),
      ('kessler', true),
      ('hellebo', true),
      ('bard', true),
      ('türkiye', true),
      ('Карлсен', false),
      ('sicilian', true),
      ('C44', true),
      ('gm', true),
      ('1503014', true),
      ('a', true),
      (_noMatchWord, false),
      ('caro-kann', true),
      ('olympiad', false),
      ('ind', true),
      ('!!!', false),
      if (rareWord != null) (rareWord, true),
      ...searchEdges,
    ]) {
      add(list, ReportsQuery(q: q), nonEmpty: nonEmpty);
    }
    add(list, cutQuery);
    for (final key in kReportTypeKeys) {
      add(list, ReportsQuery(types: [key]), nonEmpty: true);
    }
    add(list, ReportsQuery(types: const ['missed_chance', 'brilliant']));
    add(list, ReportsQuery(types: const ['domination', 'squeeze']));
    add(list, ReportsQuery(fideId: _carlsenFideId), nonEmpty: true);
    add(list, ReportsQuery(fideId: _carlsenFideId, color: 'white'));
    add(list, ReportsQuery(fideId: _carlsenFideId, color: 'black'));
    add(
      list,
      ReportsQuery(fideId: _carlsenFideId, playerResults: const ['win']),
    );
    add(
      list,
      ReportsQuery(
        fideId: _carlsenFideId,
        color: 'black',
        playerResults: const ['draw', 'loss'],
      ),
    );
    add(
      list,
      ReportsQuery(
        fideId: _carlsenFideId,
        playerResults: const ['win', 'draw', 'loss'],
      ),
    );
    add(
      list,
      ReportsQuery(fideId: _carlsenFideId, results: const ['white', 'draw']),
    );
    for (final results in const [
      ['white'],
      ['black'],
      ['draw'],
      ['white', 'draw'],
    ]) {
      add(list, ReportsQuery(results: results));
    }
    for (final tc in const [
      ['standard'],
      ['rapid'],
      ['blitz'],
      ['unknown'],
      ['rapid', 'blitz'],
    ]) {
      add(list, ReportsQuery(timeControls: tc));
    }
    for (final eco in const [
      'B90',
      'B9',
      'B',
      'B20-B99',
      '?',
      '?,A1-A3',
      'B2-C',
      'b90',
      'B90 C20',
    ]) {
      add(list, ReportsQuery(eco: eco));
    }
    add(list, ReportsQuery(ratingMin: 2500));
    add(list, ReportsQuery(ratingMax: 2400));
    add(list, ReportsQuery(ratingMin: 2400, ratingMax: 2700));
    add(list, ReportsQuery(ratingMin: 2500, ratingBasis: 'max'));
    add(list, ReportsQuery(ratingMax: 2400, ratingBasis: 'max'));
    add(list, ReportsQuery(ratingMin: 1800, ratingMax: 1800));
    add(list, ReportsQuery(ratingMin: 2401, ratingMax: 2401));
    if (unrated == null) {
      note('production has no report with an unrated side');
    } else {
      // The average with an unrated side counted as 1800 (production has no
      // such report averaging exactly 1800, so the 1800 case above cannot
      // hold one).
      final average = (unrated['avg'] as num).toInt();
      add(
        list,
        ReportsQuery(ratingMin: average, ratingMax: average),
        nonEmpty: true,
        check:
            (truth) => [
              if (((truth['unrated'] as num?) ?? 0) < 1)
                'elo $average-$average holds no report with an unrated side '
                    '(${unrated['id']})',
            ],
      );
    }
    add(list, ReportsQuery(feds: const ['IND']), nonEmpty: true);
    add(list, ReportsQuery(feds: const ['NOR', 'USA']));
    add(list, ReportsQuery(titles: const ['GM']), nonEmpty: true);
    add(list, ReportsQuery(titles: const ['IM', 'WGM']));
    add(list, tieDayQuery, nonEmpty: true, check: tieDayCheck, small: true);
    add(
      list,
      ReportsQuery(
        dateFrom: tieDay.subtract(const Duration(days: 6)),
        dateTo: tieDay,
      ),
    );
    add(
      list,
      ReportsQuery(dateFrom: tieDay.subtract(const Duration(days: 30))),
    );
    add(list, ReportsQuery(dateTo: tieDay.subtract(const Duration(days: 180))));
    add(
      list,
      undatedDayQuery,
      nonEmpty: true,
      check: undatedDayCheck,
      small: true,
    );
    if (event == null) {
      note('production has no multi-tour event with reports; skipped');
    } else {
      add(
        list,
        ReportsQuery(tourIds: eventTours, eventName: event['name'] as String?),
        nonEmpty: true,
      );
      add(list, ReportsQuery(tourIds: [eventTours.first]));
    }
    return list;
  }

  final player = ReportsQuery(fideId: _carlsenFideId);
  List<String?> searchVariants() => ['', 'carlsen', rareWord];

  List<ReportsQuery> pairs() {
    final list = <ReportsQuery>[];
    final dimensions = <String, ReportsQuery>{
      'T': ReportsQuery(types: const ['upside_down']),
      'P': player,
      'R': ReportsQuery(results: const ['draw']),
      'TC': ReportsQuery(timeControls: const ['blitz']),
      'E': ReportsQuery(eco: 'B20-B99'),
      'RA': ReportsQuery(ratingMin: 2500),
      'F': ReportsQuery(feds: const ['IND']),
      'TI': ReportsQuery(titles: const ['GM']),
      'D': tieDayQuery,
      if (eventTours.isNotEmpty) 'EV': ReportsQuery(tourIds: eventTours),
    };
    void addWithSearch(ReportsQuery base) {
      for (final q in searchVariants()) {
        if (q == null) continue;
        add(list, base.copyWith(q: q));
      }
    }

    final keys = dimensions.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        addWithSearch(_merge(dimensions[keys[i]]!, dimensions[keys[j]]!));
      }
    }
    // Colour and player-result sub-dimensions paired with a player.
    for (final sub in [
      ReportsQuery(fideId: _carlsenFideId, color: 'black'),
      ReportsQuery(fideId: _carlsenFideId, playerResults: const ['win']),
    ]) {
      for (final entry in dimensions.entries) {
        if (entry.key == 'P') continue;
        addWithSearch(_merge(entry.value, sub));
      }
    }
    // Each fold edge word with one type.
    for (final (q, _) in searchEdges) {
      add(list, ReportsQuery(q: q, types: const ['missed_chance']));
    }
    if (eventTours.isNotEmpty) {
      add(list, ReportsQuery(tourIds: eventTours, results: const ['draw']));
    }
    return list;
  }

  List<ReportsQuery> higher() {
    final list = <ReportsQuery>[];
    final base = <ReportsQuery>[
      ReportsQuery(
        q: 'carlsen',
        types: const ['comeback'],
        dateFrom: tieDay.subtract(const Duration(days: 30)),
        dateTo: tieDay,
      ),
      ReportsQuery(
        fideId: _carlsenFideId,
        color: 'black',
        playerResults: const ['win', 'draw'],
        eco: 'B20-B99',
      ),
      ReportsQuery(
        ratingMin: 2400,
        feds: const ['IND'],
        titles: const ['GM'],
        timeControls: const ['rapid', 'blitz'],
      ),
      ReportsQuery(
        types: const ['brilliant', 'domination'],
        timeControls: const ['standard'],
        eco: 'C',
        ratingMin: 2200,
      ),
      ReportsQuery(
        fideId: _carlsenFideId,
        results: const ['white'],
        feds: const ['NOR'],
        dateFrom: tieDay.subtract(const Duration(days: 60)),
        dateTo: tieDay,
      ),
      ReportsQuery(
        q: 'magnus',
        types: const ['miniature', 'marathon'],
        fideId: _carlsenFideId,
        eco: '?',
        dateFrom: tieDay.subtract(const Duration(days: 90)),
        dateTo: tieDay,
      ),
      ReportsQuery(
        q: 'mueller',
        ratingMin: 2300,
        ratingMax: 2800,
        ratingBasis: 'max',
        titles: const ['GM', 'IM'],
        feds: const ['GER', 'AUT'],
      ),
      ReportsQuery(
        types: const ['one_blunder'],
        timeControls: const ['standard', 'rapid'],
        eco: 'B,C,D',
        ratingMin: 2000,
        dateFrom: tieDay.subtract(const Duration(days: 14)),
        dateTo: tieDay,
      ),
    ];
    for (final query in base) {
      add(list, query);
      if (rareWord != null) add(list, query.copyWith(q: rareWord));
      if (query.q.isEmpty) add(list, query.copyWith(q: 'carlsen'));
    }
    // A seeded sample of three to six dimensions, alternating no search,
    // 'carlsen' and the rare word.
    final dimensions = <ReportsQuery>[
      ReportsQuery(types: const ['missed_chance']),
      ReportsQuery(types: const ['brilliant']),
      ReportsQuery(results: const ['white']),
      ReportsQuery(timeControls: const ['rapid']),
      ReportsQuery(eco: 'C'),
      ReportsQuery(eco: 'B20-B99'),
      ReportsQuery(ratingMin: 2300),
      ReportsQuery(ratingMin: 2600, ratingBasis: 'max'),
      ReportsQuery(feds: const ['NOR']),
      ReportsQuery(titles: const ['GM']),
      tieDayQuery,
      player,
      ReportsQuery(
        fideId: _carlsenFideId,
        color: 'black',
        playerResults: const ['win', 'draw'],
      ),
      if (eventTours.isNotEmpty) ReportsQuery(tourIds: eventTours),
    ];
    var seed = 1535;
    int next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed;
    }

    final variants = searchVariants();
    for (var i = 0; i < 40; i++) {
      final count = 3 + next() % 4;
      final used = <int>{};
      var merged = ReportsQuery.empty;
      while (used.length < count) {
        final index = next() % dimensions.length;
        if (!used.add(index)) continue;
        merged = _merge(merged, dimensions[index]);
      }
      final q = variants[i % variants.length];
      if (q == null) continue;
      add(list, merged.copyWith(q: q));
    }
    return list;
  }

  if (selected.contains('singles')) cases['singles'] = singles();
  if (selected.contains('pairs')) cases['pairs'] = pairs();
  if (selected.contains('higher')) cases['higher'] = higher();
  if (selected.contains('smoke')) {
    final list = <ReportsQuery>[];
    add(list, ReportsQuery(q: 'carlsen'), nonEmpty: true);
    add(list, ReportsQuery(q: 'Bård'), nonEmpty: true);
    add(list, ReportsQuery(types: const ['brilliant']), nonEmpty: true);
    add(
      list,
      ReportsQuery(
        types: const ['missed_chance'],
        dateFrom: tieDay.subtract(const Duration(days: 30)),
        dateTo: tieDay,
      ),
      nonEmpty: true,
    );
    add(
      list,
      undatedDayQuery,
      nonEmpty: true,
      check: undatedDayCheck,
      small: true,
    );
    cases['smoke'] = list;
  }
  final caseScopes = [
    for (final s in selected)
      if (s != 'fold' && s != 'edges' && cases[s] != null) s,
  ];

  // ------------------------------------------------------- Ground truth
  final truthByKey = <String, Map<String, dynamic>>{};

  Future<Map<String, dynamic>> fetchSingleTruth(
    ReportsQuery query, {
    String? extraWhere,
  }) async {
    final sql = _groundTruthSql(query, setup, extraWhere: extraWhere);
    if (Platform.environment['REPORTS_MATRIX_DUMP_SQL'] == '1') {
      File('/tmp/matrix_last.sql').writeAsStringSync(sql);
    }
    final response = await _sqlQuery(
      httpClient,
      token,
      sql,
      timeout: const Duration(minutes: 5),
    );
    return (response['result'] as Map).cast<String, dynamic>();
  }

  final truthQueries = <String, ReportsQuery>{
    for (final s in caseScopes)
      for (final query in cases[s]!) query.queryKey: query,
    if (selected.contains('edges'))
      ReportsQuery.empty.queryKey: ReportsQuery.empty,
    if (selected.contains('edges'))
      tieDayQuery.queryKey: _viaAddress(tieDayQuery),
  };
  final uniqueQueries = truthQueries.values.toList(growable: false);
  // Small batches keep each request well under the API edge's ~100 s limit;
  // a batch that still times out is split in half until it fits.
  final chunkSize =
      int.tryParse(Platform.environment['REPORTS_MATRIX_TRUTH_BATCH'] ?? '') ??
      20;
  Future<void> loadTruth(List<ReportsQuery> chunk) async {
    try {
      final response = await _sqlQuery(
        httpClient,
        token,
        _batchTruthSql(chunk, setup),
        timeout: const Duration(minutes: 10),
      );
      final rows = (response['results'] as List).cast<Map<String, dynamic>>();
      for (final row in rows) {
        final idx = (row['idx'] as num).toInt();
        truthByKey[chunk[idx].queryKey] = row;
      }
    } on _SqlGatewayError {
      if (chunk.length == 1) rethrow;
      final half = chunk.length ~/ 2;
      stdout.writeln('  truth batch of ${chunk.length} split in two');
      await loadTruth(chunk.sublist(0, half));
      await loadTruth(chunk.sublist(half));
    }
  }

  final batches = (uniqueQueries.length + chunkSize - 1) ~/ chunkSize;
  for (var start = 0; start < uniqueQueries.length; start += chunkSize) {
    final end =
        start + chunkSize > uniqueQueries.length
            ? uniqueQueries.length
            : start + chunkSize;
    final chunk = uniqueQueries.sublist(start, end);
    stdout.writeln(
      'truth batch ${start ~/ chunkSize + 1}/$batches: ${chunk.length} cases…',
    );
    await loadTruth(chunk);
  }

  // '!!!' folds to nothing: no filter. Both truths come from one statement
  // (one snapshot): reports keep arriving while the matrix runs, so truths
  // read in different batches can differ by the reports written between.
  final bangQuery = _viaAddress(ReportsQuery(q: '!!!'));
  var bang = truthByKey[bangQuery.queryKey];
  var everything = truthByKey[ReportsQuery.empty.queryKey];
  if (bang != null && everything != null) {
    final pair = await _sqlQuery(
      httpClient,
      token,
      _batchTruthSql([bangQuery, ReportsQuery.empty], setup),
      timeout: const Duration(minutes: 10),
    );
    for (final row in (pair['results'] as List).cast<Map<String, dynamic>>()) {
      if ((row['idx'] as num).toInt() == 0) {
        bang = row;
      } else {
        everything = row;
      }
    }
    record(
      {'scope': 'edges', 'query': '?q=!!!', 'expected': everything!['count']},
      [
        if (bang!['md5'] != everything['md5'])
          'q=!!! truth ${bang['count']} differs from no search '
              '${everything['count']}',
      ],
      "[edges] '!!!' folds to no filter",
    );
  }

  // ---------------------------------------------------------- Schedule
  final jobs = <(String, ReportsQuery, int)>[];
  var pages30 = 0;
  var pages7 = 0;
  for (final s in caseScopes) {
    final seen = <String>{};
    for (final query in cases[s]!) {
      if (!seen.add(query.queryKey)) continue;
      final count = (truthByKey[query.queryKey]!['count'] as num).toInt();
      jobs.add((s, query, _pageLimit));
      pages30 += count ~/ _pageLimit + 1;
      if (count <= _smallLimitMaxTruth ||
          alwaysSmall.contains(query.queryKey)) {
        jobs.add((s, query, _smallLimit));
        pages7 += count ~/ _smallLimit + 1;
      } else {
        stdout.writeln(
          'skip [$s limit=$_smallLimit] truth $count > $_smallLimitMaxTruth: '
          '$query',
        );
        results.add({
          'scope': s,
          'limit': _smallLimit,
          'query': reportsQueryUri(query).toString(),
          'expected': count,
          'skipped': 'truth $count > $_smallLimitMaxTruth',
        });
      }
    }
  }
  // Measured on prod (2026-12-21): a client-path page (full columns and
  // embeds) ~0.8 s, an id-only page ~0.25 s.
  final estimate = Duration(
    seconds:
        ((pages30 * (useClientPath ? 0.8 : 0.25) + pages7 * 0.25) / workerCount)
            .round(),
  );
  stdout.writeln(
    'schedule: ${jobs.length} walks, $pages30 pages at $_pageLimit, '
    '$pages7 pages at $_smallLimit, $workerCount workers, '
    'estimate ${estimate.inMinutes} min',
  );
  if (estimate > const Duration(minutes: 90)) {
    stdout.writeln(
      'note: the estimate is over 90 min; set REPORTS_MATRIX_WORKERS higher '
      'or run the scopes separately',
    );
  }
  if (Platform.environment['REPORTS_MATRIX_PLAN_ONLY'] == '1') {
    _writeSummary(results, totalCases, failures, totalIds, started);
    return;
  }

  // ------------------------------------------------------------- Verify
  /// Reports are written while the matrix runs, so a walk can differ from a
  /// truth read minutes earlier. The difference counts as drift only when
  /// it is a pure set difference (no duplicates, the shared ids in the
  /// truth's order) and the oracle, asked again about just those ids, now
  /// agrees with the walk: every extra id matches and no missing id does.
  /// Anything else falls through to a full fresh truth and a second walk.
  Future<bool> explainDrift(
    ReportsQuery query,
    Map<String, dynamic> expected,
    List<String> raw,
    int duplicates,
    int? countRpc,
    List<String> problems,
    Map<String, dynamic> row,
  ) async {
    final expectedIds = (expected['ids'] as List?)?.cast<String>();
    if (expectedIds == null || duplicates > 0) return false;
    final driftProblem = RegExp(
      r'^(count \d+ != \d+|md5 |missing \d+|extra \d+|count_report_games )',
    );
    if (!problems.every(driftProblem.hasMatch)) return false;
    final expectedSet = expectedIds.toSet();
    final gotSet = raw.toSet();
    final missing = expectedSet.difference(gotSet);
    final extra = gotSet.difference(expectedSet);
    final changed = missing.length + extra.length;
    if (changed == 0 || changed > 400) return false;
    final sharedGot = [
      for (final id in raw)
        if (expectedSet.contains(id)) id,
    ];
    final sharedExpected = [
      for (final id in expectedIds)
        if (gotSet.contains(id)) id,
    ];
    if (!_sameIds(sharedGot, sharedExpected)) return false;
    if (countRpc != null && (countRpc - raw.length).abs() > changed) {
      return false;
    }
    final now = await fetchSingleTruth(
      query,
      extraWhere: 'c.id in (${_sqlList({...missing, ...extra})})',
    );
    final nowIds = ((now['ids'] as List?) ?? const []).cast<String>().toSet();
    if (!extra.every(nowIds.contains) || missing.any(nowIds.contains)) {
      return false;
    }
    row['drift'] = {
      'missing': missing.take(50).toList(),
      'extra': extra.take(50).toList(),
    };
    stdout.writeln(
      'drift [$query] reconciled: ${extra.length} written and '
      '${missing.length} changed since the truth was read',
    );
    return true;
  }

  Future<void> verifyCase(
    String scopeName,
    ReportsQuery query,
    int limit,
    _ClientPath? path,
  ) async {
    final row = <String, dynamic>{
      'scope': scopeName,
      'limit': limit,
      'path': path != null ? 'client' : 'rpc',
      'query': reportsQueryUri(query).toString(),
    };
    var expected = truthByKey[query.queryKey]!;
    var lastRaw = const <String>[];
    var lastDuplicates = 0;
    int? lastCountRpc;
    final caseStarted = DateTime.now();
    Future<List<String>> attempt() async {
      final problems = <String>[];
      final expectedIds = (expected['ids'] as List?)?.cast<String>();
      final expectedCount = (expected['count'] as num).toInt();
      row['expected'] = expectedCount;
      row['undated'] = expected['undated'];
      row['unrated'] = expected['unrated'];
      final List<String> raw;
      if (path != null) {
        final walk = await _walkClient(path, query);
        raw = walk.rawIds;
        lastDuplicates = walk.duplicates;
        row['pages'] = walk.pages;
        row['items'] = walk.itemIds.length;
        row['dropped'] = walk.droppedIds.length;
        row['dropped_ids'] = walk.droppedIds.take(200).toList();
        row['page_retries'] = walk.retries;
        if (walk.droppedIds.isNotEmpty) {
          stdout.writeln(
            'drops [$scopeName] ${walk.droppedIds.length} Missed Chance '
            'scramble rows: ${walk.droppedIds.take(20).toList()} $query',
          );
        }
        problems.addAll(
          _compareIds(
            raw,
            walk.duplicates,
            expectedCount: expectedCount,
            expectedMd5: expected['md5'] as String,
            expectedIds: expectedIds,
            record: row,
          ),
        );
        for (final entry in walk.badDrops.entries) {
          problems.add('client dropped ${entry.key}: ${entry.value}');
        }
        problems.addAll(walk.cursorProblems);
        final dropped = walk.droppedIds.toSet();
        final shown = [
          for (final id in raw)
            if (!dropped.contains(id)) id,
        ];
        if (!_sameIds(shown, walk.itemIds)) {
          problems.add('client items are not the raw rows minus drops');
        }
      } else {
        final walk = await _walkRpc(supabase, query, limit: limit);
        raw = walk.ids;
        lastDuplicates = walk.duplicates;
        row['pages'] = walk.pages;
        problems.addAll(
          _compareIds(
            raw,
            walk.duplicates,
            expectedCount: expectedCount,
            expectedMd5: expected['md5'] as String,
            expectedIds: expectedIds,
            record: row,
          ),
        );
      }
      row['got'] = raw.length;
      lastRaw = raw;
      if (limit == _pageLimit) {
        // The count is read after the walk, so it is held to the walk (the
        // walk itself is held to the truth). A live list can change between
        // the two reads: one re-read, then a settled window (ending two days
        // ago or earlier) must agree exactly; a live one is noted.
        var count = await _countRpc(supabase, query);
        if (count != raw.length) count = await _countRpc(supabase, query);
        row['count_rpc'] = count;
        lastCountRpc = count;
        if (count != raw.length) {
          final to = query.dateTo;
          final settled =
              to != null &&
              to.isBefore(
                DateTime.now().toUtc().subtract(const Duration(days: 2)),
              );
          if (settled) {
            problems.add('count_report_games $count != walk ${raw.length}');
          } else {
            row['count_drift'] = count - raw.length;
            stdout.writeln(
              'note: count_report_games $count vs walk ${raw.length} on a '
              'live list: $query',
            );
          }
        }
      }
      if (mustMatch.contains(query.queryKey) && expectedCount == 0) {
        problems.add('ground truth is empty for a case that must match');
      }
      for (final check in checks[query.queryKey] ?? const <_TruthCheck>[]) {
        problems.addAll(check(expected));
      }
      final roundTrip = parseReportsQuery(reportsQueryUri(query));
      if (roundTrip != query) {
        problems.add('URL round-trip: ${reportsQueryUri(query)} -> $roundTrip');
      }
      return problems;
    }

    var problems = await attempt();
    if (problems.isNotEmpty &&
        await explainDrift(
          query,
          expected,
          lastRaw,
          lastDuplicates,
          lastCountRpc,
          problems,
          row,
        )) {
      problems = const [];
    }
    if (problems.isNotEmpty) {
      // Reports can change while the matrix runs: refresh the truth (all
      // ids) and walk once more before calling it a failure.
      stdout.writeln('retry [$scopeName limit=$limit] $query');
      expected = await fetchSingleTruth(query);
      problems = await attempt();
    }
    totalIds += (row['got'] as int?) ?? 0;
    row['seconds'] =
        DateTime.now().difference(caseStarted).inMilliseconds / 1000;
    record(
      row,
      problems,
      '[$scopeName limit=$limit ${row['path']}] ${row['got']} ids '
      '${row['pages']} pages $query',
    );
  }

  var nextJob = 0;
  var done = 0;
  Future<void> worker(int index) async {
    while (true) {
      final jobIndex = nextJob++;
      if (jobIndex >= jobs.length) return;
      final (scopeName, query, limit) = jobs[jobIndex];
      final truthCount =
          (truthByKey[query.queryKey]?['count'] as num?)?.toInt() ?? 0;
      final path =
          useClientPath &&
                  limit == _pageLimit &&
                  truthCount <= _clientPathMaxTruth
              ? clientPaths[index]
              : null;
      try {
        await verifyCase(scopeName, query, limit, path);
      } catch (error) {
        record(
          {
            'scope': scopeName,
            'limit': limit,
            'query': reportsQueryUri(query).toString(),
            'error': error.toString(),
          },
          ['error: $error'],
          '[$scopeName limit=$limit] $query',
        );
      }
      done++;
      if (done % 25 == 0) {
        final elapsed = DateTime.now().difference(started);
        stdout.writeln(
          'progress: $done/${jobs.length} walks, ${elapsed.inMinutes} min',
        );
      }
    }
  }

  await Future.wait([for (var i = 0; i < workerCount; i++) worker(i)]);

  // ------------------------------------------------------------- Edges
  if (selected.contains('edges')) {
    stdout.writeln('=== edges ===');
    // The client cut a 17-word query to 16 words, and the RPC refuses 17.
    record(
      {'scope': 'edges', 'query': '?q=$seventeen'},
      [
        if (cutWords.length > kReportsQueryMaxWords)
          'the client sent ${cutWords.length} words: ${cutQuery.q}',
        if (cutQuery.q == seventeen) 'the client did not cut 17 words',
        ...await () async {
          try {
            await supabase
                .rpc(
                  'search_report_games',
                  params: {'p_query': seventeen, 'p_limit': 1},
                )
                .select('id');
            return ['the RPC accepted 17 words'];
          } on PostgrestException catch (error) {
            return [
              if (error.code != '22023')
                '17 words: ${error.code} ${error.message}',
            ];
          }
        }(),
      ],
      '[edges] 17-word query cut to ${cutWords.length} words',
    );

    // Walks that start inside the largest tie group (cursor time exactly as
    // the RPC returns it), compared with the truth tail of the tie day.
    final tieQuery = _viaAddress(tieDayQuery);
    var tieTruth = truthByKey[tieQuery.queryKey]!;
    if (tieTruth['ids'] == null) tieTruth = await fetchSingleTruth(tieQuery);
    final tieDayIds = (tieTruth['ids'] as List).cast<String>();
    final first = tieDayIds.indexOf(tieIds.first);
    final contiguous =
        first >= 0 &&
        first + tieIds.length <= tieDayIds.length &&
        _sameIds(tieDayIds.sublist(first, first + tieIds.length), tieIds);
    record(
      {
        'scope': 'edges',
        'query': 'tie group ${setup['tie_time']}',
        'expected': tieIds.length,
      },
      [
        if (!contiguous)
          'the tie group is not one run of the tie day in contract order',
        if (tieIds.length <= _pageLimit)
          'the tie group has only ${tieIds.length} reports',
      ],
      '[edges] tie group of ${tieIds.length} at ${setup['tie_time_rpc']}',
    );
    if (contiguous) {
      for (final k in {0, 3, tieIds.length - 2}) {
        for (final limit in const [_smallLimit, _pageLimit]) {
          final expected = tieDayIds.sublist(first + k + 1);
          final walk = await _walkRpc(
            supabase,
            tieQuery,
            limit: limit,
            start: (
              lastMoveTime: setup['tie_time_rpc'] as String,
              gameId: tieIds[k],
            ),
          );
          final row = <String, dynamic>{
            'scope': 'edges',
            'limit': limit,
            'path': 'rpc',
            'query': '${reportsQueryUri(tieQuery)} after tie id #$k',
            'expected': expected.length,
            'got': walk.ids.length,
            'pages': walk.pages,
          };
          final problems = _compareIds(
            walk.ids,
            walk.duplicates,
            expectedCount: expected.length,
            expectedMd5: _md5Ids(expected),
            expectedIds: expected,
            record: row,
          );
          totalIds += walk.ids.length;
          record(
            row,
            problems,
            '[edges limit=$limit] tie day after tie id #$k: '
            '${walk.ids.length} ids',
          );
        }
      }
    }

    // The undated segment: p_after_id '' with no time starts at the
    // undated rows; ground truth is every report with no last_move_time.
    final undatedTruth = await fetchSingleTruth(
      ReportsQuery.empty,
      extraWhere: 'c.last_move_time is null',
    );
    for (final limit in const [_smallLimit, _pageLimit]) {
      final walk = await _walkRpc(
        supabase,
        ReportsQuery.empty,
        limit: limit,
        start: (lastMoveTime: null, gameId: ''),
      );
      final expectedIds = (undatedTruth['ids'] as List).cast<String>();
      final row = <String, dynamic>{
        'scope': 'edges',
        'limit': limit,
        'path': 'rpc',
        'query': 'p_after_id=""',
        'expected': expectedIds.length,
        'got': walk.ids.length,
        'pages': walk.pages,
      };
      final problems = _compareIds(
        walk.ids,
        walk.duplicates,
        expectedCount: expectedIds.length,
        expectedMd5: undatedTruth['md5'] as String,
        expectedIds: expectedIds,
        record: row,
      );
      if (expectedIds.isEmpty) problems.add('no undated report');
      totalIds += walk.ids.length;
      record(
        row,
        problems,
        '[edges limit=$limit] undated segment: ${walk.ids.length} ids',
      );
    }
  }

  _writeSummary(results, totalCases, failures, totalIds, started);
  expect(failures, 0, reason: '$failures matrix cases failed');
}

void _writeSummary(
  List<Map<String, dynamic>> results,
  int totalCases,
  int failures,
  int totalIds,
  DateTime started,
) {
  final summary = {
    'cases': totalCases,
    'failures': failures,
    'ids_compared': totalIds,
    'skipped_at_small_limit': results.where((r) => r['skipped'] != null).length,
    'minutes': DateTime.now().difference(started).inSeconds / 60,
    'finished_at': DateTime.now().toUtc().toIso8601String(),
    'results': results,
  };
  File(_resultPath).writeAsStringSync(jsonEncode(summary));
  stdout.writeln(
    'matrix done: $totalCases cases, $failures failures, '
    '$totalIds ids compared -> $_resultPath',
  );
}
