import * as T from 'three';
import type { StudioTheme } from './studio-settings';
import { loadSeasonalAssets, type SeasonalActor } from './seasonal-assets';
import type { BoardColor, Role } from './cg-static';
import { halloweenCapture as seasonalCapture } from './halloween-capture';

export interface SeasonalConfig {
  theme: Exclude<StudioTheme, 'classic'>;
  group: T.Group;
  geometries: Set<T.BufferGeometry>;
  materials: Set<T.Material>;
  tileLight: T.Material;
  tileDark: T.Material;
  frame: T.Material;
  sphere: T.BufferGeometry;
  flames: T.Mesh[];
  mist: T.Mesh[];
  spark: number;
  ringColor?: number;
  smokeColor?: number;
  lighting: { key: number; rim: number };
  effects?: {
    start(move: NonNullable<ReturnType<typeof seasonalCapture>>, duration: number, victim: T.Object3D): void;
    update(progress: number, elapsedMs: number): void;
    clear(): void;
  };
  animate?: (elapsed: number, reduced: boolean) => void;
}
const CAPTURE_MS = 900;
export async function createSeasonalTheme(config: SeasonalConfig, signal: AbortSignal) {
  const { group, geometries, materials, tileLight, tileDark, frame, sphere, flames, mist } = config;
  let assets: Awaited<ReturnType<typeof loadSeasonalAssets>>;
  try { assets = await loadSeasonalAssets(config.theme, signal); }
  catch (error) { group.traverse(object => { if (object instanceof T.InstancedMesh) object.dispose(); }); geometries.forEach(value => value.dispose()); materials.forEach(value => value.dispose()); throw error; }
  const geometry = <G extends T.BufferGeometry>(value: G) => { geometries.add(value); return value; };
  const material = <M extends T.Material>(value: M) => { materials.add(value); return value; };
  const restored = new Map<T.Mesh, T.Material | T.Material[]>();
  const actors = new Map<T.Object3D, SeasonalActor>();
  const captures = new Map<T.Object3D, { start: number; at: T.Vector3 }>();

  // One bounded particle buffer and ring are reused for every capture.
  const count = 72, positions = new Float32Array(count * 3);
  const particleGeometry = geometry(new T.BufferGeometry());
  particleGeometry.setAttribute('position', new T.BufferAttribute(positions, 3).setUsage(T.DynamicDrawUsage));
  const particleMaterial = material(new T.ShaderMaterial({
    transparent: true, depthWrite: false, blending: T.AdditiveBlending,
    uniforms: { opacity: { value: 0 }, tint: { value: new T.Color(config.spark) } },
    vertexShader: 'void main(){vec4 p=modelViewMatrix*vec4(position,1.);gl_Position=projectionMatrix*p;gl_PointSize=min(36.,140./max(1.,-p.z));}',
    fragmentShader: 'uniform float opacity;uniform vec3 tint;void main(){float r=length(gl_PointCoord-.5)*2.;if(r>1.)discard;gl_FragColor=vec4(tint,opacity*(1.-r)*(1.-r));}',
  }));
  const particles = new T.Points(particleGeometry, particleMaterial);
  particles.frustumCulled = false; particles.visible = false; group.add(particles);
  const ringMaterial = material(new T.MeshBasicMaterial({ color: config.ringColor ?? config.spark, transparent: true, opacity: 0, depthWrite: false, side: T.DoubleSide, blending: T.AdditiveBlending }));
  const ring = new T.Mesh(geometry(new T.RingGeometry(.35, .39, 48)), ringMaterial);
  ring.rotation.x = -Math.PI / 2; ring.visible = false; group.add(ring);
  const smokeMaterial = material(new T.MeshBasicMaterial({ color: config.smokeColor ?? config.spark, transparent: true, opacity: 0, depthWrite: false }));
  const smoke = new T.Mesh(sphere, smokeMaterial); smoke.visible = false; group.add(smoke);
  const release = (actor: SeasonalActor) => {
    actor.mixer.stopAllAction(); actor.mixer.uncacheRoot(actor.mixer.getRoot());
    actor.root.traverse(object => { if (object instanceof T.SkinnedMesh) object.skeleton.dispose(); });
    actor.materials.forEach(value => value.dispose());
    actor.root.removeFromParent();
  };
  const clearEffects = () => {
    for (const object of captures.keys()) { const actor = actors.get(object); if (actor) { release(actor); actors.delete(object); } }
    config.effects?.clear();
    captures.clear(); particles.visible = ring.visible = smoke.visible = false;
  };
  let elapsed = 0;
  return {
    group,
    lighting: config.lighting,
    captureFor: seasonalCapture,
    attach(board: T.Group) {
      board.traverse(object => {
        if (!(object instanceof T.Mesh) || object.userData.contact || object.geometry.type === 'PlaneGeometry' || !(object.material instanceof T.MeshStandardMaterial)) return;
        restored.set(object, object.material);
        object.material = /^[a-h][1-8]$/.test(object.name) ? ((object.name.charCodeAt(0) - 97 + Number(object.name[1]) - 1) % 2 ? tileLight : tileDark) : frame;
      });
    },
    create(color: BoardColor, role: Role, phase: number) {
      const actor = assets.create(color, role);
      actor.actions.idle.time = phase * actor.actions.idle.getClip().duration;
      actor.mixer.update(0);
      actors.set(actor.root, actor);
      return actor.root;
    },
    retain(roots: Set<T.Object3D>) {
      for (const [root, actor] of actors) if (!roots.has(root) && !captures.has(root)) { release(actor); actors.delete(root); }
    },
    move(root: T.Object3D, duration: number) {
      const actor = actors.get(root);
      if (!actor) return;
      const action = actor.actions.move;
      action.blendMode = T.AdditiveAnimationBlendMode;
      action.reset().setLoop(T.LoopOnce, 1).setDuration(Math.max(.001, duration / 1000)).play();
    },
    capture(root: T.Object3D, now: number, move: NonNullable<ReturnType<typeof seasonalCapture>>, duration: number) {
      clearEffects();
      const actor = actors.get(root);
      if (!actor) return;
      actor.actions.idle.stop(); actor.actions.move.stop();
      actor.actions.capture.reset().setLoop(T.LoopOnce, 1).setDuration(CAPTURE_MS / 1000).play();
      actor.materials.forEach(value => { if (value instanceof T.MeshStandardMaterial) { value.alphaHash = true; value.needsUpdate = true; } });
      captures.set(root, { start: now, at: root.position.clone() });
      if (config.effects) config.effects.start(move, duration, root);
      else particles.visible = ring.visible = smoke.visible = true;
    },
    clearEffects,
    faceCamera(camera: T.Camera) {
      const view = camera.matrixWorld.elements;
      // Rotate about the anchored base only; animation clips keep their own transforms.
      // At overhead, screen-down supplies a stable heading instead of a zero projection.
      const overhead = view[8] * view[8] + view[10] * view[10] < 1e-8;
      const heading = overhead ? Math.atan2(-view[4], -view[6]) : Math.atan2(view[8], view[10]);
      for (const actor of actors.values()) actor.facing.rotation.y = heading - actor.frontOffset;
    },
    update(now: number, delta: number, reduced: boolean) {
      if (reduced) clearEffects();
      else elapsed += delta;
      for (const [root, actor] of actors) {
        if (reduced) { actor.mixer.setTime(0); continue; }
        actor.mixer.update(delta);
        const capture = captures.get(root);
        if (!capture) continue;
        const t = Math.min(1, (now - capture.start) / CAPTURE_MS);
        actor.materials.forEach(value => { value.opacity = 1 - t; });
        if (t === 1) { release(actor); actors.delete(root); captures.delete(root); config.effects?.clear(); particles.visible = ring.visible = smoke.visible = false; continue; }
        if (config.effects) { config.effects.update(t, now - capture.start); continue; }
        for (let i = 0; i < count; i++) {
          const angle = i * 2.39996 + t * 2.2;
          const radius = (.1 + (i % 9) / 18) * (1 + t * 1.8);
          positions[i * 3] = capture.at.x + Math.cos(angle) * radius;
          positions[i * 3 + 1] = capture.at.y + .18 + t * (1.6 + i % 5 * .25);
          positions[i * 3 + 2] = capture.at.z + Math.sin(angle) * radius;
        }
        particleGeometry.getAttribute('position').needsUpdate = true;
        particleMaterial.uniforms.opacity.value = Math.sin(Math.PI * t) * .85;
        ring.position.copy(capture.at).setY(.045); ring.scale.setScalar(.4 + t * 2.5); ringMaterial.opacity = (1 - t) * .85;
        smoke.position.copy(capture.at).add(new T.Vector3(0, .3 + t * .8, 0)); smoke.scale.set(.15 + t * .65, .2 + t * .9, .15 + t * .65); smokeMaterial.opacity = Math.sin(Math.PI * t) * .2;
      }
      config.animate?.(elapsed, reduced);
      flames.forEach((flame, i) => { flame.scale.y = .15 * (1 + (reduced ? 0 : Math.sin(elapsed * 7 + i * 2.1) * .18)); });
      mist.forEach((wisp, i) => { wisp.position.x = (i % 4 - 1.5) * 3 + Math.sin(elapsed * .18 + i) * .35; });
    },
    dispose() {
      clearEffects();
      actors.forEach(release); actors.clear();
      for (const [object, surface] of restored) object.material = surface;
      restored.clear(); group.removeFromParent();
      group.traverse(object => { if (object instanceof T.InstancedMesh) object.dispose(); });
      geometries.forEach(value => value.dispose()); materials.forEach(value => value.dispose()); assets.dispose();
    },
  };
}

export type SeasonalTheme = Awaited<ReturnType<typeof createSeasonalTheme>>;
