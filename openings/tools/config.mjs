// Use only the same two public settings as the guest app. Never read a user
// session, a service-role key, or an upstream Gamebase key.
import fs from 'node:fs';
import { parseEnv } from 'node:util';

// scripts/build_web.sh has already validated the allowlist. Copy only the
// public guest pair that ships with this build, never the entire define file.
export function releaseSettings(file) {
  const raw = fs.readFileSync(file, 'utf8');
  const publicClient = file.endsWith('.json') ? JSON.parse(raw) : parseEnv(raw);
  const url = publicClient.SUPABASE_URL?.trim();
  const anon = publicClient.SUPABASE_ANON_KEY?.trim();
  if (!url?.startsWith('https://') || !anon) throw Error('Missing public web client configuration');
  return { url, anon };
}
export function publicSettings() {
  let file = '';
  try {
    file = fs.readFileSync(new URL('../../.env.example', import.meta.url), 'utf8');
  } catch {}
  function read(name) {
    return (process.env[name] || file.match(new RegExp('^' + name + '=(.*)', 'm'))?.[1] || '')
      .trim()
      .replace(/^['"]|['"]$/g, '');
  }
  return { url: read('SUPABASE_URL'), anon: read('SUPABASE_ANON_KEY') };
}
