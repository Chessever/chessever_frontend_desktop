import assert from 'node:assert/strict';
import test from 'node:test';
import { cover, sized } from '../../web_worker/app_shell.js';

// SSR covers are drawn at 108 px: a Supabase image is asked for at 2x that
// through Storage's render endpoint; signed lichess thumbnails and other
// hosts stay byte for byte as they were.
test('a Supabase cover is requested at its drawn size', () => {
  const object = 'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/object/public/tour-images/events/a.webp';
  assert.equal(sized(object, 216),
    'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/render/image/public/tour-images/events/a.webp?width=216&height=173&resize=cover');
  const render = 'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/render/image/public/player-photos/fide/1.jpg?width=300&height=300&resize=cover&quality=80';
  assert.equal(sized(render, 136, 136),
    'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/render/image/public/player-photos/fide/1.jpg?width=136&height=136&resize=cover&quality=80');
});

test('signed lichess thumbnails and other hosts are untouched', () => {
  const lichess = 'https://image.lichess.org/display?fmt=webp&h=400&op=thumbnail&path=a.webp&w=800&sig=abc';
  assert.equal(sized(lichess, 216), lichess);
  assert.equal(sized('https://example.com/a.png', 216), 'https://example.com/a.png');
  assert.equal(sized(undefined, 216), undefined);
  const svg = 'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/object/public/tour-images/logo.svg';
  assert.equal(sized(svg, 216), svg);
  // The markup around it is unchanged.
  assert.equal(cover(sized(lichess, 216), 'E'), cover(lichess, 'E'));
});
