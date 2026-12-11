// Board, ceramic materials, and original Staunton models adapted from
// design-a-new-realistic-chess-board/outputs/chess-studio/app/scene.ts.
import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import type { StaticPiece } from './cg-static';
// The diagonal cut is real geometry, including its exposed ceramic faces.
function clipAndCap(source: THREE.BufferGeometry, plane: THREE.Plane) {
  const flat = source.index ? source.toNonIndexed() : source.clone();
  const position = flat.getAttribute("position");
  const originalNormals = flat.getAttribute("normal");
  const vertices: number[] = [];
  const normals: number[] = [];
  const boundary: THREE.Vector3[] = [];
  const addTriangle = (a: THREE.Vector3, b: THREE.Vector3, c: THREE.Vector3, na: THREE.Vector3, nb: THREE.Vector3, nc: THREE.Vector3) => {
    vertices.push(...a.toArray(), ...b.toArray(), ...c.toArray());
    normals.push(...na.toArray(), ...nb.toArray(), ...nc.toArray());
  };
  for (let i = 0; i < position.count; i += 3) {
    const polygon = [0, 1, 2].map(n => new THREE.Vector3().fromBufferAttribute(position, i + n));
    const inputNormals = [0, 1, 2].map(n => new THREE.Vector3().fromBufferAttribute(originalNormals, i + n));
    const clipped: THREE.Vector3[] = [];
    const clippedNormals: THREE.Vector3[] = [];
    for (let j = 0; j < 3; j++) {
      const a = polygon[j], b = polygon[(j + 1) % 3];
      const da = plane.distanceToPoint(a), db = plane.distanceToPoint(b);
      if (da >= 0) { clipped.push(a); clippedNormals.push(inputNormals[j]); }
      if ((da >= 0) !== (db >= 0)) {
        const point = a.clone().lerp(b, da / (da - db));
        clipped.push(point);
        clippedNormals.push(inputNormals[j].clone().lerp(inputNormals[(j + 1) % 3], da / (da - db)).normalize());
        boundary.push(point);
      }
    }
    for (let j = 1; j < clipped.length - 1; j++) addTriangle(clipped[0], clipped[j], clipped[j + 1], clippedNormals[0], clippedNormals[j], clippedNormals[j + 1]);
  }
  if (boundary.length > 2) {
    const center = boundary.reduce((sum, p) => sum.add(p), new THREE.Vector3()).divideScalar(boundary.length);
    const u = new THREE.Vector3(0, 0, 1).cross(plane.normal).normalize();
    const v = plane.normal.clone().cross(u);
    boundary.sort((a, b) => Math.atan2(a.clone().sub(center).dot(v), a.clone().sub(center).dot(u)) - Math.atan2(b.clone().sub(center).dot(v), b.clone().sub(center).dot(u)));
    const capNormal = plane.normal.clone().negate();
    for (let j = 0; j < boundary.length; j++) addTriangle(center, boundary[(j + 1) % boundary.length], boundary[j], capNormal, capNormal, capNormal);
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.Float32BufferAttribute(vertices, 3));
  geometry.setAttribute("normal", new THREE.Float32BufferAttribute(normals, 3));
  flat.dispose();
  return geometry;
}

