// This entire module, including GLTFLoader, is imported only on theme selection.
import * as T from 'three';
import type { StudioTheme } from './studio-settings';
import { GLTFLoader, type GLTF } from 'three/addons/loaders/GLTFLoader.js';
import { clone } from 'three/addons/utils/SkeletonUtils.js';
import type { Role, BoardColor } from './cg-static';

export const SEASONAL_ROLES: readonly Role[] = ['pawn', 'rook', 'knight', 'bishop', 'queen', 'king'];
export const SEASONAL_IDENTITIES = (['white', 'black'] as const).flatMap(color => SEASONAL_ROLES.map(role => `${color}-${role}`));
const MAX_BYTES = 10 * 1024 * 1024;
export interface SeasonalActor {
  root: T.Group;
  facing: T.Group;
  frontOffset: number;
  mixer: T.AnimationMixer;
  actions: Record<'idle' | 'move' | 'capture', T.AnimationAction>;
  materials: T.Material[];
}

export function disposeSeasonalModels(models: Iterable<GLTF>) {
  const geometries = new Set<T.BufferGeometry>(), materials = new Set<T.Material>(), textures = new Set<T.Texture>();
  for (const model of models) model.scene.traverse(object => {
    if (!(object instanceof T.Mesh)) return;
    if (object instanceof T.SkinnedMesh) object.skeleton.dispose();
    geometries.add(object.geometry);
    for (const material of Array.isArray(object.material) ? object.material : [object.material]) {
      materials.add(material);
      for (const value of Object.values(material)) if (value instanceof T.Texture) textures.add(value);
    }
  });
  geometries.forEach(value => value.dispose());
  materials.forEach(value => value.dispose());
  const images = new Set<ImageBitmap>();
  textures.forEach(value => { if (typeof ImageBitmap !== 'undefined' && value.image instanceof ImageBitmap) images.add(value.image); value.dispose(); });
  images.forEach(value => value.close());
}

/** Reject incompatible art before swapping out the usable Classic board. */
export function validateSeasonalModel(model: GLTF) {
  for (const name of ['idle', 'move', 'capture']) {
    const clip = model.animations.find(value => value.name === name);
    if (!clip || !clip.tracks.length || !Number.isFinite(clip.duration) || clip.duration <= 0) throw new Error(`Missing animation: ${name}`);
  }
  const bounds = new T.Box3().setFromObject(model.scene);
  const size = bounds.getSize(new T.Vector3());
  if (bounds.isEmpty() || size.x > .9 || size.z > .9 || size.y > 2.14 || bounds.min.y < -.01 || bounds.max.y < .2 || Math.max(Math.abs(bounds.min.x), Math.abs(bounds.max.x), Math.abs(bounds.min.z), Math.abs(bounds.max.z)) > .45) throw new Error('Piece bounds exceed the board envelope');
  let triangles = 0;
  model.scene.traverse(object => {
    if (!(object instanceof T.Mesh)) return;
    triangles += (object.geometry.index?.count ?? object.geometry.getAttribute('position').count) / 3;
    for (const material of Array.isArray(object.material) ? object.material : [object.material]) {
      if (!(material instanceof T.MeshStandardMaterial)) throw new Error('Use standard PBR materials');
      for (const value of Object.values(material)) if (value instanceof T.Texture && (value.image?.width > 2048 || value.image?.height > 2048)) throw new Error('Texture exceeds 2K');
    }
    object.castShadow = true;
    object.receiveShadow = true;
  });
  if (!triangles || triangles > 3500) throw new Error('Piece triangle budget exceeded');
}

