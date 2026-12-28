// Keep the URL and playback settings in parity with game_video_source.dart
// and youtube_video.dart. Only the canonical public link is persisted.
const youtube = new Set([
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'youtube-nocookie.com',
  'www.youtube-nocookie.com',
  'youtu.be',
]);
const reserved = {
  Twitch: new Set('directory downloads videos settings subscriptions jobs search'.split(' ')),
  Kick: new Set(
    'categories search following browse dashboard settings login signup video videos clips'.split(
      ' ',
    ),
  ),
};
const invalid = 'Paste a link to one YouTube video or a Twitch or Kick channel.';
const slug = /^(?:[a-z0-9-]+\/)*[a-z0-9-]+$/;
export const timeText = (n) => {
  const m = Math.floor(n / 60);
  const pad = (v) => String(v).padStart(2, '0');
  return (m >= 60 ? Math.floor(m / 60) + ':' + pad(m % 60) : m) + ':' + pad(n % 60);
};
export function videoSeconds(raw) {
  const value = String(raw).trim().toLowerCase();
  const hms = /^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/.exec(value);
  const n = /^\d+(?::[0-5]\d){0,2}$/.test(value)
    ? value.split(':').reduce((n, s) => n * 60 + Number(s), 0)
    : value && hms
      ? Number(hms[1] || 0) * 3600 + Number(hms[2] || 0) * 60 + Number(hms[3] || 0)
      : NaN;
  if (!Number.isInteger(n) || n > 2147483647)
    throw Error('Use seconds, mm:ss, hh:mm:ss or 1h2m3s.');
  return n;
}
export function languageCode(input = '') {
  if (typeof input !== 'string' || input.length > 48) throw Error('Invalid language code.');
  const value = input.trim();
  if (value && !/^[a-z]{2,3}(?:-[a-z0-9]{2,8})*$/i.test(value))
    throw Error('Use a language code such as en or pt-BR.');
  return value;
}
export const flags = {
  autoplay: 'Autoplay',
  mute: 'Start muted',
  loop: 'Loop video',
  cc_load_policy: 'Show captions',
};
export const languages = { cc_lang_pref: 'Caption language', hl: 'Player language' };
function youtubeSource(id, settings) {
  if (!/^[a-zA-Z0-9_-]{11}$/.test(id || '')) throw Error('Link to one YouTube video.');
  const start = videoSeconds(settings.start ?? 0);
  const end = settings.end == null ? null : videoSeconds(settings.end);
  if (end !== null && end <= start) throw Error('End time must be after start time.');
  const parameters = new URLSearchParams();
  if (start) parameters.set('start', String(start));
  if (end) parameters.set('end', String(end));
  for (const key of Object.keys(flags)) {
    const value = settings[key];
    if (value == null || value === '0') continue;
    if (value !== '1') throw Error(flags[key] + ' must be 0 or 1.');
    parameters.set(key, '1');
  }
  for (const key of Object.keys(languages)) {
    const value = languageCode(settings[key]);
    if (value) parameters.set(key, value);
  }
  const url = new URL('https://www.youtube.com/watch?v=' + id);
  for (const [name, value] of parameters) url.searchParams.set(name, value);
  // The browser watch page uses t. Embed playback takes start and end.
  const watch = new URL(url);
  if (start) watch.searchParams.set('t', start + 's');
  const options = Object.fromEntries(parameters);
  if (options.loop) parameters.set('playlist', id);
  parameters.set('playsinline', '1');
  return {
    platform: 'YouTube',
    id,
    start,
    end,
    options,
    url: url.href,
    href: watch.href,
    embed: 'https://www.youtube-nocookie.com/embed/' + id + '?' + parameters,
  };
}
export function videoSource(text, settings) {
  const found =
    /(?:^|[\s(<"])((?:https?:\/\/)?(?:www\.|m\.)?(?:youtube\.com|youtu\.be|youtube-nocookie\.com|twitch\.tv|kick\.com)\/[^\s<>"]+)/i.exec(
      text.trim(),
    );
  if (!found) throw Error(invalid);
  const link = found[1].replace(/[.,;:!?)\]]+$/, '').replace(/^https?:\/\//i, '');
  if (link.includes('\\') || link.length > 2040) throw Error('Use a shorter public video link.');
  const url = new URL('https://' + link);
  const host = url.hostname;
  const segments = url.pathname.split('/').filter(Boolean);
  if (youtube.has(host)) {
    const q = Object.fromEntries(url.searchParams);
    const id =
      host === 'youtu.be'
        ? segments.length === 1 && segments[0]
        : url.pathname === '/watch'
          ? q.v
          : segments.length === 2 &&
            ['embed', 'live', 'shorts'].includes(segments[0]) &&
            segments[1];
    const t = new URLSearchParams(url.hash.slice(1)).get('t');
    return youtubeSource(id, settings ?? { ...q, start: q.start ?? q.t ?? t ?? 0 });
  }
  const channel = host.replace(/^(www|m)\./, '');
  const platform = channel === 'twitch.tv' ? 'Twitch' : channel === 'kick.com' ? 'Kick' : '';
  const path = url.pathname.toLowerCase();
  if (
    !platform ||
    !(platform === 'Twitch' ? /^\/[a-z0-9_]{1,25}\/?$/ : /^\/[a-z0-9_-]{1,50}\/?$/).test(path)
  )
    throw Error(invalid);
  const id = segments[0].toLowerCase();
  if (reserved[platform].has(id)) throw Error(invalid);
  const href = 'https://' + (platform === 'Twitch' ? 'www.' : '') + channel + '/' + id;
  return { platform, id, href, url: href };
}

