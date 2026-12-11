import assert from 'node:assert/strict';
import test from 'node:test';
import { PerspectiveCamera } from 'three';
import { boardPoint, squareWorld, worldSquare } from '../src/three-geometry';
test('perspective picking round-trips all squares at both sides and orbit limits', () => {
  const rect = { left: 30, top: 80, width: 640, height: 640 };
  for (const elevation of [15, 30, 50, 80])
    for (const azimuth of [0, 1, Math.PI, 4]) {
      const camera = new PerspectiveCamera(38, 1, .1, 80);
      const angle = elevation * Math.PI / 180;
      camera.position.set(17 * Math.cos(angle) * Math.sin(azimuth), 17 * Math.sin(angle), 17 * Math.cos(angle) * Math.cos(azimuth));
      camera.lookAt(0, 0, 0);
      camera.updateMatrixWorld();
      for (const file of 'abcdefgh')
        for (let rank = 1; rank <= 8; rank++) {
          const square = `${file}${rank}`;
          const projected = squareWorld(square)!.project(camera);
          const point = boardPoint(rect.left + (projected.x + 1) * rect.width / 2, rect.top + (1 - projected.y) * rect.height / 2, rect, camera)!;
          assert.equal(worldSquare(point.x, point.z), square);
        }
    }
});
test('off-board drops and invalid square identifiers never snap to an edge', () => {
  assert.equal(worldSquare(4, 0), null);
  assert.equal(worldSquare(-4.01, 0), null);
  assert.equal(worldSquare(0, 4), null);
  assert.equal(worldSquare(NaN, 0), null);
  assert.equal(squareWorld('i2'), null);
  assert.equal(squareWorld('a9'), null);
});
