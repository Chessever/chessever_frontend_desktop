// Optional first paint for a new browser. Never embed configuration or source errors.
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { parseEnv } from 'node:util';

const fideUrl = 'https://ratings.fide.com/a_top_fed_list.php?list=open';
const directoryUrl = 'https://chessever.com/api/chess-players/federations';
const controls = ['classical', 'rapid', 'blitz'];
const groups = ['rating-leaders', 'women-leaders', 'junior-prospects', 'girls-prospects'];
const ratings = ['rating', 'rapid_rating', 'blitz_rating'];
const fields = ['fideid', 'name', 'title', 'country', ...ratings];
const playerCount = 5;
const sha256 = /^[a-f0-9]{64}$/;
const markerFields = [
  'revision', 'period:payload->>periodCode', 'stamp:payload->>importedAt', 'sources:payload->sourceHashes',
  ...controls.map(control => control + ':payload->controls->' + control + '->activePlayers'),
].join(',');

export function parsePublicConfig(text) {
  const input = text.trim();
  const { SUPABASE_URL, SUPABASE_ANON_KEY } =
    input.startsWith('{') ? JSON.parse(input) : parseEnv(input);
  return { SUPABASE_URL, SUPABASE_ANON_KEY };
}

function publicReader({ SUPABASE_URL, SUPABASE_ANON_KEY }, read) {
  const origin = new URL(SUPABASE_URL);
  if (origin.protocol !== 'https:' || origin.username || origin.password ||
      typeof SUPABASE_ANON_KEY !== 'string' || !SUPABASE_ANON_KEY.trim()) return null;
  const headers = { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + SUPABASE_ANON_KEY };
  return (table, query) => {
    const url = new URL('/rest/v1/' + table, origin);
    url.search = new URLSearchParams(query);
    return read(url, headers);
  };
}

// Mirror ranking-list-version.ts. Distinct Postgres imports can share a millisecond.
function importMicros(value) {
  if (typeof value !== 'string') return NaN;
  const parts = /^(20\d\d)-(\d\d)-(\d\d)T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.(\d{1,6}))?(?:Z|[+-]\d\d:\d\d)$/.exec(value);
  if (!parts || +parts[3] > new Date(Date.UTC(+parts[1], +parts[2], 0)).getUTCDate()) return NaN;
  return Date.parse(value) * 1000 + Number((parts[4] ?? '').padEnd(6, '0').slice(3));
}

async function ratingBatch(rest, now) {
  const [publication, sample] = await Promise.all([
    rest('fide_rating_publication', { id: 'eq.current', select: markerFields }),
    rest('chess_players', { select: 'updated_at', rating: 'gt.0', order: 'rating.desc,fideid.asc', limit: 100 }),
  ]);
  if (!Array.isArray(publication) || publication.length !== 1 ||
      !Array.isArray(sample) || sample.length !== 100) return null;
  const marker = publication[0];
  if (typeof marker?.revision !== 'string' || !sha256.test(marker.revision) ||
      !/^(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)\d{2}$/.test(marker.period) ||
      !marker.sources || typeof marker.sources !== 'object' || Array.isArray(marker.sources)) return null;
  for (const control of controls) {
    const hash = marker.sources[control];
    if (typeof hash !== 'string' || !sha256.test(hash) ||
        !Number.isInteger(marker[control]) || marker[control] < 100_000) return null;
  }
  const raw = sample[0]?.updated_at;
  if (!sample.every(row => row?.updated_at === raw)) return null;
  const published = importMicros(marker.stamp);
  const stamp = importMicros(raw);
  if (!Number.isFinite(published) || !Number.isFinite(stamp)) return null;
  if (stamp === published) return { stamp, revision: marker.revision };
  // The public data import can precede the publication. Use the backend's
  // stable batch identifier only after that newer import has settled.
  if (stamp < published || stamp > (now - 86_400_000) * 1000) return null;
  return { stamp, revision: createHash('sha256').update('chessever-ranking-batch-v1:' + raw).digest('hex') };
}

async function playerCard(rest, control, group, cutoff, stamp) {
  const prefix = control === 'classical' ? '' : control + '_';
  const rating = prefix + 'rating';
  // Match rankingPopulation and the total ordering in chess-player-categories.ts.
  const query = {
    select: [...fields, 'updated_at'].join(','),
    fideid: 'not.is.null',
    [rating]: 'gt.0',
    or: '(flag.is.null,flag.not.ilike.*i*)',
    order: rating + '.desc,' + prefix + 'games.desc.nullslast,name.asc,fideid.asc',
    limit: playerCount,
  };
  if (group === 'women-leaders' || group === 'girls-prospects') query.sex = 'eq.F';
  if (group.endsWith('-prospects')) query.birthday = 'gte.' + cutoff;
  const rows = await rest('chess_players', query);
  if (!Array.isArray(rows) || rows.length !== playerCount ||
      !rows.every((row, index) =>
        Number.isSafeInteger(row?.fideid) && row.fideid > 0 &&
        typeof row.name === 'string' && row.name.trim() && row.name.length <= 180 &&
        (row.title === null || (typeof row.title === 'string' && row.title.length <= 12)) &&
        (row.country === null || (typeof row.country === 'string' && /^[A-Z]{3}$/.test(row.country))) &&
        ratings.every(key => row[key] === null || (Number.isSafeInteger(row[key]) && row[key] >= 0)) &&
        row[rating] > 0 && (index === 0 || row[rating] <= rows[index - 1][rating]) &&
        importMicros(row.updated_at) === stamp) ||
      new Set(rows.map(row => row.fideid)).size !== playerCount) return null;
  return rows.map(row => Object.fromEntries(fields.map(key => [key, row[key]])));
}

