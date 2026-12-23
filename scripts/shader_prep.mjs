// Run by build_web.sh on the finished build: gives shader-prep/list.json an id
// and writes it into index.html, which turns the preparation on. The shaders
// belong to one Flutter engine, so a list recorded with another one is left out
// and the site works as it did without it. Record a new one with
// scripts/shader_list.mjs.
import { createHash } from 'node:crypto';
import { readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const web = process.argv[2];
const file = join(web, 'shader-prep/list.json');
const list = JSON.parse(readFileSync(file, 'utf8'));
const engine = readFileSync(join(web, 'flutter_bootstrap.js'), 'utf8').match(/"engineRevision":"([0-9a-f]{40})"/)?.[1];
if (list.engineRevision !== engine) {
  rmSync(file);
  console.warn(`::warning::Shader preparation is off: the list is for engine ${list.engineRevision}, this build has ${engine}. ` +
    'Record it again with scripts/shader_list.mjs (docs/agents/web.md).');
} else {
  const id = createHash('sha256').update(JSON.stringify(list)).digest('hex').slice(0, 12);
  const page = join(web, 'index.html');
  const html = readFileSync(page, 'utf8');
  if (html.split('var list = "";').length !== 2) throw new Error('index.html has no single place for the shader list id');
  writeFileSync(file, JSON.stringify({ id, ...list }));
  writeFileSync(page, html.replace('var list = "";', `var list = "${id}";`));
  console.log(`Shader preparation: ${list.programs.length} programs, list ${id}`);
}
