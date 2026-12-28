import { appShell, boundedJson, escape } from './app_shell.js';
import { fallbackHead, missingPage } from './public_seo.js';

const clean = value => typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';

// Match the anonymous CollectionsReader requests. Never use a viewer's
// credentials, the sign-in preview service role, or a publisher endpoint.
async function catalog(env, kind, authorId, signal, offset = 0) {
  const origin = env.CATALOG_SUPABASE_URL;
  const key = env.CATALOG_ANON_KEY;
  if (!key || !/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) throw new Error('No catalog');
  const url = new URL('/functions/v1/gamebase-proxy/api/collections/catalog/' + kind, origin);
  url.search = new URLSearchParams({ ...(authorId ? { authorId } : {}), offset: String(offset), limit: '40', offers: 'stripe' });
  const response = await fetch(url, {
    headers: { Accept: 'application/json', apikey: key, Authorization: 'Bearer ' + key },
    // Workers refuse 'error'. A redirect is not ok below: no answer.
    redirect: 'manual', signal,
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error('Catalog unavailable');
  }
  const { status, data } = await boundedJson(response, 1_000_000);
  if (status === 'error' || !Array.isArray(data?.items) || !Number.isInteger(data.total)) {
    throw new Error('Invalid catalog');
  }
  return data;
}

// Enumerate only published profiles returned by the anonymous catalog.
export async function publishedAuthorIds(env) {
  const ids = new Set();
  const signal = AbortSignal.timeout(10000);
  let offset = 0;
  for (;;) {
    const { items, total } = await catalog(env, 'authors', null, signal, offset);
    for (const author of items) {
      if (clean(author?.name) && /^(account|credit):[a-f0-9]{32}$/.test(author.id)) ids.add(author.id);
    }
    offset += items.length;
    if (offset >= total) return ids;
    if (!items.length || total > 50000) throw new Error('Incomplete author inventory');
  }
}

export async function loadAuthorDocument(env, page) {
  const { authorId, canonical } = page;
  try {
    const signal = AbortSignal.timeout(4000);
    const authors = await catalog(env, 'authors', authorId, signal);
    if (!authors.items.length && authors.total === 0) return missingPage(404);
    const author = authors.items.find(item => item?.id === authorId);
    const name = clean(author?.name);
    if (!name) throw new Error('No matching catalog identity');
    const books = await catalog(env, 'books', authorId, signal).catch(() => null);
    const links = [];
    for (const book of books?.items ?? []) {
      if ((book?.authorId && book.authorId !== authorId) || !clean(book?.title) ||
          typeof book.slug !== 'string' || !/^[a-z0-9][a-z0-9-]{0,119}$/.test(book.slug)) continue;
      links.push(`<li><a href="collections/${book.slug}">${escape(book.title)}</a></li>`);
    }
    const about = clean(author.about);
    const description = (about || `Browse published chess collections by ${name} on ChessEver.`).slice(0, 240);
    const title = name + ' | Chess Collections';
    const head = fallbackHead({ source: new URL(canonical), title, canonical, description, type: 'profile' }) +
      '<meta name="robots" content="index, follow">';
    const schema = [{
      '@type': 'ProfilePage', url: canonical, name: title, description,
      mainEntity: { '@type': 'Person', name, url: canonical },
    }];
    const markup = appShell('/collections', name,
      `<article><h1>${escape(name)}</h1><p>${escape(about || description)}</p>` +
      (links.length ? `<h2>Published collections</h2><ul>${links.join('')}</ul>` : '') +
      '<a href="app/collections">Browse all collections</a></article>');
    return { head, schema, canonical, markup };
  } catch {
    // Allow Flutter to retry while asking crawlers to revisit an outage.
    return { status: 503, markup: '' };
  }
}