async function federationLeaders(read) {
  let data = (await read(fideUrl))?.data;
  if (data == null) {
    // Hosted builds can lose access to FIDE. The public directory also
    // serves an older emergency fallback, so require the verified digest.
    const directory = (await read(directoryUrl))?.federations;
    if (directory) {
      data = directory.filter(row => row?.rank != null)
        .map(row => [row.code, row.topTenAverage, row.rank]);
    }
  }
  if (!Array.isArray(data) || data.length < 150) return [];
  // Use the same federation codes as the Flutter directory. FIDE currently
  // returns [code, average, rank, ...] and previously used [rank, name, average, code].
  const identities = readFileSync(new URL('../lib/desktop/rankings/federation_identities.dart', import.meta.url), 'utf8');
  const known = new Set(Array.from(identities.matchAll(/'[a-z0-9-]+':\s*\(\s*'([A-Z]{3})',/g), match => match[1]));
  const seen = new Set();
  const rows = [];
  for (const row of data) {
    if (!Array.isArray(row)) return [];
    const current = /^[a-z]{3}$/i.test(String(row[0]).trim());
    const code = String(row[current ? 0 : 3]).trim().toUpperCase();
    const rank = Number(row[current ? 2 : 0]);
    const topTenAverage = Number(row[current ? 1 : 2]);
    if (!/^[A-Z]{3}$/.test(code) || seen.has(code) ||
        !Number.isSafeInteger(rank) || rank <= 0 ||
        !Number.isSafeInteger(topTenAverage) || topTenAverage <= 0) return [];
    seen.add(code);
    if (rank <= 10 && !known.has(code)) return [];
    if (known.has(code)) rows.push({ code, rank, topTenAverage });
  }
  if (rows.length < 150) return [];
  rows.sort((a, b) => a.rank - b.rank);
  const top = rows.slice(0, 10);
  return rows[10].rank > 10 && top.every((row, i) => row.rank === i + 1) ? top : [];
}

// Last successful FIDE top ten from a trusted build. This is only a preview.
// A different player import or UTC month makes it ineligible immediately.
function savedFederations(revision, now) {
  try {
    const file = new URL('./federation_preview.json', import.meta.url);
    const { captured, playerRevision, topTen } = JSON.parse(readFileSync(file, 'utf8'));
    if (revision !== playerRevision || !sha256.test(revision) || !(Date.parse(captured) <= now) ||
        captured.slice(0, 7) !== new Date(now).toISOString().slice(0, 7)) return [];
    const rows = Object.entries(topTen).map(([code, topTenAverage], i) =>
      ({ code, rank: i + 1, topTenAverage }));
    return rows.length === 10 && rows.every(({ code, topTenAverage }, i) =>
      /^[A-Z]{3}$/.test(code) && Number.isSafeInteger(topTenAverage) && topTenAverage > 0 &&
      (!i || topTenAverage <= rows[i - 1].topTenAverage)) ? rows : [];
  } catch {
    return [];
  }
}

export async function generateRankingsSnapshot(config, fetchImpl = globalThis.fetch,
  { now = Date.now(), timeoutMs = 15000 } = {}) {
  const controller = new AbortController();
  const { signal } = controller;
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  async function read(url, headers) {
    try {
      const response = await fetchImpl(url, {
        headers, redirect: 'error', signal: AbortSignal.any([signal, AbortSignal.timeout(5000)]),
      });
      if (!response.ok) return null;
      const body = JSON.parse((await response.text()).replace(/^\uFEFF/, ''));
      if (url === directoryUrl) {
        const digest = response.headers.get('X-Ranking-Revision');
        if (!Array.isArray(body?.federations) || !sha256.test(digest) ||
            createHash('sha256').update(JSON.stringify(body.federations)).digest('hex') !== digest) return null;
      }
      return body;
    } catch {
      return null;
    }
  }

  const cards = {};
  let revision = null;
  let federations = [];
  async function loadPlayers() {
    const rest = publicReader(config, read);
    if (!rest) return;
    const batch = await ratingBatch(rest, now);
    if (!batch || signal.aborted) return;
    const cutoff = new Date(now).getUTCFullYear() - 20;
    // Three sequential queues plus the independent federation request.
    await Promise.all(controls.map(async control => {
      for (const group of groups) {
        if (signal.aborted) return;
        const rows = await playerCard(rest, control, group, cutoff, batch.stamp);
        if (rows && !signal.aborted) {
          revision = batch.revision;
          cards[control + '-' + group] = rows;
        }
      }
    }));
  }
  try {
    await Promise.race([
      new Promise(resolve => signal.addEventListener('abort', resolve, { once: true })),
      Promise.allSettled([
        loadPlayers(),
        federationLeaders(read).then(rows => { federations = rows; }),
      ]),
    ]);
  } finally {
    clearTimeout(timer);
  }
  if (!federations.length && revision) federations = savedFederations(revision, now);
  if (!revision && !federations.length) return null;
  return { saved: now, revision, cards, federations };
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  let snapshot;
  try {
    const config = parsePublicConfig(readFileSync(process.env.WEB_PUBLIC_CONFIG, 'utf8'));
    snapshot = await generateRankingsSnapshot(config);
  } catch {
    // A build without a snapshot uses the usual runtime reads.
  }
  try {
    const defines = snapshot ? { CHESSEVER_RANKINGS_START: JSON.stringify(snapshot) } : {};
    writeFileSync(process.argv[2], JSON.stringify(defines));
    console.log('Rankings snapshot', Object.keys(snapshot?.cards ?? {}).length, 'cards,',
      snapshot?.federations.length ?? 0, 'federations');
  } catch {
    console.log('Rankings snapshot skipped');
  }
}
