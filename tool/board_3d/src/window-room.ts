import * as THREE from "three";
import { screenWindowGeometry, type ScreenWindowSettings } from "./screen-window";
import type { WindowView } from "./hologram-math";
import { createDisplayCabinet } from "./display-cabinet";

// The enclosure follows only deliberate orbit/lens changes. Head tracking
// changes the eye, leaving the frame, room and chess set in the same 3D space.
export function createWindowRoom(scene: THREE.Scene) {
  const group = new THREE.Group(); group.name = "screen-window-room"; scene.add(group);
  const cabinet = createDisplayCabinet(group);
  const geometries: THREE.BufferGeometry[] = [];
  const materials: THREE.Material[] = [];
  const panelColors = [0x20242a, 0x23272e, 0x1b1f25, 0x24282d, 0x181c22];
  const panelMaterials: THREE.MeshStandardMaterial[] = [];
  const panels = panelColors.map(color => {
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(18), 3));
    geometry.setAttribute("uv", new THREE.Float32BufferAttribute([0,0, 1,0, 1,1, 0,0, 1,1, 0,1], 2));
    const material = new THREE.MeshStandardMaterial({ color, roughness: .95, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1 });
    panelMaterials.push(material);
    const mesh = new THREE.Mesh(geometry, material);
    geometries.push(geometry); materials.push(material); group.add(mesh); return geometry;
  });
  const lineGeometry = new THREE.BufferGeometry();
  // Reserve once; switching styles and resizing only changes the active range.
  lineGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(1024 * 3), 3).setUsage(THREE.DynamicDrawUsage));
  const lineMaterial = new THREE.LineBasicMaterial({ color: 0x9b9da4, transparent: true, opacity: .17, depthWrite: false, toneMapped: false });
  const lines = new THREE.LineSegments(lineGeometry, lineMaterial); group.add(lines);
  geometries.push(lineGeometry); materials.push(lineMaterial);
  // A repeating, mipmapped grid on the actual horizontal floor keeps the board
  // grounded and receives its shadows. The enclosure floor is below this plane.
  const floorCanvas = document.createElement("canvas"); floorCanvas.width = floorCanvas.height = 256;
  const ctx = floorCanvas.getContext("2d")!;
  ctx.fillStyle = "#0d0f13"; ctx.fillRect(0, 0, 256, 256);
  ctx.fillStyle = "#87959d";
  ctx.fillRect(0, 0, 1, 256); ctx.fillRect(255, 0, 1, 256);
  ctx.fillRect(0, 0, 256, 1); ctx.fillRect(0, 255, 256, 1);
  const floorTexture = new THREE.CanvasTexture(floorCanvas);
  floorTexture.colorSpace = THREE.SRGBColorSpace;
  floorTexture.wrapS = floorTexture.wrapT = THREE.RepeatWrapping;
  floorTexture.repeat.set(100, 100); floorTexture.anisotropy = 4;
  const corners = (x: number, y: number, d: number) => [new THREE.Vector3(-x, -y, -d), new THREE.Vector3(x, -y, -d), new THREE.Vector3(x, y, -d), new THREE.Vector3(-x, y, -d)];
  return {
    group, floorTexture, cabinetFloorTexture: cabinet.floorTexture,
    setBrightness: cabinet.setBrightness,
    update(view: WindowView, settings: ScreenWindowSettings) {
      const glass = screenWindowGeometry(view, settings);
      const grid = settings.background === "lines";
      const isCabinet = settings.background === "cabinet";
      cabinet.group.visible = isCabinet; lines.visible = !isCabinet;
      lineMaterial.color.setHex(grid ? 0xd3dfe5 : 0x9b9da4);
      lineMaterial.opacity = grid ? .76 : .17;
      panelMaterials.forEach((material, i) => {
        const map = isCabinet && i < 4 ? cabinet.woodTexture : null;
        if (material.map !== map) { material.map = map; material.needsUpdate = true; }
        material.color.setHex(isCabinet ? i < 4 ? 0xffffff : 0x11151a : grid ? 0x070a0e : panelColors[i]);
        material.roughness = isCabinet && i < 4 ? .65 : .95;
      });
      const front = corners(glass.halfWidth, glass.halfHeight, glass.planeDistance);
      const backWidth = Math.max(glass.halfWidth * glass.backDistance / glass.planeDistance * .86, ...view.motionPoints.map(p => Math.abs(p.x) + .8));
      const backHeight = Math.max(glass.halfHeight * glass.backDistance / glass.planeDistance * .86, ...view.motionPoints.map(p => Math.abs(p.y) + .8));
      const back = corners(backWidth, backHeight, glass.backDistance);
      if (isCabinet) cabinet.update(view, glass, backWidth, backHeight);
      const quads = [[front[0],front[3],back[3],back[0]], [front[1],back[1],back[2],front[2]], [front[3],front[2],back[2],back[3]], [front[0],back[0],back[1],front[1]], back];
      quads.forEach(([a,b,c,d], index) => {
        const attribute = panels[index].getAttribute("position") as THREE.BufferAttribute;
        [a,b,c,a,c,d].forEach((v,i) => attribute.setXYZ(i,v.x,v.y,v.z));
        attribute.needsUpdate = true; panels[index].computeVertexNormals(); panels[index].computeBoundingSphere();
      });
      const vertices: number[] = [];
      const segment = (a: THREE.Vector3, b: THREE.Vector3) => vertices.push(...a.toArray(), ...b.toArray());
      for (let i=0;i<4;i++) segment(front[i], back[i]);
      for (const t of grid ? [.2,.4,.6,.8,1] : [.35,.7,1]) {
        const ring = front.map((p,i) => p.clone().lerp(back[i],t));
        for (let i=0;i<4;i++) segment(ring[i], ring[(i+1)%4]);
      }
      if (grid) {
        const columns = 8, rows = THREE.MathUtils.clamp(Math.round(columns * glass.halfHeight / glass.halfWidth), 6, 16);
        for (let i = 1; i < columns; i++) {
          const t = i / columns;
          const bottom = back[0].clone().lerp(back[1], t), top = back[3].clone().lerp(back[2], t);
          segment(bottom, top);
          segment(front[0].clone().lerp(front[1], t), bottom);
          segment(front[3].clone().lerp(front[2], t), top);
        }
        for (let i = 1; i < rows; i++) {
          const t = i / rows;
          const left = back[0].clone().lerp(back[3], t), right = back[1].clone().lerp(back[2], t);
          segment(left, right);
          segment(front[0].clone().lerp(front[3], t), left);
          segment(front[1].clone().lerp(front[2], t), right);
        }
      }
      const attribute = lineGeometry.getAttribute("position") as THREE.BufferAttribute;
      (attribute.array as Float32Array).set(vertices); attribute.needsUpdate = true;
      lineGeometry.setDrawRange(0, vertices.length / 3);
      lineGeometry.computeBoundingSphere();
      group.position.copy(view.position); group.quaternion.copy(view.rotation);
    },
    dispose() { group.removeFromParent(); cabinet.dispose(); floorTexture.dispose(); geometries.forEach(g=>g.dispose()); materials.forEach(m=>m.dispose()); },
  };
}
