import * as T from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import type { BezelText } from './board-surface';

/** Physical nameplates extend the frame without obscuring squares or coordinates. */
export function createPlayerBezel(invalidate: () => void) {
  const group = new T.Group();
  group.visible = false;
  const panels = new Map<'white' | 'black', { canvas: HTMLCanvasElement; texture: T.CanvasTexture; text: T.Mesh; value: string; flagUrl?: string | null; flag?: HTMLImageElement; data?: BezelText }>();
  const frame = new T.MeshStandardMaterial({ color: 0x282b30, roughness: .51, metalness: .08 });
  const geometry = new RoundedBoxGeometry(8.86, .42, .46, 4, .035);
  const plane = new T.PlaneGeometry(8.45, .34);
  for (const color of ['white', 'black'] as const) {
    const z = color === 'white' ? 4.61 : -4.61;
    const edge = new T.Mesh(geometry, frame);
    edge.position.set(0, -.265, z); edge.castShadow = edge.receiveShadow = true; group.add(edge);
    const canvas = document.createElement('canvas'); canvas.width = 2048; canvas.height = 84;
    const texture = new T.CanvasTexture(canvas); texture.colorSpace = T.SRGBColorSpace; texture.anisotropy = 4;
    const text = new T.Mesh(plane, new T.MeshBasicMaterial({ map: texture, transparent: true, depthWrite: false, toneMapped: false }));
    text.userData.player = color;
    text.rotation.x = -Math.PI / 2; text.rotation.z = color === 'black' ? Math.PI : 0; text.position.set(0, -.046, z); group.add(text);
    panels.set(color, { canvas, texture, text, value: '' });
  }
  const fit = (ctx: CanvasRenderingContext2D, value: string, width: number) => {
    if (ctx.measureText(value).width <= width) return value;
    let text = value;
    while (text.length && ctx.measureText(`${text}…`).width > width) text = text.slice(0, -1);
    return `${text}…`;
  };
  const api = { group,
    dispose() {
      for (const panel of panels.values()) {
        if (panel.flag) panel.flag.onload = panel.flag.onerror = null;
      }
    },
    updateView(position: T.Vector3, target: T.Vector3) {
      const x = position.x - target.x, y = position.y - target.y, z = position.z - target.z;
      // Use the orbit camera so head tracking does not toggle the labels.
      const elevated = Math.atan2(y, Math.hypot(x, z)) > Math.PI / 4;
      for (const [color, panel] of panels) {
        panel.text.rotation.z = elevated
          ? (z < 0 ? Math.PI : 0)
          : (color === 'black' ? Math.PI : 0);
      }
    },
    update(color: 'white' | 'black', data: BezelText) {
      const panel = panels.get(color)!;
      const value = JSON.stringify(data); if (panel.value === value) return;
      panel.value = value;
      panel.data = data;
      if (panel.flagUrl !== data.flagUrl) {
        if (panel.flag) panel.flag.onload = panel.flag.onerror = null;
        panel.flagUrl = data.flagUrl;
        panel.flag = undefined;
        if (data.flagUrl) {
          const flag = new Image();
          flag.crossOrigin = 'anonymous';
          panel.flag = flag;
          flag.onload = () => {
            panel.value = '';
            api.update(color, panel.data!);
            invalidate();
          };
          flag.src = data.flagUrl;
        }
      }
      const ctx = panel.canvas.getContext('2d')!;
      ctx.clearRect(0, 0, 2048, 84);
      ctx.fillStyle = data.active ? '#7bd8e8' : '#e6d4b5';
      ctx.fillRect(0, 12, 7, 60);
      ctx.font = '600 54px system-ui, sans-serif'; ctx.textBaseline = 'middle';
      const name = fit(ctx, data.name, 920);
      const flag = panel.flag;
      const hasFlag = flag?.complete && flag.naturalWidth > 0;
      const nameX = hasFlag ? 136 : 28;
      if (hasFlag) {
        const scale = Math.min(88 / flag.naturalWidth, 56 / flag.naturalHeight);
        const width = flag.naturalWidth * scale, height = flag.naturalHeight * scale;
        ctx.drawImage(flag, 28 + (88 - width) / 2, (84 - height) / 2, width, height);
      }
      ctx.fillText(name, nameX, 42);
      const detailX = nameX + ctx.measureText(name).width + 28;
      ctx.font = '44px system-ui, sans-serif'; ctx.fillStyle = '#abb1bc';
      ctx.fillText(fit(ctx, data.detail, 1580 - detailX), detailX, 42);
      ctx.fillStyle = data.low ? '#ff8888' : data.active ? '#7bd8e8' : '#f1eadc';
      ctx.font = '600 60px monospace'; ctx.textAlign = 'right';
      ctx.fillText(fit(ctx, data.clock, 400), 2020, 42); ctx.textAlign = 'left';
      panel.texture.needsUpdate = true;
    },
  };
  return api;
}
