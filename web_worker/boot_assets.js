// The build and the Worker use the same list. The public name and the
// decoded bytes are identical for both representations.
export const BR_PREFIX = '/assets/_br/';
const STARTUP = /^\/(?:main\.dart\.[0-9a-f]{8}\.(?:mjs|wasm)|assets\/(?:(?:FontManifest|AssetManifest\.bin)\.[0-9a-f]{8}\.json|[\w/-]+\.[0-9a-f]{8}\.(?:otf|ttf)))$/;

export function isBootAsset(path) {
  return !path.startsWith(BR_PREFIX) && STARTUP.test(path);
}

function acceptsBrotli(request) {
  // Cloudflare can replace Accept-Encoding on its way into the Worker.
  const accepted = request.cf?.clientAcceptEncoding ?? request.headers.get('Accept-Encoding');
  return accepted?.split(',').some((part) => {
    const match = /^\s*br\s*(?:;\s*q\s*=\s*(0(?:\.\d{0,3})?|1(?:\.0{0,3})?))?\s*$/i.exec(part);
    return match && Number(match[1] ?? 1) > 0;
  });
}

// Byte ranges refer to the original file. Keep the ordinary asset path for
// them and for browsers without explicit Brotli support.
export async function brotliVariant(request, assets) {
  if (!['GET', 'HEAD'].includes(request.method) || request.headers.has('Range') ||
      request.headers.has('If-Range') || !acceptsBrotli(request)) return null;

  const url = new URL(request.url);
  url.pathname = BR_PREFIX + url.pathname.slice(1);
  const lookup = new Request(url, request);
  lookup.headers.set('Accept-Encoding', 'identity');
  // A missing file on the compatibility Worker can return the HTML shell.
  // Fall back to the original if this build doesn't have a usable variant.
  let asset;
  try {
    asset = await assets.fetch(lookup);
  } catch {
    return null;
  }
  if ((asset.status !== 200 && asset.status !== 304) ||
      asset.headers.get('Content-Type')?.startsWith('text/html') ||
      asset.headers.has('Content-Encoding')) {
    await asset.body?.cancel();
    return null;
  }

  const response = new Response(asset.body, {
    status: asset.status, headers: asset.headers, encodeBody: 'manual',
  });
  response.headers.set('Content-Encoding', 'br');
  return response;
}
