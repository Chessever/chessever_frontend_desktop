import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { generateRankingsSnapshot, parsePublicConfig } from '../../scripts/rankings_snapshot.mjs';

const config = { SUPABASE_URL: 'https://public.example', SUPABASE_ANON_KEY: 'public-test-key' };
const now = Date.UTC(2027, 0, 1);
const stamp = '2026-12-31T00:00:00+00:00';
const revision = 'ab'.repeat(32);
const marker = {
  revision, period: 'DEC26', stamp: '2026-12-31T00:00:00Z',
  sources: { classical: '1'.repeat(64), rapid: '2'.repeat(64), blitz: '3'.repeat(64) },
  classical: 200_000, rapid: 150_000, blitz: 100_000,
};
const sample = Array.from({ length: 100 }, () => ({ updated_at: stamp }));
const players = Array.from({ length: 5 }, (_, i) => ({
  fideid: i + 1, name: 'Player ' + i, title: i ? 'GM' : null, country: 'POL',
  rating: 2800 - i, rapid_rating: 2750 - i, blitz_rating: 2700 - i,
  updated_at: stamp, extra: 'discard this',
}));
const identities = readFileSync(new URL('../../lib/desktop/rankings/federation_identities.dart', import.meta.url), 'utf8');
const codes = Array.from(identities.matchAll(/'[a-z0-9-]+':\s*\(\s*'([A-Z]{3})',/g), match => match[1]);
const directory = codes.slice(0, 150).map((code, i) => i % 2
  ? [String(i + 1), 'country', String(2700 - i), code]
  : [code.toLowerCase(), String(2700 - i), String(i + 1), 0, 'html', 'iso']);

function mock({ publication = [marker], batch = sample, card = () => players, federations = directory } = {}) {
  const calls = [];
  let active = 0;
  let peak = 0;
  return {
    calls,
    get peak() { return peak; },
    async fetch(input, init) {
      const url = new URL(input);
      const query = Object.fromEntries(url.searchParams);
      calls.push({ url, query, ...init });
      peak = Math.max(peak, ++active);
      try {
        await new Promise(resolve => setImmediate(resolve));
        if (url.hostname === 'ratings.fide.com') {
          return new Response('\uFEFF' + JSON.stringify({ data: [...federations].reverse() }));
        }
        if (url.pathname === '/rest/v1/fide_rating_publication') return Response.json(publication);
        if (query.select === 'updated_at') return Response.json(batch);
        const result = await card(query, init.signal);
        return result instanceof Response ? result : Response.json(result);
      } finally {
        active--;
      }
    },
  };
}

test('web config reads only the two public fields from JSON or dotenv', () => {
  assert.deepEqual(parsePublicConfig(JSON.stringify({ ...config, OTHER: 'ignored' })), config);
  assert.deepEqual(parsePublicConfig(
    '# comment\nSUPABASE_URL="https://public.example"\nSUPABASE_ANON_KEY=public-test-key\nOTHER=ignored',
  ), config);
});

test('a single published batch yields all twelve ordered active cards and the FIDE top ten', async () => {
  const api = mock();
  const data = await generateRankingsSnapshot(config, api.fetch, { now });
  assert.equal(data.saved, now);
  assert.equal(data.revision, revision);
  assert.equal(Object.keys(data.cards).length, 12);
  assert.deepEqual(data.federations, codes.slice(0, 10).map((code, i) =>
    ({ code, rank: i + 1, topTenAverage: 2700 - i })));
  assert.ok(api.peak <= 4);
  assert.equal(api.calls.length, 15);
  const fide = api.calls.find(call => call.url.hostname === 'ratings.fide.com');
  assert.equal(fide.url.href, 'https://ratings.fide.com/a_top_fed_list.php?list=open');
  assert.equal(fide.headers, undefined);
  const rest = api.calls.filter(call => call !== fide);
  for (const call of rest) {
    assert.equal(call.url.origin, config.SUPABASE_URL);
    assert.equal(call.headers.apikey, config.SUPABASE_ANON_KEY);
    assert.equal(call.redirect, 'error');
  }
  assert.deepEqual(rest.find(call => call.url.pathname.endsWith('/fide_rating_publication')).query,
    { id: 'eq.current', select: 'revision,period:payload->>periodCode,stamp:payload->>importedAt,' +
      'sources:payload->sourceHashes,classical:payload->controls->classical->activePlayers,' +
      'rapid:payload->controls->rapid->activePlayers,blitz:payload->controls->blitz->activePlayers' });
  assert.deepEqual(rest.find(call => call.query.select === 'updated_at').query,
    { select: 'updated_at', rating: 'gt.0', order: 'rating.desc,fideid.asc', limit: '100' });
  const reads = rest.filter(call => call.query.limit === '5');
  for (const list of ['classical', 'rapid', 'blitz']) {
    const prefix = list === 'classical' ? '' : list + '_';
    for (const group of ['rating-leaders', 'women-leaders', 'junior-prospects', 'girls-prospects']) {
      assert.deepEqual(data.cards[list + '-' + group],
        players.map(({ updated_at, extra, ...row }) => row));
      const matches = reads.filter(({ query }) => query[prefix + 'rating'] &&
        Boolean(query.sex) === /women|girls/.test(group) &&
        Boolean(query.birthday) === group.endsWith('prospects'));
      assert.equal(matches.length, 1);
      assert.equal(matches[0].url.pathname, '/rest/v1/chess_players');
      assert.deepEqual(matches[0].query, {
        select: 'fideid,name,title,country,rating,rapid_rating,blitz_rating,updated_at',
        fideid: 'not.is.null', [prefix + 'rating']: 'gt.0',
        or: '(flag.is.null,flag.not.ilike.*i*)',
        order: prefix + 'rating.desc,' + prefix + 'games.desc.nullslast,name.asc,fideid.asc',
        limit: '5',
        ...(/women|girls/.test(group) && { sex: 'eq.F' }),
        ...(group.endsWith('prospects') && { birthday: 'gte.2007' }),
      });
    }
  }
  assert.ok(!JSON.stringify(data).includes(config.SUPABASE_ANON_KEY));
});

test('a one-microsecond newer batch must be settled for 24 hours and uses its raw timestamp', async () => {
  const raw = '2026-12-31T00:00:00.000001+00:00';
  const api = mock({
    batch: sample.map(() => ({ updated_at: raw })),
    card: () => players.map(row => ({ ...row, updated_at: '2026-12-31T01:00:00.000001+01:00' })),
  });
  const early = await generateRankingsSnapshot(config, api.fetch, { now });
  assert.equal(early.revision, null);
  assert.deepEqual(early.cards, {});
  assert.equal(early.federations.length, 10);
  const settled = await generateRankingsSnapshot(config, api.fetch, { now: now + 1 });
  assert.equal(settled.revision, createHash('sha256').update('chessever-ranking-batch-v1:' + raw).digest('hex'));
  assert.equal(Object.keys(settled.cards).length, 12);
});

test('a matching timestamp requires a valid period, source hashes and active counts for every control', async () => {
  for (const override of [
    { period: 'XYZ26' }, { sources: null }, { sources: [] },
    ...['classical', 'rapid', 'blitz'].flatMap(control => [
      { sources: { ...marker.sources, [control]: 'A'.repeat(64) } },
      { sources: { ...marker.sources, [control]: undefined } },
      { [control]: 99_999 }, { [control]: '200000' }, { [control]: 100_000.5 },
    ]),
  ]) {
    const api = mock({ publication: [{ ...marker, ...override }] });
    const data = await generateRankingsSnapshot(config, api.fetch, { now });
    assert.equal(data.revision, null);
    assert.equal(api.calls.length, 3);
  }
});

test('missing, older, mixed, incomplete or unverified player batches leave federations independent', async () => {
  for (const options of [
    { publication: [] },
    { publication: [{ ...marker, revision: 'INVALID' }] },
    { publication: [{ ...marker, stamp: '2026-12-31T00:00:00.000001Z' }] },
    { publication: [{ ...marker, stamp: '2026-12-31T00:00:00.0000000Z' }] },
    { publication: [{ ...marker, stamp: '2026-02-29T00:00:00Z' }] },
    { publication: [{ ...marker, stamp: 'invalid' }] },
    { batch: sample.slice(1) },
    { batch: [...sample.slice(1), { updated_at: '2026-12-31T00:00:00.000001Z' }] },
  ]) {
    const api = mock(options);
    const data = await generateRankingsSnapshot(config, api.fetch, { now });
    assert.deepEqual(data.cards, {});
    assert.equal(data.revision, null);
    assert.equal(data.federations.length, 10);
    assert.equal(api.calls.length, 3);
  }
});

test('discard a failed, malformed or misaligned card without dropping other cards', async () => {
  const api = mock({ card: query => {
    if (query.rating && query.sex && query.birthday) return players.slice(1);
    if (query.rating && query.sex) return [...players.slice(1), players[4]];
    if (query.rapid_rating && query.sex && query.birthday) throw new Error('unavailable');
    if (query.rapid_rating && query.sex) return new Response('offline', { status: 503 });
    if (query.blitz_rating && query.sex && query.birthday) return [{ ...players[0], blitz_rating: null }, ...players.slice(1)];
    if (query.blitz_rating && query.sex) return [{ ...players[0], updated_at: '2026-12-31T00:00:00.000001Z' }, ...players.slice(1)];
    return players;
  } });
  const data = await generateRankingsSnapshot(config, api.fetch, { now });
  assert.equal(data.revision, revision);
  assert.equal(Object.keys(data.cards).length, 6);
  assert.ok(Object.keys(data.cards).every(slug => !/women|girls/.test(slug)));
});

test('reject incomplete, duplicated or non-contiguous federation tables independently', async () => {
  for (const federations of [
    directory.slice(0, 149),
    [...directory, directory[0]],
    [...directory, []],
    [[codes[0], 2700, 11], ...directory.slice(1)],
    [...directory, [codes[150], 2600, 10]],
    [...directory, ['ZZZ', 2700, 1]],
  ]) {
    const data = await generateRankingsSnapshot(config, mock({ federations }).fetch, { now });
    assert.deepEqual(data.federations, []);
    assert.equal(Object.keys(data.cards).length, 12);
  }
});

test('when FIDE is offline, require a verified digest from the public directory', async () => {
  const federations = codes.slice(0, 150).map((code, i) => ({ code, rank: i + 1, topTenAverage: 2700 - i }));
  federations.push({ code: codes[150], rank: null, topTenAverage: null });
  const hash = createHash('sha256').update(JSON.stringify(federations)).digest('hex');
  for (const digest of [null, 'a'.repeat(64), hash]) {
    const data = await generateRankingsSnapshot(config, async (url, init) => {
      if (new URL(url).hostname === 'ratings.fide.com') return new Response(null, { status: 503 });
      if (new URL(url).hostname === 'chessever.com') {
        assert.equal(init.headers, undefined);
        assert.equal(init.redirect, 'error');
        return Response.json({ federations }, { headers: digest ? { 'X-Ranking-Revision': digest } : {} });
      }
      return mock().fetch(url, init);
    }, { now });
    assert.deepEqual(data.federations, digest === hash ? federations.slice(0, 10) : []);
  }
});

test('offline backup is scoped to the verified player import and month, and live rows win', async () => {
  const saved = JSON.parse(readFileSync(new URL('../../scripts/federation_preview.json', import.meta.url), 'utf8'));
  const captured = Date.parse(saved.captured);
  const next = new Date(captured);
  next.setUTCMonth(next.getUTCMonth() + 1, 1);
  const run = (time, key, offline = true) => {
    const api = mock({ publication: [{ ...marker, revision: key }] });
    return generateRankingsSnapshot(config, (url, init) => {
      if (offline && new URL(url).origin !== config.SUPABASE_URL) throw new Error('offline');
      return api.fetch(url, init);
    }, { now: time });
  };
  const data = await run(captured, saved.playerRevision);
  assert.equal(data.federations.length, 10);
  assert.deepEqual(data.federations, Object.entries(saved.topTen).map(([code, topTenAverage], i) =>
    ({ code, rank: i + 1, topTenAverage })));
  assert.deepEqual((await run(next.getTime(), saved.playerRevision)).federations, []);
  assert.deepEqual((await run(captured - 1, saved.playerRevision)).federations, []);
  assert.deepEqual((await run(captured, revision)).federations, []);
  assert.equal((await run(captured, saved.playerRevision, false)).federations[0].code, codes[0]);
});

test('refuse plaintext REST and tolerate source failures', async () => {
  const api = mock();
  const onlyFide = await generateRankingsSnapshot({ ...config, SUPABASE_URL: 'http://public.example' }, api.fetch, { now });
  assert.equal(onlyFide.federations.length, 10);
  assert.equal(api.calls.length, 1);
  assert.equal(await generateRankingsSnapshot(config, async () => { throw new Error('offline'); }), null);
});

test('the deadline aborts all in-flight requests and keeps completed sections', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const pending = [];
  const blocked = mock({ card: (_, signal) => new Promise((_, reject) => {
    pending.push(signal);
    signal.addEventListener('abort', () => reject(signal.reason), { once: true });
  }) });
  const result = generateRankingsSnapshot(config, blocked.fetch, { now });
  // Two mock turns finish the marker and directory, then start all three cards.
  await new Promise(resolve => setImmediate(resolve));
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(pending.length, 3);
  t.mock.timers.tick(15000);
  const partial = await result;
  assert.equal(partial.federations.length, 10);
  assert.equal(partial.revision, null);
  assert.ok(pending.every(signal => signal.aborted));
});
