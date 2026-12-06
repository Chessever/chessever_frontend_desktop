import * as THREE from "three";
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js";
import type { WindowView } from "./hologram-math";
import type { screenWindowGeometry } from "./screen-window";

// Seamless procedural walnut; generated once, with no downloaded assets.
function walnutTexture() {
  const canvas = document.createElement("canvas"); canvas.width = 1024; canvas.height = 512;
  const context = canvas.getContext("2d")!;
  const pixels = context.createImageData(canvas.width, canvas.height);
  for (let y = 0; y < canvas.height; y++) for (let x = 0; x < canvas.width; x++) {
    const u = x / canvas.width * Math.PI * 2, v = y / canvas.height * Math.PI * 2;
    const grain = v * 35 + Math.sin(u) * 2.4 + Math.sin(u * 3 + v * 2) * .6;
    const pores = Math.pow(.5 + .5 * Math.sin(grain * 3), 14);
    const figure = Math.sin(v * 4 + Math.sin(u) * .8) * 5 + Math.sin(grain) * 3;
    const noise = Math.sin(x * 127.1 + y * 311.7) * 1.5;
    const value = figure - pores * 13 + noise;
    const index = (y * canvas.width + x) * 4;
    pixels.data[index] = 87 + value;
    pixels.data[index + 1] = 53 + value * .7;
    pixels.data[index + 2] = 32 + value * .45;
    pixels.data[index + 3] = 255;
  }
  context.putImageData(pixels, 0, 0);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
  texture.anisotropy = 4;
  return texture;
}

export function createDisplayCabinet(parent: THREE.Group) {
  const group = new THREE.Group(); group.name = "display-cabinet"; group.visible = false; parent.add(group);
  const woodTexture = walnutTexture();
  const floorTexture = woodTexture.clone(); floorTexture.repeat.set(200 / 12, 200 / 8);
  const geometry = new RoundedBoxGeometry(1, 1, 1, 2, .055);
  const wood = new THREE.MeshStandardMaterial({ map: woodTexture, roughness: .6 });
  const brass = new THREE.MeshStandardMaterial({ color: 0x9c7950, metalness: .7, roughness: .4 });
  const led = new THREE.MeshBasicMaterial({ color: 0xffdfad, toneMapped: false });
  const add = (material: THREE.Material) => { const mesh = new THREE.Mesh(geometry, material); group.add(mesh); return mesh; };
  const frontFrame = Array.from({ length: 4 }, () => add(wood));
  const innerTrim = Array.from({ length: 4 }, () => add(brass));
  const rearFrame = Array.from({ length: 4 }, () => add(wood));
  const lampHousing = add(brass), lamp = add(led);
  const light = new THREE.RectAreaLight(0xffd4a0, 1.6, 8, .4); group.add(light);
  const fitFrame = (bars: THREE.Mesh[], x: number, y: number, width: number, depth: number, z: number) => {
    bars[0].position.set(-x + width / 2, 0, z); bars[1].position.set(x - width / 2, 0, z);
    bars[0].scale.set(width, y * 2, depth); bars[1].scale.copy(bars[0].scale);
    bars[2].position.set(0, y - width / 2, z); bars[3].position.set(0, -y + width / 2, z);
    bars[2].scale.set(Math.max(.01, x * 2 - width * 2), width, depth); bars[3].scale.copy(bars[2].scale);
  };
  return {
    group, woodTexture, floorTexture,
    setBrightness(value: number) { light.intensity = 1.6 * THREE.MathUtils.clamp(value, .3, 2); },
    update(view: WindowView, glass: ReturnType<typeof screenWindowGeometry>, backWidth: number, backHeight: number) {
      const { halfWidth: x, halfHeight: y, planeDistance: distance, backDistance } = glass;
      const width = Math.min(x, y) * .055;
      const depth = Math.min(distance * .025, (backDistance - distance) * .08);
      // The front face lies at the glass; thickness extends only into the room.
      fitFrame(frontFrame, x, y, width, depth, -distance - depth / 2 - .002);
      fitFrame(innerTrim, x - width, y - width, width * .12, depth * .35, -distance - depth * .65);
      fitFrame(rearFrame, backWidth * .985, backHeight * .985, width * .65, depth * .45, -backDistance + depth * .3);
      const t = .6, lampX = THREE.MathUtils.lerp(x, backWidth, t), lampY = THREE.MathUtils.lerp(y, backHeight, t);
      const lampZ = -THREE.MathUtils.lerp(distance, backDistance, t);
      lampHousing.position.set(0, lampY - width * .8, lampZ); lampHousing.scale.set(lampX * 1.35, width * .35, depth * .5);
      lamp.position.copy(lampHousing.position).add(new THREE.Vector3(0, -width * .1, depth * .27));
      lamp.scale.set(lampX * 1.3, width * .09, depth * .08);
      light.position.set(0, lampY - width, lampZ - depth);
      light.width = lampX * 1.3; light.height = Math.max(.2, width);
      light.quaternion.setFromRotationMatrix(new THREE.Matrix4().lookAt(light.position, new THREE.Vector3(0, -.4, -view.distance), new THREE.Vector3(0, 1, 0)));
    },
    dispose() { group.removeFromParent(); geometry.dispose(); wood.dispose(); brass.dispose(); led.dispose(); light.dispose(); woodTexture.dispose(); floorTexture.dispose(); },
  };
}