// Keys survive guide reordering and repeated games.
// A line uses the exact move order so two transpositions can have different commentary.
export function validTarget(target) {
  if (typeof target !== 'string') return false;
  if (target.startsWith('opening:')) {
    const id = target.slice(8);
    return id.length <= 140 && (slug.test(id) || /^[A-E]\d\d$/.test(id));
  }
  return (
    /^game:(?=.{6,80}$)[A-Za-z\d][\w-]*(?:(?:\.[\w-]+)*:[\w-]+)?$/.test(target) ||
    (target.length <= 3076 &&
      /^line:[a-h][1-8][a-h][1-8][qrbn]?(?: [a-h][1-8][a-h][1-8][qrbn]?){0,511}$/.test(target))
  );
}
export function attachment(row) {
  if (!validTarget(row?.target) || typeof row.url !== 'string')
    throw Error('Invalid video destination.');
  const source = videoSource(row.url);
  if (row.title != null && (typeof row.title !== 'string' || row.title.length > 140))
    throw Error('Use a title of up to 140 characters.');
  const title = row.title?.trim() || '';
  const language = languageCode(row.language);
  return {
    target: row.target,
    url: source.url,
    ...(title ? { title } : {}),
    ...(language ? { language } : {}),
  };
}
export function videoId(row) {
  const s = videoSource(row.url);
  return row.target + '|' + s.platform + '|' + s.id;
}
export function videoFile(file) {
  if (file?.version !== 1 || !Array.isArray(file.videos))
    throw Error('Choose a ChessEver video links file.');
  const rows = file.videos.map(attachment);
  if (new Set(rows.map(videoId)).size !== rows.length)
    throw Error('The file has duplicate videos for the same destination.');
  return rows;
}
// Newer local choices win over published copies. Re-adding a link with
// different timing updates one entry, without changing any other opening.
export function mergeVideos(first, second) {
  const ids = new Set(first.map(videoId));
  return first.concat(second.filter((v) => !ids.has(videoId(v))));
}
export function changeVideo(rows, prior, next) {
  let rest = rows;
  if (!prior && next && rows.some((row) => videoId(row) === videoId(next)))
    throw Error('This video was added in another tab. Reopen it to see the latest version.');
  if (prior) {
    const id = videoId(prior);
    const index = rows.findIndex((v) => videoId(v) === id);
    if (index === -1 || JSON.stringify(rows[index]) !== JSON.stringify(prior))
      throw Error('This video changed in another tab. Reopen it to see the latest version.');
    rest = rows.filter((_, i) => i !== index);
    if (next && rest.some((v) => videoId(v) === videoId(next)))
      throw Error('That video is already attached. Edit its entry instead.');
  }
  return next ? mergeVideos([attachment(next)], rest) : rest;
}