export function createStudioAssets() {
  const geometries = new Set<THREE.BufferGeometry>();
  const materials = new Set<THREE.Material>();
  const textures = new Set<THREE.Texture>();
  const keep = <T extends THREE.BufferGeometry>(g: T) => { geometries.add(g); return g; };
  const ownMaterial = <T extends THREE.Material>(m: T) => { materials.add(m); return m; };
  const mesh = (geometry: THREE.BufferGeometry, material: THREE.Material, parent: THREE.Object3D, x = 0, y = 0, z = 0) => {
    const item = new THREE.Mesh(geometry, material);
    item.position.set(x, y, z);
    item.castShadow = true;
    item.receiveShadow = true;
    parent.add(item);
    return item;
  };
  // Shared, deterministic micrograin gives the glaze a tactile surface at close range.
  const grainData = new Uint8Array(128 * 128 * 4);
  let seed = 82;
  for (let i = 0; i < grainData.length; i += 4) {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    const shade = 119 + (seed % 18);
    grainData[i] = grainData[i + 1] = grainData[i + 2] = shade;
    grainData[i + 3] = 255;
  }
  const grain = new THREE.DataTexture(grainData, 128, 128);
  grain.wrapS = grain.wrapT = THREE.RepeatWrapping;
  grain.repeat.set(3, 3);
  grain.needsUpdate = true;
  textures.add(grain);
  const ceramic = (color: number, roughness: number) => ownMaterial(new THREE.MeshStandardMaterial({ color, roughness, metalness: .03, bumpMap: grain, bumpScale: .005 }));
  const ivory = ceramic(0xe3d3b8, .47);
  const charcoal = ceramic(0x36393e, .43);
  const tileLight = ceramic(0xbeb49f, .74);
  const tileDark = ceramic(0x43484b, .69);
  const frameMaterial = ceramic(0x282b30, .51);
  const edgeMaterial = ownMaterial(new THREE.MeshStandardMaterial({ color: 0x56504a, metalness: .45, roughness: .48 }));
  const eyeMaterial = ownMaterial(new THREE.MeshStandardMaterial({ color: 0x151719, roughness: .52 }));

  const board = new THREE.Group();
  board.name = "board-64-squares";
  board.position.y = -.245;
  mesh(keep(new RoundedBoxGeometry(8.86, .42, 8.86, 5, .09)), frameMaterial, board, 0, -.02, 0);
  mesh(keep(new RoundedBoxGeometry(8.74, .065, 8.74, 3, .03)), edgeMaterial, board, 0, -.175, 0);
  mesh(keep(new RoundedBoxGeometry(8.68, .14, 8.68, 3, .045)), frameMaterial, board, 0, -.265, 0);
  // Board surface is y=.245; frame catches a narrow, physically lit bevel.
  const tileGeometry = keep(new RoundedBoxGeometry(.999, .11, .999, 2, .008));
  for (let rank = 0; rank < 8; rank++) for (let file = 0; file < 8; file++) {
    const square = mesh(tileGeometry, (file + rank) % 2 === 1 ? tileLight : tileDark, board, file - 3.5, .19, 3.5 - rank);
    square.name = `${String.fromCharCode(97 + file)}${rank + 1}`;
  }

  // A single high-resolution atlas lays fine, unobtrusive coordinates on the rim.
  const labelCanvas = document.createElement("canvas");
  labelCanvas.width = labelCanvas.height = 1024;
  const ctx = labelCanvas.getContext("2d")!;
  ctx.fillStyle = "#c5baa4";
  ctx.font = "500 15px Arial";
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  for (let i = 0; i < 8; i++) {
    const p = (i + .88) / 8.76 * 1024;
    ctx.fillText("abcdefgh"[i], p, 999);
    ctx.save(); ctx.translate(p, 25); ctx.rotate(Math.PI); ctx.fillText("abcdefgh"[i], 0, 0); ctx.restore();
    ctx.fillText(String(8 - i), 25, p);
    ctx.save(); ctx.translate(999, p); ctx.rotate(Math.PI); ctx.fillText(String(8 - i), 0, 0); ctx.restore();
  }
  const labels = new THREE.CanvasTexture(labelCanvas);
  labels.colorSpace = THREE.SRGBColorSpace;
  labels.anisotropy = Math.min(8, 8);
  textures.add(labels);
  const labelMaterial = ownMaterial(new THREE.MeshBasicMaterial({ map: labels, transparent: true, opacity: .63, depthWrite: false }));
  const labelPlane = mesh(keep(new THREE.PlaneGeometry(8.76, 8.76)), labelMaterial, board, 0, .199, 0);
  labelPlane.rotation.x = -Math.PI / 2;
  labelPlane.castShadow = false;

  const lathe = (points: number[][]) => keep(new THREE.LatheGeometry(points.map(([r, h]) => new THREE.Vector2(r, h)), 64));
  const sphere = (radius: number) => keep(new THREE.SphereGeometry(radius, 40, 28));
  const base = [[0, 0], [.28, 0], [.315, .015], [.34, .04], [.35, .075], [.35, .115], [.338, .15], [.309, .185], [.303, .205], [.306, .23], [.293, .249], [.256, .263], [.249, .285], [.258, .301], [.249, .32]];
  const withBase = (upper: number[][]) => lathe([...base, ...upper]);
  const forms: Record<StaticPiece['role'], THREE.Group> = {} as Record<StaticPiece['role'], THREE.Group>;
  const add = (g: THREE.BufferGeometry, parent: THREE.Object3D, x = 0, y = 0, z = 0, mat = ivory) => mesh(g, mat, parent, x, y, z);

  const pawn = new THREE.Group();
  add(withBase([[.204, .34], [.171, .41], [.143, .50], [.127, .59], [.134, .64], [.176, .68], [.184, .715], [.171, .75], [.116, .765], [0, .765]]), pawn);
  add(sphere(.208), pawn, 0, .935);
  pawn.scale.setScalar(.83);
  forms.pawn = pawn;

  const rook = new THREE.Group();
  add(withBase([[.22, .35], [.195, .47], [.183, .67], [.19, .94], [.205, 1.08], [.255, 1.105], [.279, 1.14], [.281, 1.19], [.258, 1.21], [.27, 1.235], [.274, 1.365], [.19, 1.365], [.183, 1.265], [0, 1.265]]), rook);
  const merlon = keep(new RoundedBoxGeometry(.155, .18, .12, 2, .012));
  for (let i = 0; i < 6; i++) { const a = i / 6 * Math.PI * 2; const m = add(merlon, rook, Math.sin(a) * .227, 1.42, Math.cos(a) * .227); m.rotation.y = a; }
  forms.rook = rook;

  const bishop = new THREE.Group();
  add(withBase([[.211, .35], [.169, .49], [.123, .79], [.126, 1.025], [.177, 1.055], [.201, 1.09], [.19, 1.128], [.131, 1.148], [.127, 1.22], [0, 1.22]]), bishop);
  const mitre = new THREE.SphereGeometry(1, 48, 36);
  mitre.scale(.222, .32, .222);
  const cutNormal = new THREE.Vector3(-.75, .66, 0).normalize();
  add(keep(clipAndCap(mitre, new THREE.Plane(cutNormal, -.093))), bishop, 0, 1.425);
  add(keep(clipAndCap(mitre, new THREE.Plane(cutNormal.clone().negate(), .055))), bishop, 0, 1.425);
  mitre.dispose();
  add(sphere(.056), bishop, 0, 1.754);
  forms.bishop = bishop;

  const queen = new THREE.Group();
  add(withBase([[.217, .347], [.184, .47], [.146, .76], [.129, 1.04], [.153, 1.225], [.204, 1.25], [.224, 1.289], [.215, 1.33], [.158, 1.355], [.147, 1.409], [.174, 1.455], [.234, 1.56], [.253, 1.635], [.245, 1.685], [.176, 1.66], [.157, 1.56], [0, 1.56]]), queen);
  const crownPetal = keep(new THREE.ConeGeometry(.058, .19, 16));
  const crownBead = sphere(.048);
  for (let i = 0; i < 8; i++) { const a = i / 8 * Math.PI * 2; const x = Math.sin(a) * .226, z = Math.cos(a) * .226; const petal = add(crownPetal, queen, x, 1.725, z); petal.rotation.z = -Math.sin(a) * .2; petal.rotation.x = Math.cos(a) * .2; add(crownBead, queen, x * 1.055, 1.82, z * 1.055); }
  add(sphere(.073), queen, 0, 1.72);
  forms.queen = queen;

  const king = new THREE.Group();
  add(withBase([[.217, .35], [.185, .47], [.155, .74], [.132, 1.095], [.149, 1.30], [.20, 1.332], [.229, 1.371], [.218, 1.411], [.158, 1.434], [.148, 1.487], [.19, 1.53], [.223, 1.596], [.223, 1.663], [.20, 1.692], [.133, 1.72], [.103, 1.76], [0, 1.765]]), king);
  add(keep(new RoundedBoxGeometry(.10, .39, .10, 3, .018)), king, 0, 1.948);
  add(keep(new RoundedBoxGeometry(.31, .103, .10, 3, .018)), king, 0, 1.981);
  forms.king = king;

  const knight = new THREE.Group();
  add(withBase([[.218, .342], [.205, .385], [0, .385]]), knight);
  const horse = new THREE.Shape();
  horse.moveTo(-.225, .36);
  horse.bezierCurveTo(-.257, .6, -.275, .88, -.236, 1.1);
  horse.bezierCurveTo(-.217, 1.31, -.171, 1.44, -.125, 1.53);
  horse.lineTo(-.156, 1.747); horse.quadraticCurveTo(-.063, 1.725, -.013, 1.61);
  horse.lineTo(.075, 1.698); horse.quadraticCurveTo(.138, 1.63, .139, 1.513);
  horse.bezierCurveTo(.197, 1.47, .287, 1.382, .376, 1.309);
  horse.quadraticCurveTo(.449, 1.257, .414, 1.196);
  horse.lineTo(.359, 1.134); horse.quadraticCurveTo(.29, 1.109, .242, 1.159);
  horse.lineTo(.159, 1.215); horse.quadraticCurveTo(.093, 1.19, .093, 1.071);
  horse.bezierCurveTo(.088, .89, .139, .73, .214, .595);
  horse.quadraticCurveTo(.275, .477, .223, .367);
  horse.closePath();
  const horseGeo = keep(new THREE.ExtrudeGeometry(horse, { depth: .21, bevelEnabled: true, bevelSegments: 5, steps: 1, bevelSize: .057, bevelThickness: .054, curveSegments: 24 }));
  horseGeo.translate(0, 0, -.105);
  add(horseGeo, knight);
  const eye = sphere(.021);
  const nostril = sphere(.012);
  for (const side of [-1, 1]) {
    const e = add(eye, knight, .099, 1.425, side * .159, eyeMaterial); e.scale.z = .3; e.userData.fixedMaterial = true;
    const n = add(nostril, knight, .344, 1.264, side * .15, eyeMaterial); n.scale.z = .28; n.userData.fixedMaterial = true;
  }
  // A shallow raised mane follows the arched back without a cartoon silhouette.
  const maneCurve = new THREE.CatmullRomCurve3([new THREE.Vector3(-.25, .53, 0), new THREE.Vector3(-.28, .86, 0), new THREE.Vector3(-.24, 1.16, 0), new THREE.Vector3(-.14, 1.53, 0)]);
  add(keep(new THREE.TubeGeometry(maneCurve, 30, .038, 10, false)), knight);
  forms.knight = knight;

  // Static contact occlusion complements the actual light-cast shadows.
  const aoCanvas = document.createElement("canvas"); aoCanvas.width = aoCanvas.height = 128;
  const aoCtx = aoCanvas.getContext("2d")!;
  const gradient = aoCtx.createRadialGradient(64, 64, 18, 64, 64, 64);
  gradient.addColorStop(0, "rgba(0,0,0,.62)"); gradient.addColorStop(.4, "rgba(0,0,0,.36)"); gradient.addColorStop(1, "rgba(0,0,0,0)");
  aoCtx.fillStyle = gradient; aoCtx.fillRect(0, 0, 128, 128);
  const aoTexture = new THREE.CanvasTexture(aoCanvas); textures.add(aoTexture);
  const aoMaterial = ownMaterial(new THREE.MeshBasicMaterial({ map: aoTexture, transparent: true, depthWrite: false, opacity: .55 }));
  const aoGeometry = keep(new THREE.PlaneGeometry(.96, .96));

  const templates = new Map<string, THREE.Group>();
  for (const color of ['white', 'black'] as const) for (const role of Object.keys(forms) as StaticPiece['role'][]) {
    const piece = forms[role].clone(true);
    if (role === 'knight') piece.rotation.y = color === 'white' ? Math.PI / 2 : -Math.PI / 2;
    piece.traverse(item => { if (item instanceof THREE.Mesh && !item.userData.fixedMaterial) item.material = color === 'white' ? ivory : charcoal; });
    const contact = new THREE.Mesh(aoGeometry, aoMaterial);
    contact.rotation.x = -Math.PI / 2;
    contact.position.y = .009;
    contact.userData.contact = true;
    piece.add(contact);
    templates.set(`${color}-${role}`, piece);
  }
  const floor = mesh(keep(new THREE.PlaneGeometry(200, 200)), ownMaterial(new THREE.MeshStandardMaterial({color: 0x0d0f13, roughness: .91})), board, 0, -.35, 0);
  floor.rotation.x = -Math.PI / 2; floor.castShadow = false;
  const boardContact = new THREE.Mesh(keep(new THREE.PlaneGeometry(10.8, 10.8)), ownMaterial(new THREE.MeshBasicMaterial({map: aoTexture, transparent: true, opacity: .8, depthWrite: false})));
  boardContact.rotation.x = -Math.PI / 2; boardContact.position.y = -.345; board.add(boardContact);
  return {board, floor, labels: labelPlane, templates, boardContact, dispose: () => {
    geometries.forEach(g => g.dispose()); materials.forEach(m => m.dispose()); textures.forEach(t => t.dispose());
  }};
}
