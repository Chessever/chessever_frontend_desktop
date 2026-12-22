// Start-up only, alternating without/with the list: when the app's 1st and 5th drawing and the last boot shader are done.
import { execSync } from 'node:child_process'; import { readFileSync } from 'node:fs';
for (const [salt, n] of [['1', 3]]) for (let i = 0; i < n; i++) for (const w of ['', process.argv[2]]) {
  execSync(`node ${new URL('run.mjs', import.meta.url).pathname} boot https://chessever.com/home boot`, { env: { ...process.env, SALT: salt, WARM: w } });
  const d = JSON.parse(readFileSync('boot.json')); const F = d.gl.filter((g) => g.k === 'frame'); const at = (g) => !g ? "none" : Math.round(g.t + g.d - d.origin);
  const links = d.gl.filter((g) => g.k === 'link');
  console.log(salt ? 'first visit ' : 'repeat visit', w ? 'with   ' : 'without', '| drawing 1 done', at(F[0]), ' 5:', at(F[4]), ' 20:', at(F[19]), '| shader wait', Math.round(links.reduce((a, g) => a + g.d, 0)), '| list took', d.warm?.done?.ms?.toFixed(0) ?? '-', '| load', d.load[0].toFixed(0));
}
