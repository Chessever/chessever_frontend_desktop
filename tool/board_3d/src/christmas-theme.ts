import * as T from 'three';
import { squareWorld } from './three-geometry';
import { createSeasonalTheme, type SeasonalConfig } from './seasonal-theme';

const floor = -0.586;
const gold = 0xffc653,
  frost = 0x92e6ff;
const tau = 2 * Math.PI;

export function createChristmasTheme(signal: AbortSignal) {
  const group = new T.Group();
  group.name = 'christmas-environment';
  const geometries = new Set<T.BufferGeometry>(),
    materials = new Set<T.Material>();
  function geometry<G extends T.BufferGeometry>(g: G) {
    geometries.add(g);
    return g;
  }
  function material<M extends T.Material>(m: M) {
    materials.add(m);
    return m;
  }
  const paint = (color: number) => material(new T.MeshStandardMaterial({ color, roughness: 0.68 }));
  const frame = material(new T.MeshStandardMaterial({ color: 0xa06a2c, metalness: 0.53, roughness: 0.37 }));
  const sphere = geometry(new T.SphereGeometry(1, 8, 6));
  const cube = geometry(new T.BoxGeometry());
  const cone = geometry(new T.ConeGeometry(1, 1, 9));
  const crystal = geometry(new T.OctahedronGeometry());
  const lacquer = paint(0xffffff);
  const luminous = material(new T.MeshBasicMaterial());
  const transform = new T.Object3D();
  const color = new T.Color();

  // Batch the static ornaments by shape so a string of lights costs one draw.
  const batches = new Map<T.BufferGeometry, { matrix: T.Matrix4; tint: number }[]>();
  function add(
    shape: T.BufferGeometry,
    tint: number,
    x: number,
    y: number,
    z: number,
    w: number,
    h = w,
    d = w,
    roll = 0,
  ) {
    transform.position.set(x, y, z);
    transform.scale.set(w, h, d);
    transform.rotation.set(0, 0, roll);
    transform.updateMatrix();
    if (!batches.has(shape)) batches.set(shape, []);
    batches.get(shape)!.push({ matrix: transform.matrix.clone(), tint });
  }

  // A dark snowfield blends warm reflected light at rank one into blue at rank eight.
  const ground = geometry(new T.PlaneGeometry(80, 80, 24, 24));
  ground.rotateX(-Math.PI / 2);
  const vertices = ground.attributes.position,
    shades = [];
  const warm = new T.Color(0x874534),
    night = new T.Color(0x101a32);
  for (let i = 0; i < vertices.count; i++) {
    const x = vertices.getX(i),
      z = vertices.getZ(i);
    const mix = T.MathUtils.smoothstep(z, -6, 6);
    color
      .setHex(0x27608c)
      .lerp(warm, mix)
      .lerp(night, T.MathUtils.smoothstep(Math.hypot(x, z), 4, 12));
    shades.push(color.r, color.g, color.b);
  }
  ground.setAttribute('color', new T.Float32BufferAttribute(shades, 3));
  const field = new T.Mesh(ground, material(new T.MeshStandardMaterial({ vertexColors: true })));
  field.position.y = floor;
  group.add(field);

  function pine(x: number, z: number, h: number, winter: boolean) {
    add(cube, 0x624239, x, floor + h * 0.16, z, h * 0.081, h * 0.32, h * 0.081);
    for (let j = 0; j < 3; j++) {
      const y = floor + h * (0.41 + j * 0.18),
        r = h * (0.242 - j * 0.038);
      add(cone, winter ? 0x185678 : 0x106145, x, y, z, r, h * 0.45, r);
      add(cone, winter ? 0xbde9ff : 0xe5f6ed, x, y + 0.079 * h, z, r * 0.77, h * 0.36, r * 0.77);
      for (let k = 0; k < 7; k++) {
        const a = (tau * k) / 7 + j;
        add(
          sphere,
          winter ? frost : k % 2 ? gold : 0xff5946,
          x + 0.87 * r * Math.sin(a),
          y - 0.155 * h,
          z + 0.87 * r * Math.cos(a),
          h * 0.018,
        );
      }
    }
    add(crystal, winter ? frost : gold, x, floor + h * 1.038, z, h * 0.065, h * 0.096, h * 0.065);
  }
  for (const side of [-1, 1]) {
    for (const end of [-1, 1]) {
      const winter = end < 0;
      // Taller silhouettes sit beyond the corners, clear of the near ranks.
      pine(5.65 * side, 5.1 * end, 2.18, winter);
      pine(6.12 * side, 3.78 * end, 1.43, winter);
      pine(4.65 * side, 5.86 * end, 1.28, winter);
      for (let i = 0; i < 4; i++) {
        const x = side * (4.96 + (i % 2) * 0.36),
          z = end * (2.48 + i * 0.47);
        if (winter) {
          for (let k = -1; k <= 1; k++) {
            add(
              crystal,
              k === 0 ? 0x87deff : 0x589acf,
              x + k * 0.145,
              floor + 0.24,
              z,
              0.157,
              k === 0 ? 0.61 : 0.4,
              0.145,
              -k * 0.44,
            );
          }
        } else {
          const w = i % 2 ? 0.39 : 0.49,
            h = i % 2 ? 0.56 : 0.38;
          add(cube, i % 2 ? 0x188360 : 0xc82c39, x, floor + h / 2, z, w, h, w);
          add(cube, gold, x, floor + h / 2, z, 0.065, h + 0.012, w + 0.012);
          add(cube, gold, x, floor + h / 2, z, w + 0.012, h + 0.012, 0.065);
          for (const s of [-1, 1])
            add(sphere, gold, x + s * 0.064, floor + h + 0.042, z, 0.085, 0.042, 0.042, s * 0.45);
        }
      }
      for (let i = 0; i < 16; i++) {
        const t = (i + 0.5) / 16;
        const tint = winter ? (i % 2 ? frost : 0xd2edff) : i % 2 ? gold : 0xff8855;
        add(sphere, tint, side * 4.46, -0.16 - 0.12 * Math.sin(t * tau * 2), end * t * 4.4, 0.04);
        add(sphere, tint, side * t * 4.4, -0.16 - 0.12 * Math.sin(t * tau * 2), end * 4.46, 0.04);
      }
    }
  }
  const bulbs = batches.get(sphere)!;
  const lights = new T.InstancedMesh(sphere, luminous, bulbs.length);
  for (const [shape, items] of batches) {
    const mesh = shape === sphere ? lights : new T.InstancedMesh(shape, lacquer, items.length);
    items.forEach(({ matrix, tint }, i) => {
      mesh.setMatrixAt(i, matrix);
      mesh.setColorAt(i, color.setHex(tint));
    });
    group.add(mesh);
  }

  const snow = geometry(new T.BufferGeometry());
  const flakes = new T.BufferAttribute(new Float32Array(240 * 3), 3).setUsage(T.DynamicDrawUsage);
  snow.setAttribute('position', flakes);
  const snowfall = new T.Points(
    snow,
    material(
      new T.PointsMaterial({
        color: 0xfffaff,
        size: 0.058,
        transparent: true,
        opacity: 0.74,
        depthWrite: false,
      }),
    ),
  );
  snowfall.frustumCulled = false;
  group.add(snowfall);
  function animate(time: number, reduced: boolean) {
    for (let i = 0; i < bulbs.length; i++) {
      const intensity = reduced ? 1 : 0.8 + 0.2 * Math.cos(time * 2.1 + i * 3.7);
      lights.setColorAt(i, color.setHex(bulbs[i].tint).multiplyScalar(intensity));
    }
    lights.instanceColor!.needsUpdate = true;
    snowfall.visible = !reduced;
    if (reduced) return;
    for (let i = 0; i < flakes.count; i++) {
      const x = (((i * 73) % 241) / 241) * 20 - 10,
        z = (((i * 139) % 241) / 241) * 20 - 10;
      const y = 8 - ((i * 0.763 + time * (0.43 + (i % 5) * 0.075)) % 8.5);
      flakes.setXYZ(i, x + 0.32 * Math.sin(i + time * 0.68), y, z);
    }
    flakes.needsUpdate = true;
  }

  const trail = new T.InstancedMesh(sphere, luminous, 24);
  const burst = new T.InstancedMesh(crystal, lacquer, 42);
  trail.frustumCulled = burst.frustumCulled = false;
  trail.visible = burst.visible = false;
  trail.name = 'christmas-trail';
  burst.name = 'christmas-burst';
  group.add(trail, burst);
  const from = new T.Vector3(),
    to = new T.Vector3(),
    at = new T.Vector3();
  let travelMs = 0,
    iceVictim = false;
  const effects: NonNullable<SeasonalConfig['effects']> = {
    start(move, duration, victim) {
      from.copy(squareWorld(move.from)!);
      to.copy(squareWorld(move.to)!);
      at.copy(victim.position);
      travelMs = Math.max(1, duration);
      iceVictim = victim.userData.identity.startsWith('black-');
      const sweets =
        victim.userData.identity === 'white-pawn' ? [gold, 0xb75b22, 0xfba55e] : [gold, 0xff4354, 0xfff5de];
      for (let i = 0; i < trail.count; i++) trail.setColorAt(i, color.setHex(iceVictim ? gold : frost));
      for (let i = 0; i < burst.count; i++)
        burst.setColorAt(i, color.setHex(iceVictim ? (i % 2 ? frost : 0xe9fdff) : sweets[i % 3]));
      trail.instanceColor!.needsUpdate = burst.instanceColor!.needsUpdate = true;
    },
    update(t, ms) {
      trail.visible = ms < travelMs + 320;
      burst.visible = true;
      for (let i = 0; i < trail.count; i++) {
        const age = i / trail.count;
        const progress = T.MathUtils.smoothstep(ms - age * 320, 0, travelMs);
        transform.position.lerpVectors(from, to, progress);
        transform.position.y = 0.31 + 0.15 * Math.sin(i * 2.4);
        transform.position.x += 0.135 * Math.cos(i * 2.4);
        transform.scale.setScalar(progress > 0 && progress < 1 ? 0.061 * (1 - age) : 0);
        transform.updateMatrix();
        trail.setMatrixAt(i, transform.matrix);
      }
      trail.instanceMatrix.needsUpdate = true;
      for (let i = 0; i < burst.count; i++) {
        const angle = i * 2.4,
          radius = 0.17 + t * (0.35 + (i % 6) * 0.128);
        transform.position.set(
          at.x + radius * Math.sin(angle),
          0.15 + 4 * t * (1 - t) * (0.4 + (i % 7) * 0.182),
          at.z + radius * Math.cos(angle),
        );
        const size = 0.079 * (1 - t);
        transform.scale.set(size, iceVictim ? size * 2.35 : size, size);
        transform.rotation.set(t * 6, angle, angle + t * 4);
        transform.updateMatrix();
        burst.setMatrixAt(i, transform.matrix);
      }
      burst.instanceMatrix.needsUpdate = true;
    },
    clear() {
      trail.visible = burst.visible = false;
    },
  };
  return createSeasonalTheme(
    {
      theme: 'christmas',
      group,
      geometries,
      materials,
      frame,
      sphere,
      flames: [],
      mist: [],
      tileLight: paint(0xe9f2ea),
      tileDark: paint(0x23654e),
      spark: gold,
      lighting: { key: 0xffe8c8, rim: 0xacdcff },
      animate,
      effects,
    },
    signal,
  );
}
