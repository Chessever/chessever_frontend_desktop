import * as T from 'three';
import { createSeasonalTheme } from './seasonal-theme';

const FLOOR = -.595;
/** All festive geometry and animation stay behind the theme's dynamic import. */
export async function createDiwaliTheme(signal: AbortSignal) {
  const group = new T.Group(); group.name = 'diwali-environment';
  const geometries = new Set<T.BufferGeometry>(), materials = new Set<T.Material>();
  const geometry = <G extends T.BufferGeometry>(value: G) => { geometries.add(value); return value; };
  const material = <M extends T.Material>(value: M) => { materials.add(value); return value; };
  const gold = material(new T.MeshStandardMaterial({ color: 0xc68c35, metalness: .72, roughness: .32 }));
  const ivory = material(new T.MeshStandardMaterial({ color: 0xead2ad, roughness: .78 }));
  const shade = material(new T.MeshStandardMaterial({ color: 0xb99878, roughness: .85 }));
  const navy = material(new T.MeshStandardMaterial({ color: 0x15204a, roughness: .6 }));
  const saffron = material(new T.MeshStandardMaterial({ color: 0xf58814, roughness: .8 }));
  const pink = material(new T.MeshStandardMaterial({ color: 0xc52c6d, roughness: .8 }));
  const terrace = material(new T.MeshStandardMaterial({ color: 0x2c1424, roughness: .92 }));
  const light = material(new T.MeshBasicMaterial({ color: 0xffbf53 }));
  const glass = material(new T.MeshBasicMaterial({ color: 0xffa94a }));
  const box = geometry(new T.BoxGeometry(1, 1, 1));
  const sphere = geometry(new T.SphereGeometry(1, 10, 7));
  const cylinder = geometry(new T.CylinderGeometry(1, 1, 1, 12));
  const onion = geometry(new T.LatheGeometry([[0, 0], [.92, 0], [1.05, .3], [.9, .72], [.45, 1.05], [.12, 1.3], [0, 1.42]].map(([x, y]) => new T.Vector2(x, y)), 16));
  const cone = geometry(new T.ConeGeometry(1, 1, 8));
  const archShape = new T.Shape();
  archShape.moveTo(-.5, 0); archShape.lineTo(-.5, .65); archShape.quadraticCurveTo(-.5, .85, 0, 1); archShape.quadraticCurveTo(.5, .85, .5, .65); archShape.lineTo(.5, 0); archShape.closePath();
  const arch = geometry(new T.ShapeGeometry(archShape, 8));
  const add = (shape: T.BufferGeometry, surface: T.Material, x: number, y: number, z: number, sx: number, sy: number, sz: number) => {
    const mesh = new T.Mesh(shape, surface); mesh.position.set(x, y, z); mesh.scale.set(sx, sy, sz); group.add(mesh); return mesh;
  };

  // Night sky: a fog-free gradient dome from deep navy to a violet horizon.
  const sky = geometry(new T.SphereGeometry(48, 24, 12));
  const skyColors: number[] = [], skyPosition = sky.getAttribute('position');
  for (let i = 0; i < skyPosition.count; i++) {
    const height = T.MathUtils.clamp(skyPosition.getY(i) / 48, -1, 1);
    const tone = new T.Color(0x4a2d68).lerp(new T.Color(0x0c1640), T.MathUtils.smoothstep(height, 0, .5));
    skyColors.push(tone.r, tone.g, tone.b);
  }
  sky.setAttribute('color', new T.Float32BufferAttribute(skyColors, 3));
  const dome = new T.Mesh(sky, material(new T.MeshBasicMaterial({ vertexColors: true, side: T.BackSide, fog: false, depthWrite: false })));
  dome.renderOrder = -1; group.add(dome);
  const starPositions = new Float32Array(160 * 3);
  for (let i = 0; i < 160; i++) {
    const a = i * 2.39996, height = .12 + ((i * 37) % 100) / 100 * .8, r = 46;
    starPositions.set([Math.sin(a) * r * Math.cos(height), Math.sin(height) * r, -Math.abs(Math.cos(a)) * r * Math.cos(height)], i * 3);
  }
  const starShape = geometry(new T.BufferGeometry()); starShape.setAttribute('position', new T.BufferAttribute(starPositions, 3));
  group.add(new T.Points(starShape, material(new T.PointsMaterial({ color: 0xf6e6c4, size: 2, sizeAttenuation: false, fog: false, transparent: true, opacity: .85, depthWrite: false }))));

  // The palace stands on its own terrace beyond the board; every square and coordinate remains clear.
  const pz = -16;
  const ground = new T.Mesh(geometry(new T.CircleGeometry(60, 40)), terrace);
  ground.rotation.x = -Math.PI / 2; ground.position.y = FLOOR + .004; group.add(ground);
  const palaceStart = group.children.length;
  add(box, shade, 0, FLOOR + .2, pz + .8, 17, .4, 3);
  add(box, ivory, 0, FLOOR + .55, pz, 15, .3, 1.6);
  add(box, ivory, 0, FLOOR + 1.6, pz, 13.4, 2.1, 1.1);
  add(box, gold, 0, FLOOR + 2.68, pz + .58, 13.6, .07, .08);
  for (let i = -6; i <= 6; i++) {
    if (Math.abs(i) < 2) continue;
    const x = i * 1.0;
    add(arch, gold, x, FLOOR + .75, pz + .56, .66, 1.36, 1);
    add(arch, glass, x, FLOOR + .75, pz + .57, .5, 1.2, 1);
    add(box, ivory, x, FLOOR + 2.86, pz, .14, .36, .14);
  }
  // Central gateway: a tall pishtaq under the great onion dome.
  add(box, ivory, 0, FLOOR + 2.2, pz + .1, 3.4, 3.3, 1.4);
  add(arch, gold, 0, FLOOR + .7, pz + .81, 1.9, 2.8, 1);
  add(arch, glass, 0, FLOOR + .7, pz + .82, 1.6, 2.5, 1);
  add(box, gold, 0, FLOOR + 3.85, pz + .82, 3.5, .08, .06);
  add(cylinder, ivory, 0, FLOOR + 4.05, pz - .1, 1.15, .4, 1.15);
  add(onion, ivory, 0, FLOOR + 4.25, pz - .1, 1.25, 1.25, 1.25);
  add(cone, gold, 0, FLOOR + 6.15, pz - .1, .09, .7, .09);
  // Chhatris and minarets punctuate the roofline.
  for (const side of [-1, 1]) {
    for (const x of [2.6, 4.4]) {
      add(cylinder, ivory, side * x, FLOOR + 2.95, pz, .38, .35, .38);
      add(onion, ivory, side * x, FLOOR + 3.1, pz, .42, .42, .42);
      add(cone, gold, side * x, FLOOR + 3.82, pz, .04, .3, .04);
    }
    const mx = side * 6.9;
    add(cylinder, ivory, mx, FLOOR + 2.2, pz, .42, 4.4, .42);
    add(cylinder, shade, mx, FLOOR + 3.4, pz, .5, .12, .5);
    add(cylinder, shade, mx, FLOOR + 2.1, pz, .5, .12, .5);
    add(onion, ivory, mx, FLOOR + 4.4, pz, .5, .5, .5);
    add(cone, gold, mx, FLOOR + 5.2, pz, .05, .36, .05);
    for (const y of [1.0, 2.7, 3.8]) add(arch, glass, mx, FLOOR + y, pz + .43, .2, .4, 1);
  }
  // Strings of warm lamps trace the cornice and gateway; emissive geometry, not lights.
  for (let i = 0; i < 61; i++) add(sphere, light, -6.6 + i * .22, FLOOR + 2.72 - Math.abs(Math.sin(i / 60 * Math.PI * 10)) * .1, pz + .62, .04, .05, .04);
  for (let i = 0; i < 25; i++) add(sphere, light, -1.7 + i * (3.4 / 24), FLOOR + 3.9, pz + .86, .045, .055, .045);
  for (let i = 0; i < 31; i++) add(sphere, light, -7.5 + i * .5, FLOOR + .74, pz + .82, .05, .06, .05);

  // Build at full size, then settle the palace lower on the horizon.
  for (const part of group.children.slice(palaceStart)) {
    part.position.set(part.position.x * .78, FLOOR + (part.position.y - FLOOR) * .78, pz + (part.position.z - pz) * .78);
    part.scale.multiplyScalar(.78);
  }
  const flames: T.Mesh[] = [];
  for (const side of [-1, 1]) {
    for (let i = 0; i < 5; i++) {
      const x = side * 4.85, z = -4.4 + i * 2.2;
      add(sphere, gold, x, -.15, z, .24, .10, .24);
      flames.push(add(sphere, light, x, .05, z, .045, .15, .045));
      // Flat rings and petals form rangoli, with low marigold garlands.
      for (let petal = 0; petal < 10; petal++) {
        const a = petal / 10 * Math.PI * 2;
        add(sphere, petal % 2 ? pink : saffron, x + side * .75 + Math.sin(a) * .31, -.39, z + Math.cos(a) * .31, .13, .015, .13);
      }
      add(sphere, ivory, x + side * .75, -.39, z, .13, .018, .13);
      for (let flower = 0; flower < 5; flower++) add(sphere, flower % 2 ? pink : saffron, side * 4.47, -.23, z + (flower - 2) * .17, .085, .06, .085);
    }
    // Hanging lanterns frame the background without entering the board envelope.
    const x = side * 6.2;
    add(cylinder, gold, x, 5.2, -7, .015, 4, .015);
    add(cylinder, gold, x, 3.02, -7, .23, .55, .23);
    add(cylinder, light, x, 3.02, -7, .17, .42, .17);
    add(cone, gold, x, 3.38, -7, .30, .25, .30);
    add(cone, gold, x, 2.66, -7, .12, .18, .12).rotation.x = Math.PI;
  }
  // Marigold torans along both edges, clear of the coordinates.
  for (const z of [-4.85, 4.85]) for (let i = 0; i < 29; i++) add(sphere, i % 3 === 1 ? pink : saffron, -4.2 + i * .3, -.23 - Math.sin(i / 28 * Math.PI) * .06, z, .1, .08, .1);
  // Three bounded point buffers; bursts stay above the palace and never flash white.
  const fireworks = [0xffc86b, 0xef6fae, 0xffa53d].map((tint, index) => {
    const count = 72, positions = new Float32Array(count * 3);
    const shape = geometry(new T.BufferGeometry()); shape.setAttribute('position', new T.BufferAttribute(positions, 3));
    const surface = material(new T.PointsMaterial({ color: tint, size: .16, transparent: true, opacity: 0, depthWrite: false, fog: false, blending: T.AdditiveBlending }));
    const points = new T.Points(shape, surface); points.frustumCulled = false; points.visible = false; group.add(points);
    return { points, positions, shape, surface, index, count, at: [[-6, 7.4], [5.6, 8.2], [-1, 9.6]][index] };
  });
  // Batch repeated architecture, flowers and bulbs into a handful of draws.
  // Flames remain individual so their animation never rewrites static instances.
  const batches = new Map<string, T.Mesh[]>();
  for (const child of group.children) {
    if (!(child instanceof T.Mesh) || flames.includes(child) || child === dome || child === ground) continue;
    const key = `${child.geometry.uuid}:${(child.material as T.Material).uuid}`;
    const batch = batches.get(key) ?? []; batch.push(child); batches.set(key, batch);
  }
  for (const meshes of batches.values()) {
    if (meshes.length < 2) continue;
    const instances = new T.InstancedMesh(meshes[0].geometry, meshes[0].material, meshes.length);
    meshes.forEach((mesh, i) => { mesh.updateMatrix(); instances.setMatrixAt(i, mesh.matrix); group.remove(mesh); });
    instances.computeBoundingSphere(); group.add(instances);
  }
  return createSeasonalTheme({
    theme: 'diwali', group, geometries, materials, sphere, flames, mist: [],
    tileLight: material(new T.MeshStandardMaterial({ color: 0xf0dfc0, roughness: .43, metalness: .08 })),
    tileDark: navy, frame: gold, spark: 0xffbd50,
    lighting: { key: 0xffd4a0, rim: 0xb3a5ef },
    animate(elapsed, reduced) {
      for (const firework of fireworks) {
        const phase = (elapsed + firework.index * 2.7) % 8;
        firework.points.visible = !reduced && phase < 2.6;
        if (!firework.points.visible) continue;
        const t = phase / 2.6; firework.surface.opacity = Math.sin(Math.PI * Math.min(1, t * 1.4)) * .85;
        const [cx, cy] = firework.at;
        for (let i = 0; i < firework.count; i++) {
          const a = i / firework.count * Math.PI * 2, radius = Math.sqrt(t) * (1.5 + i % 4 * .22);
          firework.positions[i * 3] = cx + Math.cos(a) * radius;
          firework.positions[i * 3 + 1] = cy + Math.sin(a) * radius - t * t * 1.1;
          firework.positions[i * 3 + 2] = -19;
        }
        firework.shape.getAttribute('position').needsUpdate = true;
      }
    },
  }, signal);
}