async function readModel(url: string, signal: AbortSignal, countBytes: (length: number) => void) {
  // Older bundled WebKit versions lack AbortSignal.any.
  const request = new AbortController();
  const abort = () => request.abort(signal.reason);
  const deadline = setTimeout(() => request.abort(), 30_000);
  signal.addEventListener('abort', abort, { once: true });
  try {
    if (signal.aborted) abort();
    const response = await fetch(url, { signal: request.signal });
    if (!response.ok || !response.body) throw new Error('Seasonal models unavailable');
    const reader = response.body.getReader();
    const chunks: Uint8Array[] = [];
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        countBytes(value.byteLength);
        chunks.push(value);
      }
    } finally {
      await reader.cancel();
      reader.releaseLock();
    }
    const buffer = new Uint8Array(chunks.reduce((size, chunk) => size + chunk.length, 0));
    let offset = 0;
    for (const chunk of chunks) {
      buffer.set(chunk, offset);
      offset += chunk.length;
    }
    return buffer;
  } finally {
    clearTimeout(deadline);
    signal.removeEventListener('abort', abort);
  }
}

export async function loadSeasonalAssets(theme: Exclude<StudioTheme, 'classic'>, signal: AbortSignal) {
  const models = new Map<string, GLTF>();
  const atlasSources = new Map<string, T.Texture['source']>();
  const manager = new T.LoadingManager();
  // GLBs must be self-contained; no surprise third-party or unbounded downloads.
  manager.setURLModifier(url => { if (!url.startsWith('blob:') && !url.startsWith('data:')) throw new Error('Embed textures in GLB'); return url; });
  const loader = new GLTFLoader(manager);
  let bytes = 0;
  try {
    // Sequential loading bounds memory and simplifies cancellation/cleanup.
    for (const identity of SEASONAL_IDENTITIES) {
      signal.throwIfAborted();
      const buffer = await readModel(`./board-assets/${theme}/${identity}.glb`, signal, length => {
        bytes += length;
        if (bytes > MAX_BYTES) throw new Error(`${theme} download budget exceeded`);
      });
      const model = await loader.parseAsync(buffer.buffer, '');
      models.set(identity, model);
      validateSeasonalModel(model);
      // Embedded copies of a shared atlas should occupy GPU memory only once.
      // Compare the encoded bytes, not artist-provided texture names.
      for (const [object, association] of model.parser.associations) {
        if (!(object instanceof T.Texture) || association.textures === undefined) continue;
        const sourceIndex = model.parser.json.textures[association.textures]?.source;
        const image = model.parser.json.images?.[sourceIndex];
        if (image?.bufferView === undefined) continue;
        const encoded = await model.parser.getDependency('bufferView', image.bufferView) as ArrayBuffer;
        const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', encoded));
        const key = `${image.mimeType}:${Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('')}`;
        const shared = atlasSources.get(key);
        if (shared && object.source !== shared) {
          if (typeof ImageBitmap !== 'undefined' && object.image instanceof ImageBitmap) object.image.close();
          object.source = shared;
        } else atlasSources.set(key, object.source);
      }
      signal.throwIfAborted();
    }
  } catch (error) {
    disposeSeasonalModels(models.values());
    throw error;
  }
  return {
    create(color: BoardColor, role: Role): SeasonalActor {
      const model = models.get(`${color}-${role}`)!;
      const root = new T.Group();
      const facing = new T.Group();
      facing.name = `${theme}-facing`;
      const character = clone(model.scene);
      root.add(facing);
      facing.add(character);
      const materials: T.Material[] = [];
      const copies = new Map<T.Material, T.Material>();
      const copyMaterial = (source: T.Material) => {
        let copy = copies.get(source);
        if (!copy) { copy = source.clone(); copies.set(source, copy); materials.push(copy); }
        return copy;
      };
      character.traverse(object => {
        if (!(object instanceof T.Mesh)) return;
        object.material = Array.isArray(object.material) ? object.material.map(copyMaterial) : copyMaterial(object.material);
      });
      const mixer = new T.AnimationMixer(character);
      const action = (name: string) => mixer.clipAction(model.animations.find(clip => clip.name === name)!);
      const actions = { idle: action('idle'), move: action('move'), capture: action('capture') };
      actions.idle.play();
      // Deterministic per-instance phase is assigned by the scene's square.
      return { root, facing, frontOffset: color === 'black' ? Math.PI : 0, mixer, actions, materials };
    },
    dispose() { disposeSeasonalModels(models.values()); models.clear(); },
  };
}
