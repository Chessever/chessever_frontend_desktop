// node --test web_worker/legacy_hosts.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import worker, { handleLegacyHost } from './legacy_hosts.js';

const OLD = 'https://broadcast.chessever.com';
const noFetch = async () => { throw new Error('unexpected fetch'); };
const API = 'https://api.broadcast.chessever.com/api/broadcast/';
// Answers the round and slug lookups from a fixture map; anything else 404s.
const broadcastApi = (answers) => async (url) => {
  assert.ok(url.startsWith(API), url);
  const tour = answers[url.slice(API.length)];
  return tour ? Response.json({ tour }) : new Response('{}', { status: 404 });
};
const CHARLOTTE = { id: 'EdzUoc3I', slug: 'charlotte-winter-2026-gm-norm-invitational' };
const roundApi = (tour) => broadcastApi(tour ? { 'round/j6wRGV4s': tour } : {});

async function location(path, { fetchImpl = noFetch, method = 'GET' } = {}) {
  const res = await handleLegacyHost(new Request(OLD + path, { method }), { fetchImpl });
  return [res.status, res.headers.get('Location')];
}

test('root and list filters open the chessever.com directory in one hop', async () => {
  assert.deepEqual(await location('/'), [301, 'https://chessever.com/?tab=current']);
  assert.deepEqual(await location('/?status=past'), [301, 'https://chessever.com/?tab=past']);
  assert.deepEqual(await location('/?q=norway'), [301, 'https://chessever.com/broadcast?q=norway']);
});

test('a bare tour slug opens its newest tour, without a permanent redirect', async () => {
  const fetchImpl = broadcastApi({ [`slug/${CHARLOTTE.slug}`]: CHARLOTTE });
  assert.deepEqual(await location(`/${CHARLOTTE.slug}?tab=standings`, { fetchImpl }),
    [302, `https://chessever.com/broadcast/${CHARLOTTE.slug}/EdzUoc3I?tab=standings`]);
  // Unknown slugs and API outages leave the decision to chessever.com.
  assert.deepEqual(await location('/unknown-slug', { fetchImpl }),
    [302, 'https://chessever.com/broadcast/unknown-slug']);
  assert.deepEqual(await location('/a/b/c/d/e', { fetchImpl }),
    [302, 'https://chessever.com/broadcast/a']);
});

test('tour ids keep their path and query', async () => {
  assert.deepEqual(await location('/charlotte-winter-gm/EdzUoc3I?embed=1&tab=standings'),
    [301, 'https://chessever.com/broadcast/charlotte-winter-gm/EdzUoc3I?embed=1&tab=standings']);
  assert.deepEqual(await location('/naj/dMYFuGpg/player/2093596'),
    [301, 'https://chessever.com/broadcast/naj/dMYFuGpg/player/2093596']);
  assert.deepEqual(await location('/naj/dMYFuGpg/team/Team%20A'),
    [301, 'https://chessever.com/broadcast/naj/dMYFuGpg/team/Team%20A']);
  assert.deepEqual(await location('/naj/dMYFuGpg/round/j6wRGV4s'),
    [301, 'https://chessever.com/broadcast/naj/dMYFuGpg/round/j6wRGV4s']);
});

test('a round link is resolved to its tour through the broadcast API', async () => {
  const fetchImpl = roundApi({ id: 'hRoHDppu', slug: 'copa-mercosur-2026-itt' });
  assert.deepEqual(await location('/copa-mercosur-2026-itt/round-5/j6wRGV4s?embed', { fetchImpl }),
    [301, 'https://chessever.com/broadcast/copa-mercosur-2026-itt/hRoHDppu/round/j6wRGV4s?embed']);
});

test('an unknown round falls back to its event without a cached redirect', async () => {
  const res = await handleLegacyHost(new Request(`${OLD}/${CHARLOTTE.slug}/round-1/j6wRGV4s`),
    { fetchImpl: broadcastApi({ [`slug/${CHARLOTTE.slug}`]: CHARLOTTE }) });
  assert.equal(res.status, 302);
  assert.equal(res.headers.get('Location'), `https://chessever.com/broadcast/${CHARLOTTE.slug}/EdzUoc3I`);
  assert.equal(res.headers.get('Cache-Control'), 'no-store');
  const down = await handleLegacyHost(new Request(`${OLD}/some-event/round-1/j6wRGV4s`),
    { fetchImpl: async () => { throw new Error('offline'); } });
  assert.equal(down.status, 302);
});

test('Lichess-shaped game links open the game', async () => {
  assert.deepEqual(await location('/naj/round-1/j6wRGV4s/AbCd1234'),
    [301, 'https://chessever.com/games/AbCd1234']);
});

test('organizer desk and app pages land on their new homes', async () => {
  const cases = {
    '/new': '/account/broadcast/new',
    '/mine': '/account/broadcast',
    '/docs': '/account/broadcast/docs',
    '/account': '/account#broadcast-api',
    '/admin': '/account/broadcast',
    '/admin/docs': '/account/broadcast/admin-docs',
    '/admin/writers': '/account/broadcast/servers',
    '/admin/servers': '/account/broadcast/servers',
    '/admin/repair/EdzUoc3I': '/account/broadcast/repair/EdzUoc3I',
    '/admin/repair/game/AbCd1234': '/account/broadcast/repair/game/AbCd1234',
    '/manage/EdzUoc3I': '/account/broadcast/manage/EdzUoc3I',
    '/manage/EdzUoc3I/parent': '/account/broadcast/manage/EdzUoc3I/parent',
    '/settings': '/app/settings',
    '/signin?next=%2Fnew': '/broadcast/signin?next=%2Fnew',
    '/editor': '/broadcast/editor',
    '/player/1503014': '/player/1503014',
    '/player/not-a-fide-id': '/?tab=current',
    '/gamebase-api/x': '/?tab=current',
    '/favicon.ico': '/favicon.ico',
  };
  for (const [from, to] of Object.entries(cases)) {
    assert.deepEqual(await location(from), [301, `https://chessever.com${to}`], from);
  }
});

test('the API is proxied with method and body, installers redirect to the API host', async () => {
  let seen;
  const fetchImpl = async (request) => {
    seen = request;
    return new Response('ok', { status: 201 });
  };
  const res = await handleLegacyHost(new Request(`${OLD}/api/admin/round/abc/push?x=1`, {
    method: 'POST', body: '1. e4', headers: { Authorization: 'Bearer fixture' },
  }), { fetchImpl });
  assert.equal(res.status, 201);
  assert.equal(seen.url, 'https://api.broadcast.chessever.com/api/admin/round/abc/push?x=1');
  assert.equal(seen.method, 'POST');
  assert.equal(seen.headers.get('Authorization'), 'Bearer fixture');
  assert.equal(await seen.text(), '1. e4');

  assert.deepEqual(await location('/install.sh?v=2'), [307, 'https://api.broadcast.chessever.com/install.sh?v=2']);
  assert.deepEqual(await location('/releases/latest.json'), [307, 'https://api.broadcast.chessever.com/releases/latest.json']);
});

test('writes outside the API are refused; malformed paths still redirect home', async () => {
  assert.deepEqual(await location('/new', { method: 'POST' }), [404, null]);
  assert.deepEqual(await location('/%E0%A4%A'), [301, 'https://chessever.com/?tab=current']);
});

test('only the two legacy hosts are answered', async () => {
  assert.equal((await worker.fetch(new Request('https://chessever.com/'))).status, 404);
  const res = await worker.fetch(new Request('https://broadcasting.chessever.com/new'));
  assert.equal(res.headers.get('Location'), 'https://chessever.com/account/broadcast/new');
});
