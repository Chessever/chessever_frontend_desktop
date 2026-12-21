import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import test from 'node:test';

for (const theme of ['halloween', 'diwali', 'christmas']) {
  test(`${theme} ships all twelve original GLB files`, async () => {
    const root = new URL(`../../../assets/board_3d/board-assets/${theme}/`, import.meta.url);
    const manifest = JSON.parse(await readFile(new URL('manifest.json', root), 'utf8'));
    const expected = ['white', 'black'].flatMap(side =>
      ['pawn', 'rook', 'knight', 'bishop', 'queen', 'king'].map(role => `${side}-${role}.glb`));
    assert.deepEqual(manifest.models.map(model => model.file), expected);
    for (const model of manifest.models) {
      const bytes = await readFile(new URL(model.file, root));
      assert.equal(bytes.readUInt32LE(), 0x46546c67);
      assert.equal(bytes.readUInt32LE(8), bytes.length);
      assert.equal(createHash('sha256').update(bytes).digest('hex'), model.sha256);
    }
  });
}
