import assert from 'node:assert/strict';
import test, { afterEach, beforeEach } from 'node:test';
import worker from '../../web_worker/index.js';

const env = {
  WEB_APEX_CUTOVER: '1',
  CATALOG_SUPABASE_URL: 'https://fixture.supabase.co',
  CATALOG_ANON_KEY: 'anon',
};
const real = { fetch: globalThis.fetch, caches: globalThis.caches, now: Date.now };
let reads;
let respond;
let time;
let tasks;

beforeEach(() => {
  reads = [];
  tasks = [];
  time = 1_800_000_000_000;
  respond = () => Response.json([{ id: 'open' }, { id: 'women' }]);
  Date.now = () => time;
  const entries = new Map();
  globalThis.caches = { default: {
    async match(key) { return entries.get(key)?.clone(); },
    async put(key, response) { entries.set(key, response); },
  } };
  globalThis.fetch = async (url) => {
    reads.push(new URL(url));
    return respond(reads.length);
  };
});

afterEach(() => {
  globalThis.fetch = real.fetch;
  globalThis.caches = real.caches;
  Date.now = real.now;
});

const ask = (query, more = {}) => worker.fetch(
  new Request('https://chessever.com/api/event-tours?' + query),
  { ...env, ...more }, { waitUntil: (task) => tasks.push(task) });

test('many viewers cost one small read, and an old answer goes out while one read replaces it', async () => {
  const first = await Promise.all(Array.from({ length: 50 }, () => ask('group=wrbc')));
  for (const response of first) assert.deepEqual(await response.json(), { ids: ['open', 'women'] });
  assert.equal(reads.length, 1);
  assert.equal(reads[0].searchParams.get('select'), 'id');
  assert.equal(reads[0].searchParams.get('group_broadcast_id'), 'eq.wrbc');

  time += 14_000;
  await ask('group=wrbc&_=1');
  assert.equal(reads.length, 1);

  time += 10_000;
  respond = () => Response.json([{ id: 'knockout' }, { id: 'open' }, { id: 'women' }]);
  const stale = await Promise.all(Array.from({ length: 50 }, () => ask('group=wrbc')));
  for (const response of stale) assert.deepEqual((await response.json()).ids, ['open', 'women']);
  await Promise.all(tasks);
  assert.equal(reads.length, 2);
  assert.deepEqual((await (await ask('group=wrbc')).json()).ids, ['knockout', 'open', 'women']);
  assert.equal(reads.length, 2);
});

test('the rows of new sections are shared too, in any order of ids', async () => {
  respond = () => Response.json([{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }]);
  const rows = await (await ask('group=wrbc&ids=b,a')).json();
  assert.deepEqual(rows.tours.map((row) => row.name), ['A', 'B']);
  await ask('group=wrbc&ids=a,b');
  assert.equal(reads.length, 1);
  assert.equal(reads[0].searchParams.get('id'), 'in.(a,b)');
  assert.equal(reads[0].searchParams.get('group_broadcast_id'), 'eq.wrbc');
});

test('a failing database answers from the last minute, then 503, and the next read may succeed', async () => {
  await ask('group=wrbc');
  respond = () => new Response('down', { status: 500 });
  time += 30_000;
  assert.equal((await ask('group=wrbc')).status, 200);
  await Promise.all(tasks);
  time += 40_000;
  assert.equal((await ask('group=wrbc')).status, 503);
  respond = () => Response.json([{ id: 'open' }]);
  assert.equal((await ask('group=wrbc')).status, 200);
});

test('odd ids and the off switch never reach the database', async () => {
  for (const query of ['', 'group=a%26select=*', 'group=wrbc&ids=', 'group=wrbc&ids=a),b',
    'group=wrbc&ids=' + Array.from({ length: 21 }, (_, i) => 't' + i).join(',')]) {
    assert.equal((await ask(query)).status, 404, query);
  }
  assert.deepEqual(await (await ask('group=wrbc', { EVENT_TOURS: 'off' })).json(), { off: true });
  assert.equal(reads.length, 0);
});
