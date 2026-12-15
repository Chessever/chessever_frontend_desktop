const SITE = 'https://chessever.com';
const PROFILE = /^\/player\/([a-z\d][a-z\d-]{0,199})\/([1-9]\d{0,15}(?:-reused)?|memorial-[a-f0-9]{16})(?:\/overview)?\/?$/;

export function playerDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept))) return null;
  const match = PROFILE.exec(url.pathname);
  if (!match) return null;
  const [, slug, identity] = match;
  return { canonical: `${SITE}/player/${slug}/${identity}`, identity };
}

function hasType(node, type) {
  return node?.['@type'] === type || (Array.isArray(node?.['@type']) && node['@type'].includes(type));
}

function profileGraph(raw, identity) {
  let schema;
  try { schema = JSON.parse(raw); } catch { return null; }
  if (!Array.isArray(schema?.['@graph'])) return null;
  const nodes = schema['@graph'];
  const page = nodes.find((node) => hasType(node, 'ProfilePage'));
  if (!page || typeof page.mainEntity?.['@id'] !== 'string') return null;
  const person = nodes.find((node) => node?.['@id'] === page.mainEntity['@id'] && hasType(node, 'Person'));
  const canonical = URL.parse(typeof person?.url === 'string' ? person.url : '');
  if (canonical?.origin !== SITE || PROFILE.exec(canonical.pathname)?.[2] !== identity ||
      typeof person.name !== 'string' || !person.name.trim()) return null;
  const publisherId = page.publisher?.['@id'];
  const publisher = publisherId && nodes.find((node) => node?.['@id'] === publisherId && hasType(node, 'Organization'));
  return { person, page, publisher, breadcrumb: nodes.find((node) => hasType(node, 'BreadcrumbList')), canonical };
}

async function readProfileGraph(response, identity) {
  let text = '';
  let result;
  const document = new HTMLRewriter().on('script[type="application/ld+json"]', {
    element(element) {
      text = '';
      element.onEndTag(() => { result ??= profileGraph(text, identity); });
    },
    text(chunk) {
      if (text.length <= 128_000) text += chunk.text;
    },
  }).transform(response);
  const reader = document.body.getReader();
  try {
    while (!result) {
      const { done } = await reader.read();
      if (done) break;
    }
    return result;
  } finally {
    await reader.cancel();
  }
}

function escape(value) {
  return value.replace(/[&<>"']/g, (char) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[char]);
}

export async function loadPlayerDocument(site, profile) {
  try {
    const signal = AbortSignal.timeout(8000);
    const fetchProfile = (url) => site.fetch(new Request(url, {
      headers: { Accept: 'text/html' }, redirect: 'manual', signal,
    }));
    let response = await fetchProfile(profile.canonical);
    if ([301, 302, 307, 308].includes(response.status)) {
      const location = response.headers.get('Location');
      const next = location && URL.parse(location, profile.canonical);
      await response.body?.cancel();
      if (next?.origin !== SITE || PROFILE.exec(next.pathname)?.[2] !== profile.identity) return '';
      response = await fetchProfile(next);
    }
    if (!response.ok || !response.headers.get('Content-Type')?.startsWith('text/html')) {
      await response.body?.cancel();
      return '';
    }
    const data = await readProfileGraph(response, profile.identity);
    if (!data) return '';
    const { person, page, publisher, breadcrumb, canonical } = data;
    const name = [person.honorificPrefix, person.name].filter((value) => typeof value === 'string' && value).join(' ');
    const description = typeof page.description === 'string' ? page.description : '';
    const schema = { '@context': 'https://schema.org', '@graph': [publisher, person, page, breadcrumb].filter(Boolean) };
    return `<main><nav aria-label="Chess players"><a href="chess-players">All players</a></nav>` +
      `<h1>${escape(name)}</h1>${description ? `<p>${escape(description)}</p>` : ''}` +
      `<p><a href="${escape(canonical.href)}">View the public player profile</a></p></main>` +
      `<script type="application/ld+json">${JSON.stringify(schema).replaceAll('<', '\\u003c')}</script>`;
  } catch {
    // An unavailable website profile leaves Flutter's normal startup intact.
    return '';
  }
}
