import * as T from 'three';
import { createSeasonalTheme } from './seasonal-theme';

/** Loaded only when Halloween is selected. */
export async function createHalloweenTheme(signal: AbortSignal) {
  const group = new T.Group();
  group.name = 'halloween-environment';
  const geometries = new Set<T.BufferGeometry>(), materials = new Set<T.Material>();
  const geometry = <G extends T.BufferGeometry>(value: G) => { geometries.add(value); return value; };
  const material = <M extends T.Material>(value: M) => { materials.add(value); return value; };
  const stone = material(new T.MeshStandardMaterial({ color: 0x24202f, roughness: .88 }));
  const bone = material(new T.MeshStandardMaterial({ color: 0x8c827c, roughness: .94 }));
  const orange = material(new T.MeshStandardMaterial({ color: 0xa33e0d, roughness: .68 }));
  const ember = material(new T.MeshBasicMaterial({ color: 0xffaa43 }));
  const violet = material(new T.MeshBasicMaterial({ color: 0x77499f, transparent: true, opacity: .075, depthWrite: false }));
  const box = geometry(new T.BoxGeometry(1, 1, 1));
  const sphere = geometry(new T.SphereGeometry(1, 12, 8));
  const cone = geometry(new T.ConeGeometry(1, 1, 8));
  const cylinder = geometry(new T.CylinderGeometry(1, 1, 1, 12));
  const add = (shape: T.BufferGeometry, surface: T.Material, x: number, y: number, z: number, sx: number, sy: number, sz: number) => {
    const mesh = new T.Mesh(shape, surface);
    mesh.position.set(x, y, z); mesh.scale.set(sx, sy, sz); group.add(mesh);
    return mesh;
  };
  // Distant silhouette; all foreground ornaments sit beyond the playable rim.
  add(box, stone, 0, .6, -10, 4.8, 2, 1.5);
  for (const [x, height] of [[-2.6, 2.2], [-1.1, 3], [0, 3.8], [1.3, 2.8], [2.7, 2.4]]) {
    add(cylinder, stone, x, height / 2 - .5, -10, .43, height, .43);
    add(cone, stone, x, height, -10, .69, 1.3, .69);
    add(box, ember, x, height * .65, -9.55, .11, .32, .02);
  }
  const moon = add(sphere, material(new T.MeshBasicMaterial({ color: 0xc5c2d4 })), -3.7, 3.1, -11, 1.1, 1.1, .15);
  moon.name = 'halloween-moon';
  const flames: T.Mesh[] = [];
  for (const side of [-1, 1]) {
    for (let i = 0; i < 4; i++) {
      const x = side * (4.9 + (i % 2) * .7), z = -3.6 + i * 2.3;
      const pumpkin = add(sphere, orange, x, -.12, z, .33, .25, .3);
      pumpkin.rotation.y = i;
      add(cylinder, stone, x, .15, z, .045, .16, .045);
      for (const eye of [-1, 1]) add(cone, ember, x + eye * .1, -.07, z + .28, .065, .09, .025);
      const grave = add(box, bone, x + side * .4, .05, z - .6, .45, .75, .16);
      grave.rotation.z = side * .12;
      add(box, stone, x + side * .4, .15, z - .51, .25, .035, .02);
      add(box, stone, x + side * .4, .15, z - .51, .035, .3, .02);
    }
    for (const z of [-4.8, 4.8]) {
      const x = side * 4.9;
      add(cylinder, bone, x, -.12, z, .105, .65, .105);
      flames.push(add(sphere, ember, x, .29, z, .055, .15, .055));
    }
  }
  const mist: T.Mesh[] = [];
  // Low-poly translucent wisps, outside the squares; no screen-space filter.
  for (let i = 0; i < 8; i++) mist.push(add(sphere, violet, (i % 4 - 1.5) * 3, -.3, i < 4 ? -5.7 : 5.7, 2, .18, .55));

  const tileLight = material(new T.MeshStandardMaterial({ color: 0xb95a21, metalness: .12, roughness: .55 }));
  const tileDark = material(new T.MeshStandardMaterial({ color: 0x19131f, metalness: .15, roughness: .45 }));
  const frame = material(new T.MeshStandardMaterial({ color: 0x33202a, metalness: .42, roughness: .55 }));
  return createSeasonalTheme({ theme: 'halloween', group, geometries, materials, tileLight, tileDark, frame, sphere, flames, mist, spark: 0x8bffbf, ringColor: 0xc18bff, smokeColor: 0x9b87b8, lighting: { key: 0xffb067, rim: 0x996be0 } }, signal);
}
export type HalloweenTheme = Awaited<ReturnType<typeof createHalloweenTheme>>;
