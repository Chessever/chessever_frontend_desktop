// Original turned-wood and ice miniatures. Run from tool/board_3d with Node 22+.
import * as T from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { mkdir, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';

globalThis.FileReader = class {
  async readAsArrayBuffer(blob) {
    this.result = await blob.arrayBuffer();
    this.onloadend();
  }
};

const dir = new URL('../../../assets/board_3d/board-assets/christmas/', import.meta.url);
await mkdir(dir, { recursive: true });
const roles = ['pawn', 'rook', 'knight', 'bishop', 'queen', 'king'];
const pi = Math.PI;
const snow = 0xfffaf0,
  red = 0xd32439,
  gold = 0xffbc39,
  pine = 0x157354;
const ink = 0x151525,
  ice = 0x9eeaff,
  navy = 0x162649,
  blue = 0x325fba;
const cookie = 0xb55a27,
  skin = 0xffad82;
const models = [];

function sculpt(winter, role) {
  const scene = new T.Scene();
  const coat = winter ? blue : role === 'bishop' ? pine : red;
  const trim = winter ? ice : gold;
  const dark = winter ? navy : 0x82182b;
  const parts = [];
  function part(shape, color, x, y, z, sx, sy, sz, roll = 0, pitch = 0, yaw = 0) {
    const g = shape.index ? shape.toNonIndexed() : shape;
    g.deleteAttribute('uv');
    g.scale(sx, sy, sz).rotateX(pitch).rotateZ(roll).rotateY(yaw).translate(x, y, z);
    const rgb = new T.Color(color);
    const colors = new Float32Array(g.attributes.position.count * 3);
    for (let i = 0; i < colors.length; i += 3) rgb.toArray(colors, i);
    g.setAttribute('color', new T.BufferAttribute(colors, 3));
    parts.push(g);
  }
  const oval = (c, x, y, z, w, h = w, d = w, r = 0, p = 0) =>
    part(new T.SphereGeometry(1, 8, 5), c, x, y, z, w, h, d, r, p);
  const box = (c, x, y, z, w, h, d, r = 0, p = 0, a = 0) =>
    part(new T.BoxGeometry(), c, x, y, z, w, h, d, r, p, a);
  const turn = (c, y, bottom, top, h, x = 0, z = 0, n = 12, r = 0, p = 0) =>
    part(new T.CylinderGeometry(top, bottom, h, n), c, x, y, z, 1, 1, 1, r, p);
  const gem = (c, x, y, z, w, h = w) => part(new T.OctahedronGeometry(), c, x, y, z, w, h, w);
  const pair = (fn) => {
    for (const side of [-1, 1]) fn(side);
  };
  function finish(name, parent) {
    const mesh = new T.Mesh(
      mergeGeometries(parts),
      new T.MeshStandardMaterial({
        vertexColors: true,
        roughness: winter ? 0.36 : 0.58,
        metalness: winter ? 0.18 : 0.06,
      }),
    );
    parts.length = 0;
    mesh.name = name;
    parent.add(mesh);
    return mesh;
  }
  const radius = role === 'pawn' ? 0.296 : 0.36;
  turn(winter ? navy : snow, 0.06, radius - 0.018, radius, 0.12, 0, 0, 24);
  turn(trim, 0.129, radius, radius - 0.015, 0.028, 0, 0, 24);
  turn(winter ? navy : snow, 0.166, radius - 0.015, radius - 0.066, 0.05, 0, 0, 24);
  turn(dark, 0.19, radius - 0.075, radius - 0.086, 0.016);
  finish('Plinth', scene);
  const pivot = new T.Group();
  pivot.name = 'Figure';
  scene.add(pivot);
  pivot.position.y = 0.195;
  pivot.rotation.y = winter ? pi : 0;
  // Keep the second rank visible behind the near army at the 30° camera angle.
  if (role !== 'pawn') pivot.scale.set(0.87, 0.77, 0.87);
  else if (winter) pivot.scale.setScalar(0.94);

  if (role === 'pawn') {
    if (winter) {
      oval(snow, 0, 0.22, 0, 0.24, 0.246, 0.22);
      turn(blue, 0.399, 0.225, 0.19, 0.074);
      box(blue, 0.109, 0.317, 0.183, 0.075, 0.2, 0.046, 0.29);
      oval(snow, 0, 0.552, 0, 0.196, 0.192, 0.19);
      turn(navy, 0.702, 0.224, 0.224, 0.036);
      turn(navy, 0.787, 0.139, 0.153, 0.157);
      turn(ice, 0.743, 0.144, 0.15, 0.043);
      turn(0xff7927, 0.543, 0.041, 0, 0.145, 0, 0.237, 8, 0, pi / 2);
      pair((s) => box(cookie, s * 0.248, 0.278, 0, 0.033, 0.25, 0.032, -s * 0.91));
    } else {
      oval(cookie, 0, 0.29, 0, 0.17, 0.21, 0.115);
      pair((s) => {
        oval(cookie, s * 0.108, 0.112, 0, 0.092, 0.15, 0.105, s * 0.37);
        oval(cookie, s * 0.18, 0.339, 0, 0.164, 0.081, 0.083, -s * 0.38);
        box(snow, s * 0.243, 0.311, 0.07, 0.024, 0.1, 0.02, -s * 0.38);
        box(snow, s * 0.13, 0.09, 0.096, 0.119, 0.023, 0.016);
      });
      oval(cookie, 0, 0.591, 0, 0.246, 0.225, 0.137);
      pair((s) => {
        oval(red, s * 0.063, 0.419, 0.115, 0.062, 0.047, 0.033, s * 0.36);
        oval(snow, s * 0.068, 0.614, 0.124, 0.035);
        for (let i = 0; i < 3; i++)
          box(snow, s * (0.016 + 0.026 * i), 0.517 + 0.009 * i * i, 0.126, 0.032, 0.022, 0.021, s * 0.47);
      });
      gem(gold, 0, 0.42, 0.15, 0.036);
      for (let i = -3; i <= 3; i++)
        box(
          snow,
          i * 0.048,
          0.742 - 0.003 * i * i + 0.012 * (i % 2),
          0.097,
          0.063,
          0.024,
          0.026,
          i % 2 ? 0.48 : -0.48,
        );
    }
    pair((s) => oval(ink, s * 0.068, winter ? 0.596 : 0.614, winter ? 0.17 : 0.151, 0.022, 0.026, 0.016));
    for (const y of [0.191, 0.29]) oval(winter ? navy : pine, 0, y, winter ? 0.215 : 0.112, 0.026);
  } else if (role === 'rook') {
    const stone = winter ? blue : 0x9e3030;
    box(dark, 0, 0.44, 0, 0.47, 0.87, 0.47);
    for (let row = 0; row < 5; row++)
      for (let side = 0; side < 4; side++) {
        const angle = (side * pi) / 2;
        const widths = row % 2 ? [0.12, 0.26, 0.12] : [0.25, 0.25];
        let x = -0.25;
        for (const w of widths) {
          const mid = x + w / 2;
          box(
            row % 2 ? stone : winter ? 0x4d97cc : 0xc84934,
            mid * Math.cos(angle) + 0.241 * Math.sin(angle),
            0.093 + row * 0.169,
            0.241 * Math.cos(angle) - mid * Math.sin(angle),
            w - 0.012,
            0.155,
            0.038,
            0,
            0,
            angle,
          );
          x += w;
        }
      }
    box(trim, 0, 0.861, 0, 0.56, 0.049, 0.56);
    box(dark, 0, 0.941, 0, 0.578, 0.12, 0.578);
    if (winter) {
      pair((s) =>
        pair((t) => {
          box(ice, s * 0.21, 1.063, t * 0.21, 0.15, 0.215, 0.15);
          gem(snow, s * 0.21, 1.184, t * 0.21, 0.095, 0.128);
        }),
      );
      box(navy, 0, 0.376, 0.271, 0.187, 0.43, 0.033);
      gem(ice, 0, 0.592, 0.273, 0.093, 0.135);
      box(ice, 0, 0.386, 0.29, 0.048, 0.245, 0.01);
    } else {
      box(ink, 0, 0.998, 0, 0.44, 0.025, 0.44);
      for (let i = 0; i < 4; i++) {
        const a = (i * pi) / 2;
        box(snow, 0.25 * Math.sin(a), 1.023, 0.25 * Math.cos(a), 0.59, 0.094, 0.106, 0, 0, a);
      }
      for (let i = 0; i < 10; i++)
        oval(pine, 0.145 * Math.cos((i * pi) / 5), 0.516 + 0.145 * Math.sin((i * pi) / 5), 0.273, 0.068);
      pair((s) => oval(red, s * 0.056, 0.389, 0.334, 0.064, 0.045, 0.03, s * 0.4));
    }
  } else if (role === 'knight') {
    const fur = winter ? 0x647da1 : 0x994321;
    oval(fur, 0, 0.417, -0.055, 0.226, 0.416, 0.22, 0, 0.21);
    oval(winter ? snow : 0xffd398, 0, 0.355, 0.09, 0.165, 0.33, 0.11, 0, 0.28);
    turn(winter ? navy : red, 0.473, 0.249, 0.24, 0.102);
    gem(trim, 0, 0.447, 0.25, 0.057, 0.085);
    oval(fur, 0, 0.799, 0.028, 0.245, 0.285, 0.234);
    oval(winter ? snow : 0xffcd8f, 0, 0.706, 0.222, 0.179, 0.13, 0.157);
    oval(winter ? ink : red, 0, 0.749, 0.363, 0.076, 0.068, 0.063);
    pair((s) => {
      turn(fur, 1.032, 0.115, 0, 0.32, s * 0.18, 0, 6, -s * 0.35);
      turn(winter ? navy : skin, 1.053, 0.063, 0, 0.202, s * 0.193, 0.062, 6, -s * 0.35);
      oval(snow, s * 0.12, 0.857, 0.207, 0.055, 0.064, 0.038);
      oval(winter ? blue : ink, s * 0.119, 0.86, 0.236, 0.035, 0.045, 0.022);
      if (winter) {
        for (let j = 0; j < 3; j++)
          turn(j === 1 ? ice : snow, 0.76 - j * 0.136, 0, 0.113, 0.295, s * (0.239 - 0.021 * j), 0, 5, s * 0.46);
        box(navy, s * 0.116, 0.941, 0.207, 0.145, 0.036, 0.04, s * 0.31);
      } else {
        turn(gold, 1.174, 0.041, 0.028, 0.445, s * 0.236, -0.106, 7, -s * 0.619);
        for (let i = 0; i < 3; i++)
          turn(gold, 1.18 + i * 0.103, 0.029, 0.012, 0.19, s * (0.131 + i * 0.073), -0.106, 6, s * 0.12);
      }
    });
  } else {
    const king = role === 'king',
      queen = role === 'queen',
      elf = !winter && !king && !queen;
    const y = king ? 1.075 : queen ? 0.999 : 0.873;
    const hem = queen ? 0.303 : 0.267;
    turn(coat, (y - 0.169) / 2, hem, 0.163, y - 0.169, 0, 0, 16);
    turn(winter ? ice : snow, 0.07, hem + 0.01, hem, 0.089, 0, 0, 16);
    turn(dark, y * 0.44, 0.25, 0.24, 0.102, 0, 0, 16);
    box(trim, 0, y * 0.44, 0.239, 0.136, 0.102, 0.033);
    box(dark, 0, y * 0.44, 0.258, 0.084, 0.055, 0.014);
    pair((s) => {
      oval(coat, s * 0.231, y - 0.35, 0, 0.106, 0.224, 0.117, s * 0.26);
      turn(snow, y - 0.493, 0.103, 0.103, 0.074, s * 0.269, 0.023, 10, s * 0.26);
      oval(dark, s * 0.273, y - 0.56, 0.048, 0.09, 0.1, 0.095);
    });
    oval(winter ? ice : snow, 0, y - 0.207, 0, 0.261, 0.101, 0.244);
    if (queen) {
      oval(winter ? ice : snow, 0, y + 0.016, -0.081, 0.293, 0.312, 0.227);
      pair((s) => oval(winter ? ice : snow, s * 0.205, y - 0.042, 0.016, 0.08, 0.226, 0.121));
    }
    oval(winter ? 0xaacff1 : skin, 0, y, 0, 0.224, 0.236, 0.216);
    if (king || (!queen && winter)) {
      turn(winter ? ice : snow, y - 0.224, 0, 0.205, 0.388, 0, 0.139, 10, 0, -0.34);
      pair((s) => oval(snow, s * 0.088, y - 0.074, 0.209, 0.116, 0.052, 0.063, -s * 0.31));
    }
    pair((s) => {
      if (elf) turn(skin, y, 0.077, 0, 0.246, s * 0.244, 0, 6, -s * 0.979);
      oval(ink, s * 0.085, y + 0.025, 0.196, 0.023, 0.032, 0.018);
      box(king ? snow : dark, s * 0.087, y + 0.085, 0.186, 0.087, 0.023, 0.027, s * 0.16);
      if (queen && !winter) {
        turn(gold, y + 0.018, 0.072, 0.072, 0.023, s * 0.085, 0.207, 10, 0, pi / 2);
        turn(skin, y + 0.018, 0.058, 0.058, 0.026, s * 0.085, 0.208, 10, 0, pi / 2);
        oval(ink, s * 0.085, y + 0.025, 0.224, 0.017, 0.022, 0.012);
      }
    });
    oval(winter ? 0x718ab8 : 0xef7865, 0, y - 0.022, 0.221, 0.041, 0.035, 0.034);
    if (queen || elf) pair((s) => box(red, s * 0.022, y - 0.078, 0.202, 0.052, 0.016, 0.017, s * 0.29));
    if (queen || (winter && king)) {
      turn(trim, y + 0.187, 0.219, 0.248, 0.104);
      for (let i = 0; i < 8; i++) {
        const a = (i * pi) / 4;
        gem(trim, 0.211 * Math.sin(a), y + 0.264, 0.211 * Math.cos(a), 0.065, i % 2 ? 0.099 : 0.157);
      }
      gem(coat, 0, y + 0.208, 0.249, 0.047, 0.07);
      if (king) {
        box(ice, 0, y + 0.425, 0, 0.07, 0.305, 0.07);
        box(ice, 0, y + 0.472, 0, 0.222, 0.067, 0.07);
      }
    } else {
      turn(winter ? ice : snow, y + 0.157, 0.25, 0.239, 0.1);
      if (king) {
        turn(red, y + 0.323, 0.234, 0.09, 0.275, 0.062, 0, 14, -0.46);
        turn(red, y + 0.389, 0.115, 0.033, 0.204, 0.218, 0, 10, -2.16);
        oval(snow, 0.313, y + 0.315, 0, 0.089);
      } else {
        turn(winter ? navy : pine, y + 0.422, 0.232, 0, 0.51, -0.053, 0, 12, 0.22);
        gem(trim, -0.107, y + 0.674, 0, 0.064, 0.088);
        gem(trim, 0, y + 0.278, 0.169, 0.058, 0.093);
      }
    }
  }
  const mesh = finish('Carving', pivot);
  const triangles =
    (mesh.geometry.attributes.position.count + scene.children[0].geometry.attributes.position.count) / 3;
  const index = roles.indexOf(role);
  const times = [0, 0.25, 0.5, 0.75, 1];
  const rotation = (name, angles, axis) =>
    new T.QuaternionKeyframeTrack(
      name + '.quaternion',
      times,
      angles.flatMap((a) => new T.Quaternion().setFromAxisAngle(axis, a).toArray()),
    );
  const sway = [0.07, 0.012, 0.095, 0.053, 0.045, 0.033][index] * (winter ? -1 : 1);
  // Pawns rock, the stag and wolf nod, and the court looks from side to side.
  const idleAxis =
    role === 'pawn' ? new T.Vector3(0, 0, 1) : role === 'knight' ? new T.Vector3(1, 0, 0) : new T.Vector3(0, 1, 0);
  const idle = rotation('Carving', [0, sway, 0, -sway, 0], idleAxis);
  idle.scale(2.6 + index * 0.23 + (winter ? 0.35 : 0));
  const hop = [0.1, 0.036, 0.26, 0.13, 0.085, 0.067][index];
  const animations = [
    new T.AnimationClip('idle', -1, [idle]),
    new T.AnimationClip('move', -1, [
      new T.VectorKeyframeTrack(
        'Carving.position',
        times,
        [0, hop * 0.66, hop, hop * 0.66, 0].flatMap((h) => [0, h, 0]),
      ),
      rotation('Carving', [0, sway * 1.7, 0, -sway, 0], new T.Vector3(0, 0, 1)),
    ]),
    new T.AnimationClip('capture', -1, [
      rotation('Carving', [0, -sway, 4 * sway, 7 * sway, 12 * sway], new T.Vector3(0, 0, 1)),
      new T.VectorKeyframeTrack(
        'Carving.scale',
        times,
        [1, 1.035, 0.76, 0.42, 0.01].flatMap((s) => [s, s, s]),
      ),
    ]),
  ];
  return { scene, animations, triangles };
}

for (const winter of [false, true])
  for (const role of roles) {
    const { scene, animations, triangles } = sculpt(winter, role);
    const bytes = Buffer.from(await new GLTFExporter().parseAsync(scene, { binary: true, animations }));
    const file = (winter ? 'black' : 'white') + '-' + role + '.glb';
    console.log(file, triangles);
    await writeFile(new URL(file, dir), bytes);
    models.push({ file, triangles, sha256: createHash('sha256').update(bytes).digest('hex') });
  }
await writeFile(
  new URL('manifest.json', dir),
  JSON.stringify({ source: 'tool/board_3d/scripts/christmas.mjs', models }, null, 2) + '\n',
);
