// Called by the existing web build after the app and its manifests are final.
// A normal release with the feature switched off installs no new packages.
import { fileURLToPath } from 'node:url';
import { resolve, join } from 'node:path';
import { readFileSync, writeFileSync, cpSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { releaseSettings } from './config.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const config = readFileSync(join(root, '..', 'wrangler.web.apex.jsonc'), 'utf8');
const settings = JSON.parse(config.replace(/^\s*\/\/[^\n]*/gm, ''));
if (settings.vars.OPENINGS_ENABLED === '1') {
  if (!process.argv[2]) throw Error('Missing web output directory');
  const dest = resolve(process.argv[2]);
  const client = releaseSettings(process.env.WEB_PUBLIC_CONFIG);
  const run = (...args) => execFileSync('npm', args, { cwd: root, stdio: 'inherit' });
  run('ci', '--include=dev', '--ignore-scripts', '--no-fund', '--no-audit');
  run('test');
  for (const dir of ['_book', 'opening-assets']) {
    cpSync(join(root, 'dist', dir), join(dest, dir), { recursive: true });
  }
  writeFileSync(join(dest, '_book', 'guest.json'), JSON.stringify(client));
}
