import { createPlayerBezel } from './three-bezel';
import type { BezelText } from './board-surface';
import { applyWindowView, captureWindowView, stabilizePose, windowPosition, projectWindowPoint, type WindowResponse, type HeadPose, type HeadMapping, type WindowView } from './hologram-math';
import { createWindowRoom } from './window-room';
import { DEFAULT_HOLOGRAM_TUNING, normalizeHologramTuning, type HologramTuning } from './hologram-settings';
import { applyScreenWindow, screenWindowGeometry, DEFAULT_SCREEN_WINDOW, normalizeScreenWindow, type ScreenWindowSettings, type ProjectionMode } from './screen-window';
import * as T from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { RectAreaLightUniformsLib } from 'three/addons/lights/RectAreaLightUniformsLib.js';
import { createStudioAssets } from './studio-assets';
import { DEFAULT_LIGHTING, type LightingSettings, type CameraPreset } from './studio-settings';
import { readPieces, uciToKeys } from './cg-static';
import type { BoardSurfaceProps, ImmersiveCameraView } from './board-surface';
import { boardPoint, squareWorld, worldSquare } from './three-geometry';
import { ThemeLoad } from './theme-load';
import type { SeasonalTheme } from './seasonal-theme';
import type { StudioTheme } from './studio-settings';
export type ThemeStatus = StudioTheme | 'loading' | 'error';
function disposeTree(root: T.Object3D) {
  const geometries = new Set<T.BufferGeometry>();
  const materials = new Set<T.Material>();
  root.traverse((o) => {
    if (!(o instanceof T.Mesh))
      return;
    geometries.add(o.geometry);
    for (const m of Array.isArray(o.material) ? o.material : [o.material])
      materials.add(m);
  });
  geometries.forEach((g) => g.dispose());
  materials.forEach((m) => { if ('map' in m && m.map instanceof T.Texture)
    m.map.dispose(); m.dispose(); });
}
export class ThreeBoardScene {
  readonly scene = new T.Scene();
  private readonly playerBezel = createPlayerBezel(() => this.invalidate());
  setBezelPlayer(color: 'white' | 'black', value: BezelText) { this.playerBezel.update(color, value); this.invalidate(); }
  readonly camera = new T.PerspectiveCamera(36, 1, .1, 80);
  readonly renderCamera = this.camera.clone();
  private hologramEnabled = false;
  private hologramView: WindowView | null = null;
  private projectionMode: ProjectionMode = 'gallery';
  private headMapping: HeadMapping = {halfRange:1,source:'camera'};
  private hologramStrength = 1;
  private hologramTuning = {...DEFAULT_HOLOGRAM_TUNING};
  private screenSettings = {...DEFAULT_SCREEN_WINDOW};
  private readonly rawHead = new T.Vector3(0,0,1);
  private readonly windowRoom = createWindowRoom(this.scene);
  private windowResponse: WindowResponse = {x:0,y:0,z:0,planeDistance:1,zoom:1,shiftX:0,shiftY:0};
  private renderFrames = 0;
  private cameraEvents: {time:number;message:string}[] = [];
  private effectiveMapping(): HeadMapping { return this.hologramTuning.headRange > 0 ? {halfRange:this.hologramTuning.headRange,source:'manual'} : this.headMapping; }
  private noteCamera(message: string) {this.cameraEvents=[{time:performance.now(),message},...this.cameraEvents].slice(0,6);}
  setScreenWindow(settings: ScreenWindowSettings) {this.screenSettings=normalizeScreenWindow(settings);this.hologramView=null;this.invalidate();}
  setHologramTuning(tuning: HologramTuning) {
    this.hologramTuning=normalizeHologramTuning(tuning);
    const stable=stabilizePose({x:this.rawHead.x,y:this.rawHead.y,distance:this.rawHead.z},{x:this.desiredHead.x,y:this.desiredHead.y,distance:this.desiredHead.z},this.hologramTuning);
    this.desiredHead.set(stable.x,stable.y,T.MathUtils.clamp(stable.distance,.65,1.65));this.invalidate();
  }
  getHologramDiagnostics() {
    const view=this.hologramView, response=this.windowResponse;
    let travelPixels=0;
    if(view && this.hologramEnabled)for(const point of view.motionPoints){
      const before=new T.Vector2(-point.x*view.distance/point.z/view.worldPerPixel,-point.y*view.distance/point.z/view.worldPerPixel);
      travelPixels=Math.max(travelPixels,before.distanceTo(projectWindowPoint(view,response,point)));
    }
    const glass=this.projectionMode==='window' && view ? screenWindowGeometry(view,this.screenSettings):null;
    return {mode:this.projectionMode,screenWindow:glass?{planeDistance:glass.planeDistance,eyeDistance:glass.planeDistance+response.z,xPercent:response.x/glass.halfWidth*100,frontGap:glass.nearest-glass.planeDistance}:null,
      active:this.hologramEnabled,filtered:{x:this.desiredHead.x,y:this.desiredHead.y,distance:this.desiredHead.z},rendered:{x:this.head.x,y:this.head.y,distance:this.head.z},
      yaw:view?T.MathUtils.radToDeg(Math.atan2(response.x,view.distance+response.z)):0,pitch:view?T.MathUtils.radToDeg(Math.atan2(response.y,view.distance+response.z)):0,
      travelPixels,position:view?windowPosition(view,response):null,mapping:{...this.effectiveMapping()},tuning:{...this.hologramTuning},framing:{zoom:response.zoom,shiftX:response.shiftX,shiftY:response.shiftY},
      boardWidth:view?.boardSize.x??0,boardHeight:view?.boardSize.y??0,width:this.host.clientWidth,height:this.host.clientHeight,fov:this.camera.fov,strength:this.hologramStrength,
      cameraDistance:view?.distance??this.camera.position.length(),renderFrames:this.renderFrames,cameraPosition:this.renderCamera.position.toArray(),dpr:this.renderer.getPixelRatio(),events:this.cameraEvents};
  }
  private readonly head = new T.Vector3(0,0,1);
  private readonly desiredHead = new T.Vector3(0,0,1);
  private lastRender = 0;
  private get interactionCamera() { return this.renderCamera; }
  setOrbitEnabled(enabled: boolean) { this.controls.enabled = enabled; }
  zoomBy(factor: number) {
    this.camera.position.setLength(T.MathUtils.clamp(
      this.camera.position.length() * factor, this.controls.minDistance, this.controls.maxDistance));
    this.cameraChanged();
  }
  setHologram(enabled: boolean) {
    if(enabled===this.hologramEnabled)return;
    this.hologramEnabled = enabled && !this.reducedMotion.matches;
    this.controls.autoRotate=false;this.rawHead.set(0,0,1);
    this.hologramView=null;this.head.set(0,0,1);this.desiredHead.copy(this.head);this.invalidate();
  }
  setHeadPose(pose: HeadPose) {
    if(![pose.x,pose.y,pose.distance].every(Number.isFinite))return;
    this.rawHead.set(pose.x,pose.y,pose.distance);
    const stable=stabilizePose(pose,{x:this.desiredHead.x,y:this.desiredHead.y,distance:this.desiredHead.z},this.hologramTuning);
    this.desiredHead.set(stable.x,stable.y,T.MathUtils.clamp(stable.distance,.65,1.65));this.invalidate();
  }
  setHeadMapping(mapping: HeadMapping) { if(!Number.isFinite(mapping.halfRange)||mapping.halfRange<.25)return;this.headMapping={...mapping};this.noteCamera(`Head range: ${mapping.halfRange.toFixed(2)} eyes`);this.invalidate(); }
  setProjectionMode(mode: ProjectionMode) { this.projectionMode=mode;this.hologramView=null;this.invalidate(); }
  setHologramStrength(strength: number) { this.hologramStrength=T.MathUtils.clamp(strength,.25,1.5);this.invalidate(); }
  readonly renderer: T.WebGLRenderer;
  readonly controls: OrbitControls;
  private readonly ornaments = new T.Group();
  private readonly assets = createStudioAssets();
  private readonly pieces = new T.Group();
  private readonly templates = this.assets.templates;
  private readonly observer: ResizeObserver;
  private readonly intersection: IntersectionObserver;
  private readonly key = new T.DirectionalLight(0xffe6c4, 3.2);
  private readonly ambient = new T.HemisphereLight(0xb8c9e1, 0x25201b, .9);
  private readonly rim = new T.DirectionalLight(0xb4c9f0, 2);
  private readonly fill = new T.DirectionalLight(0xe0e5ee, .4);
  private readonly softbox = new T.RectAreaLight(0xffeedb, 2.5, 5, 7);
  private readonly lightingRig = new T.Group();
  private readonly studioRotationInverse = new T.Quaternion().setFromRotationMatrix(
    new T.Matrix4().lookAt(new T.Vector3(10.5, 12.8, 15.5), new T.Vector3(), new T.Vector3(0, 1, 0)),
  ).invert();
  private props: BoardSurfaceProps | null = null;
  private motions: {
    object: T.Object3D;
    from: T.Vector3;
    to: T.Vector3;
    fade?: boolean;
  }[] = [];
  private animationStart = 0;
  private marksKey = '';
  private frame = 0;
  private disposed = false;
  private visible = true;
  private readonly reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  private readonly themeLoad = new ThemeLoad<SeasonalTheme>();
  private seasonal: SeasonalTheme | null = null;
  private themeStatus: ThemeStatus = 'classic';
  private idleFrameTime = 0;
  private idleTimer = 0;
  private setThemeStatus(status: ThemeStatus) { this.themeStatus = status; this.onThemeStatus(status); }
  retryTheme = () => {
    if (this.props?.studio?.theme !== 'classic' && this.themeStatus === 'error') this.loadTheme();
  };
  private loadTheme() {
    const selected = this.props?.studio?.theme;
    if (!selected || selected === 'classic') return;
    this.setThemeStatus('loading');
    void this.themeLoad.run(async signal => {
      if (selected === 'christmas') {
        const { createChristmasTheme } = await import('./christmas-theme');
        signal.throwIfAborted();
        return createChristmasTheme(signal);
      }
      const factory = selected === 'diwali'
        ? (await import('./diwali-theme')).createDiwaliTheme
        : (await import('./halloween-theme')).createHalloweenTheme;
      signal.throwIfAborted();
      return factory(signal);
    }, theme => {
      this.seasonal = theme;
      theme.attach(this.assets.board);
      this.scene.add(theme.group);
      this.setThemeStatus(selected);
      this.pieces.clear(); this.motions = [];
      if (this.props) { this.setPieces(this.props, null); this.setLighting(this.props.studio?.lighting ?? DEFAULT_LIGHTING); }
      this.invalidate();
    }, () => this.setThemeStatus('error'));
  }
  private motionPreferenceChanged = () => { this.seasonal?.clearEffects(); this.idleFrameTime = 0; this.invalidate(); };
  private visibilityChanged = () => { this.idleFrameTime = 0; if (document.hidden) { this.seasonal?.clearEffects(); window.clearTimeout(this.idleTimer); } else this.invalidate(); };
  constructor(private host: HTMLElement, private badge: HTMLElement, private failed: () => void, private onThemeStatus: (status: ThemeStatus) => void = () => {}) {
    this.renderer = new T.WebGLRenderer({ antialias: true, alpha: true, powerPreference: 'low-power' });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.5));
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = T.PCFShadowMap;
    this.renderer.toneMapping = T.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = .95;
    this.renderer.domElement.setAttribute('aria-hidden', 'true');
    this.scene.add(this.playerBezel.group);
    host.appendChild(this.renderer.domElement);
    this.renderer.domElement.addEventListener('webglcontextlost', this.contextLost);
    RectAreaLightUniformsLib.init();
    this.renderer.toneMappingExposure = 1.02;
    this.scene.background = new T.Color(0x141619);
    this.scene.fog = new T.Fog(0x141619, 27, 70);
    this.key.position.set(-5, 7, 3.5);
    this.key.castShadow = true;
    this.key.shadow.mapSize.set(2048, 2048);
    Object.assign(this.key.shadow.camera, {left: -7, right: 7, top: 7, bottom: -7, near: .1, far: 25});
    this.key.shadow.bias = -.00018;
    this.key.shadow.normalBias = .024;
    this.rim.position.set(3, 5, -6);
    this.fill.position.set(6, 3, 6);
    this.softbox.position.set(-4, 7, 2);
    this.softbox.lookAt(0, 0, 0);
    this.lightingRig.name = 'fixed-studio-lighting';
    this.lightingRig.add(this.key, this.key.target, this.rim, this.rim.target, this.fill, this.fill.target, this.softbox);
    this.scene.add(this.assets.board, this.pieces, this.ornaments, this.ambient, this.lightingRig);
    this.setLighting(DEFAULT_LIGHTING);
    this.controls = new OrbitControls(this.camera, this.renderer.domElement);
    this.controls.enablePan = false;
    this.controls.enableDamping = false;
    this.controls.autoRotateSpeed = .42;
    this.controls.minPolarAngle = 10 * Math.PI / 180;
    this.controls.maxPolarAngle = 75 * Math.PI / 180;
    this.controls.minDistance = 15;
    this.controls.maxDistance = 22;
    this.controls.target.set(0, 0, 0);
    this.controls.enabled = true;
    this.controls.addEventListener('change', this.cameraChanged);
    this.reset(false);
    this.observer = new ResizeObserver(this.resize);
    this.observer.observe(host);
    this.intersection = new IntersectionObserver(([entry]) => { this.visible = entry.isIntersecting; this.idleFrameTime = 0; if (!this.visible) { this.seasonal?.clearEffects(); window.clearTimeout(this.idleTimer); } if (this.visible)
      this.invalidate(); });
    this.intersection.observe(host);
    document.addEventListener('visibilitychange', this.visibilityChanged);
    this.reducedMotion.addEventListener('change', this.motionPreferenceChanged);
    this.resize();
  }
  private contextLost = (event: Event) => { event.preventDefault(); this.failed(); };
  private normalViewDistance: number | null = null;
  private preserveImmersiveZoom = false;
  getImmersiveCamera(): ImmersiveCameraView {
    return {
      direction: this.camera.position.clone().normalize().toArray() as [number, number, number],
      zoomRatio: this.camera.position.length() / this.controls.minDistance,
      fov: this.camera.fov,
      normalViewDistance: this.normalViewDistance,
    };
  }
  restoreImmersiveCamera(view: ImmersiveCameraView) {
    if (!this.props?.immersive) return;
    this.preserveImmersiveZoom = true;
    this.normalViewDistance = view.normalViewDistance;
    this.camera.fov = view.fov;
    this.camera.updateProjectionMatrix();
    this.camera.position.fromArray(view.direction).normalize();
    this.camera.lookAt(0, 0, 0);
    this.cameraChanged();
    this.camera.position.setLength(this.controls.minDistance * view.zoomRatio);
    this.camera.updateMatrixWorld();
    this.invalidate();
  }
  private defaultRadius = 21.5;
  private restoringNormalView = false;
  private studioRadius() { return Math.max(18.7,21.5/this.camera.aspect)*Math.tan(T.MathUtils.degToRad(36/2))/Math.tan(T.MathUtils.degToRad(this.camera.fov/2)); }
  private resize = () => {
    const { width, height } = this.host.getBoundingClientRect();
    if (!width || !height)
      return;
    const oldRadius=this.defaultRadius;
    const immersiveZoom = this.preserveImmersiveZoom ? this.camera.position.length() / this.controls.minDistance : 1.15;
    this.camera.aspect = width / height;
    this.defaultRadius=this.studioRadius();
    if(!this.props?.immersive && !this.restoringNormalView)this.camera.position.multiplyScalar(this.defaultRadius/oldRadius);
    this.restoringNormalView=false;
    this.camera.updateProjectionMatrix();
    this.cameraChanged();
    if (this.props?.immersive) {
      // New immersive entries fit with one zoom-out step; game switches keep their zoom ratio.
      this.camera.position.setLength(this.controls.minDistance * immersiveZoom);
      this.camera.updateMatrixWorld();
    }
    this.renderer.setSize(width, height);
    this.invalidate();
  };
  private cameraChanged = () => {
    this.hologramView = null;
    // Fit the complete playing surface and upright pieces at every permitted orbit,
    // rather than using a zoom bound that only works head-on.
    const inverse = this.camera.quaternion.clone().invert();
    const tangent = Math.tan(T.MathUtils.degToRad(this.camera.fov / 2)) * .94;
    let minimum = this.props?.immersive ? 1 : 14;
    for (const [extent, depth, height] of [[4.43, this.props?.playerBezel ? 4.84 : 4.43, 0], [3.85, 3.85, 2.2]]) {
      for (const x of [-extent, extent])
        for (const z of [-depth, depth]) {
          const v = new T.Vector3(x, height, z).applyQuaternion(inverse);
          minimum = Math.max(minimum, Math.abs(v.x) / (tangent * this.camera.aspect) + v.z, Math.abs(v.y) / tangent + v.z);
        }
    }
    this.controls.minDistance = minimum;
    this.controls.maxDistance = Math.max(24, minimum + 4, minimum * 1.15);
    if (this.camera.position.length() < minimum)
      this.camera.position.setLength(minimum);
    this.camera.updateMatrixWorld();
    this.invalidate();
  };
  reset(flipped: boolean) {
    this.preserveImmersiveZoom = false;
    this.controls.minDistance = 0;
    this.camera.fov = 36;
    this.camera.updateProjectionMatrix();
    this.camera.position.set(0, 1, Math.sqrt(3)).normalize().multiplyScalar(this.studioRadius());
    if (flipped) { this.camera.position.x *= -1; this.camera.position.z *= -1; }
    this.camera.lookAt(0, 0, 0);
    this.controls.update();
    this.cameraChanged();
  }
  squareAt(x: number, y: number, surfaceOnly = false): string | null {
    const rect = this.host.getBoundingClientRect();
    if (x < rect.left || y < rect.top || x >= rect.right || y >= rect.bottom)
      return null;
    const point = boardPoint(x, y, rect, this.interactionCamera);
    const planeSquare = point ? worldSquare(point.x, point.z) : null;
    if (surfaceOnly) return planeSquare;
    // At shallow angles a foreground piece can overlap a legal destination.
    // Destination markers remain clickable through that silhouette.
    if (planeSquare && this.props?.selected && this.props.destinations.includes(planeSquare)) {
      return planeSquare;
    }
    this.scene.updateMatrixWorld(true);
    // Pick the visible piece before the board plane, including its raised head.
    const ray = new T.Raycaster();
    ray.setFromCamera(new T.Vector2((x - rect.left) / rect.width * 2 - 1, 1 - (y - rect.top) / rect.height * 2), this.interactionCamera);
    const hit = this.props?.drag ? undefined : ray.intersectObjects(this.pieces.children, true).find(hit => !hit.object.userData.contact);
    if (hit) {
      let object: T.Object3D = hit.object;
      while (object.parent && object.parent !== this.pieces)
        object = object.parent;
      if (object.userData.square && !object.userData.departing)
        return object.userData.square;
    }
    return planeSquare;
  }
  update(next: BoardSurfaceProps) {
    const prev = this.props;
    this.props = next;
    if ((next.studio?.theme ?? 'classic') !== (prev?.studio?.theme ?? 'classic')) {
      this.themeLoad.cancel();
      this.seasonal?.dispose(); this.seasonal = null;
      window.clearTimeout(this.idleTimer); this.idleFrameTime = 0;
      this.pieces.clear(); this.motions = [];
      this.setPieces(next, null);
      this.setLighting(next.studio?.lighting ?? DEFAULT_LIGHTING);
      if (next.studio?.theme && next.studio.theme !== 'classic') this.loadTheme();
      else this.setThemeStatus('classic');
    }
    this.playerBezel.group.visible = !!next.playerBezel;
    if (next.immersive && !prev?.immersive) {
      this.normalViewDistance = this.camera.position.length();
    } else if (!next.immersive && prev?.immersive && this.normalViewDistance !== null) {
      this.camera.position.setLength(this.normalViewDistance);
      this.normalViewDistance = null;
      this.preserveImmersiveZoom = false;
      this.restoringNormalView=true;
    }

    if (!prev || prev.resetKey !== next.resetKey)
      this.reset(next.flipped);
    else if (prev.flipped !== next.flipped) {
      this.camera.position.x *= -1;
      this.camera.position.z *= -1;
      this.camera.lookAt(0, 0, 0);
      this.controls.update();
    }
    // On exit, the dialog closes after this update. Let ResizeObserver apply
    // the normal viewport bounds instead of clamping to the old full-screen size.
    if (next.immersive && !prev?.immersive) this.resize();
    if (!prev || prev.fen !== next.fen || prev.cutKey !== next.cutKey || prev.ending !== next.ending)
      this.setPieces(next, prev);
    this.assets.labels.visible = next.coordinates;
    const studio = next.studio;
    if (studio && studio.lighting !== prev?.studio?.lighting) this.setLighting(studio.lighting);
    if (studio && studio.view !== prev?.studio?.view) this.setView(studio.view.preset, next.flipped);
    if (studio && studio.fov !== prev?.studio?.fov) {
      const scale = Math.tan(T.MathUtils.degToRad(this.camera.fov / 2)) / Math.tan(T.MathUtils.degToRad(studio.fov / 2));
      this.camera.fov = studio.fov; this.camera.updateProjectionMatrix();
      this.camera.position.multiplyScalar(scale); this.cameraChanged();
    }
    if (studio && studio.zoom !== prev?.studio?.zoom && prev) {
      this.zoomBy(studio.zoom.factor);
    }
    const marksKey = JSON.stringify([next.lastMove, next.checkSquare, next.selected, next.refusedSquare, next.destinations, next.keyboardSquare, next.ending, next.shapes, next.highlights, next.draft]);
    if (marksKey !== this.marksKey) {
      this.drawMarks(next);
      this.marksKey = marksKey;
    }
    // Dragging raises the piece gently above the plane. The square picker
    // ignores its old location on release by using the plane while carrying.
    for (const item of this.pieces.children) {
      if (item.userData.departing)
        continue;
      if (next.drag && next.drag.from === item.userData.square) {
        const point = boardPoint(next.drag.x, next.drag.y, this.host.getBoundingClientRect(), this.interactionCamera);
        if (point) {
          item.position.copy(point);
          item.position.y = .24;
        }
      }
      else if (prev?.drag?.from === item.userData.square || prev?.drop?.from === item.userData.square) {
        const at = squareWorld(item.userData.square);
        if (at)
          item.position.copy(at);
      }
      if (next.drop && next.drop.from === item.userData.square) {
        const at = squareWorld(next.drop.to);
        if (at)
          item.position.copy(at);
      }
    }
    this.invalidate();
  }
  private setPieces(next: BoardSurfaceProps, prev: BoardSurfaceProps | null) {
    this.seasonal?.clearEffects();
    // Finish interrupted slides before deriving the next position.
    for (const motion of this.motions)
      motion.object.position.copy(motion.to);
    this.motions = [];
    const old = this.pieces.children.filter(item => !item.userData.departing);
    this.pieces.clear();
    const incoming = readPieces(next.fen);
    const stable = new Map<string, T.Object3D>();
    for (const piece of incoming) {
      const item = old.find(o => o.userData.square === piece.key && o.userData.identity === `${piece.color}-${piece.role}`);
      if (item) {
        stable.set(piece.key, item);
        old.splice(old.indexOf(item), 1);
      }
    }
    const animate = !!prev && prev.cutKey === next.cutKey && !this.reducedMotion.matches && next.animMs > 0;
    const capture = animate && this.seasonal && prev ? this.seasonal.captureFor(prev.fen, next.fen, next.lastMove) : null;
    for (const piece of incoming) {
      const identity = `${piece.color}-${piece.role}`;
      let item = stable.get(piece.key);
      if (!item && animate) {
        const target = squareWorld(piece.key)!;
        const candidates = old.filter(o => o.userData.identity === identity).sort((a, b) => a.position.distanceToSquared(target) - b.position.distanceToSquared(target));
        item = candidates[0];
        if (item)
          old.splice(old.indexOf(item), 1);
      }
      item ??= this.seasonal
        ? this.seasonal.create(piece.color, piece.role, ((piece.key.charCodeAt(0) * 7 + Number(piece.key[1]) * 13) % 31) / 31)
        : this.templates.get(identity)!.clone(true);
      // Promotion replaces the model, but the new character starts at the pawn.
      if (animate && capture?.to === piece.key && !item.userData.square && piece.role !== 'pawn') {
        const pawn = old.find(object => object.userData.square === capture.from && object.userData.identity === `${piece.color}-pawn`);
        if (pawn) {
          item.position.copy(pawn.position); item.userData.square = capture.from;
          old.splice(old.indexOf(pawn), 1);
        }
      }
      const from = item.position.clone();
      const to = squareWorld(piece.key)!;
      const moved = item.userData.square && item.userData.square !== piece.key;
      const wasDropped = prev?.drop?.from === item.userData.square;
      item.userData = { square: piece.key, identity };
      item.position.copy(to);
      // Keep original knight orientation, but reset a previously toppled king.
      if (piece.role === 'king') {
        item.rotation.set(0, 0, 0);
        if (next.ending?.kind === 'win' && next.ending.loser.file === piece.key.charCodeAt(0) - 97 && next.ending.loser.rank === 8 - Number(piece.key[1])) {
          item.rotation.z = -Math.PI / 2;
          item.scale.setScalar(.65);
          item.position.x -= .3;
          item.position.y = .2;
        }
        else
          item.scale.setScalar(1);
      }
      item.traverse(o => { if (o.userData.contact) o.visible = next.studio?.lighting.shadows ?? true; });
      this.pieces.add(item);
      if (animate && moved && !wasDropped) {
        item.position.copy(from);
        this.motions.push({ object: item, from, to: item.position.clone().copy(to) });
      }
      if (animate && moved) this.seasonal?.move(item, next.animMs);
    }
    if (animate)
      for (const item of old) {
        if (this.seasonal && capture?.victim !== item.userData.square) continue;
        item.userData.departing = true;
        item.traverse(o => { if (o.userData.contact) o.visible = next.studio?.lighting.shadows ?? true; });
      this.pieces.add(item);
        if (capture && capture.victim === item.userData.square) this.seasonal?.capture(item, performance.now(), capture, next.animMs);
        else this.motions.push({ object: item, from: item.position.clone(), to: item.position.clone().setY(-.5), fade: true });
      }
    this.seasonal?.retain(new Set(this.pieces.children));
    this.animationStart = performance.now();
  }
  private setView(preset: CameraPreset, flipped: boolean) {
    this.preserveImmersiveZoom = false;
    const direction = preset === 'studio'
      ? new T.Vector3(flipped ? -10.5 : 10.5, 12.8, flipped ? -15.5 : 15.5)
      : preset === 'overhead'
        ? new T.Vector3(0, 30, .01)
        : new T.Vector3(0, 1, preset === 'white' ? Math.sqrt(3) : -Math.sqrt(3));
    this.camera.position.copy(direction.normalize().multiplyScalar(this.studioRadius()));
    this.camera.lookAt(0, 0, 0);
    this.cameraChanged();
    if (this.props?.immersive) this.resize();
  }
  private setLighting(settings: LightingSettings) {
    const profiles = {
      studio: {key:3.2,fill:.4,ambient:.9,rim:2,softbox:2.5,height:7,color:0xffe6c4},
      dramatic: {key:4.5,fill:.12,ambient:.32,rim:1.8,softbox:1,height:6,color:0xd6e9ff},
      soft: {key:2.4,fill:1.15,ambient:1.35,rim:1.4,softbox:3.5,height:9,color:0xffeedb},
    };
    const p = profiles[settings.preset], b = settings.brightness;
    this.windowRoom.setBrightness(b);
    const angle = T.MathUtils.degToRad(settings.direction);
    this.key.position.set(Math.cos(angle)*Math.hypot(5,3.5),p.height,Math.sin(angle)*Math.hypot(5,3.5));
    this.key.color.setHex(this.seasonal?.lighting.key ?? p.color); this.key.intensity=p.key*b;
    this.rim.color.setHex(this.seasonal?.lighting.rim ?? 0xb4c9f0);
    this.fill.intensity=p.fill*b; this.rim.intensity=p.rim*b; this.ambient.intensity=p.ambient*b; this.softbox.intensity=p.softbox*b;
    this.key.shadow.radius=1+settings.softness*.1;
    this.renderer.shadowMap.enabled=settings.shadows;
    this.key.castShadow=settings.shadows;
    this.assets.boardContact.visible=settings.shadows;
    this.scene.traverse(o => { if (o.userData.contact) o.visible=settings.shadows; });
    this.invalidate();
  }
  private drawMarks(p: BoardSurfaceProps) {
    disposeTree(this.ornaments);
    this.ornaments.clear();
    const mark = (square: string, color: string, kind: 'square' | 'ring' | 'dot' = 'square', alpha = .48) => {
      const at = squareWorld(square);
      if (!at)
        return;
      const geometry = kind === 'square' ? new T.PlaneGeometry(.98, .98) : kind === 'ring' ? new T.RingGeometry(.37, .43, 40) : new T.CircleGeometry(.11, 24);
      const mesh = new T.Mesh(geometry, new T.MeshBasicMaterial({ color, transparent: true, opacity: alpha, depthWrite: false }));
      mesh.rotation.x = -Math.PI / 2;
      mesh.position.copy(at).setY(.02);
      this.ornaments.add(mesh);
    };
    for (const highlight of p.highlights ?? [])
      mark(highlight.square, highlight.color, 'square', highlight.alpha);
    for (const sq of uciToKeys(p.lastMove) ?? [])
      mark(sq, '#d2c784', 'square', .43);
    if (p.checkSquare)
      mark(p.checkSquare, '#f05054', 'square', .65);
    if (p.selected)
      mark(p.selected, '#53c8f3', 'square', .55);
    if (p.refusedSquare) mark(p.refusedSquare, '#db7468', 'square', .65);
    for (const sq of p.destinations)
      mark(sq, '#0fb4e5', readPieces(p.fen).some(piece => piece.key === sq) ? 'ring' : 'dot', .85);
    if (p.keyboardSquare)
      mark(p.keyboardSquare, '#fff4a5', 'ring', 1);
    if (p.ending?.kind === 'draw')
      for (const king of p.ending.kings)
        mark(`${'abcdefgh'[king.file]}${8 - king.rank}`, '#78dcc3', 'ring', .9);
    if (p.ending?.kind === 'win')
      mark(`${'abcdefgh'[p.ending.loser.file]}${8 - p.ending.loser.rank}`, '#ef626b', 'square', .5);
    const arrows = [...p.shapes, ...(p.draft ? [{ ...p.draft, alpha: .65, scale: 1 }] : [])];
    for (const arrow of arrows) {
      const a = squareWorld(arrow.from), b = squareWorld(arrow.to);
      if (!a || !b)
        continue;
      if (arrow.from === arrow.to) {
        mark(arrow.from, arrow.color, 'ring', arrow.alpha);
        continue;
      }
      const length = a.distanceTo(b);
      const w = .12 * arrow.scale;
      const head = .4 * arrow.scale;
      const shape = new T.Shape();
      shape.moveTo(-w, .25);
      shape.lineTo(w, .25);
      shape.lineTo(w, length - head);
      shape.lineTo(head, length - head);
      shape.lineTo(0, length);
      shape.lineTo(-head, length - head);
      shape.lineTo(-w, length - head);
      shape.closePath();
      const mesh = new T.Mesh(new T.ShapeGeometry(shape), new T.MeshBasicMaterial({ color: arrow.color, transparent: true, opacity: arrow.alpha, depthWrite: false, side: T.DoubleSide }));
      mesh.rotation.x = -Math.PI / 2;
      mesh.rotation.z = Math.atan2(b.x - a.x, -(b.z - a.z)) * -1;
      mesh.position.copy(a).setY(.035);
      mesh.renderOrder = 2;
      this.ornaments.add(mesh);
    }
  }
  invalidate = () => {
    if (this.disposed || this.frame || document.hidden || !this.visible)
      return;
    window.clearTimeout(this.idleTimer);
    this.frame = requestAnimationFrame(this.render);
  };
  private render = (now: number) => {
    this.frame = 0;
    if (this.disposed || document.hidden || !this.visible)
      return;
    const idleDelta = this.idleFrameTime ? Math.min(.05, (now - this.idleFrameTime) / 1000) : 0;
    this.seasonal?.update(now, idleDelta, this.reducedMotion.matches);
    this.idleFrameTime = now;
    const t = this.reducedMotion.matches ? 1 : Math.min(1, (now - this.animationStart) / Math.max(1, this.props?.animMs ?? 250));
    const eased = t * t * (3 - 2 * t);
    for (const motion of this.motions) {
      motion.object.position.lerpVectors(motion.from, motion.to, eased);
      if (motion.fade)
        motion.object.scale.setScalar(1 - eased);
    }
    if (t === 1) {
      for (const m of this.motions)
        if (m.fade)
          this.pieces.remove(m.object);
      this.motions = [];
      this.seasonal?.retain(new Set(this.pieces.children));
    }
    this.controls.autoRotate=!!this.props?.studio?.autoRotate && !this.hologramEnabled && !this.reducedMotion.matches;
    if(this.controls.autoRotate && this.controls.enabled){this.controls.update(this.lastRender?Math.min((now-this.lastRender)/1000,.05):1/60);this.invalidate();}
    try {
      // Match Chess Studio: the board turns under screen-fixed studio lights.
      // Head-tracking offsets belong only to renderCamera and never move the rig.
      this.lightingRig.quaternion.copy(this.camera.quaternion).multiply(this.studioRotationInverse);
      this.playerBezel.updateView(this.camera.position, this.controls.target);
      this.renderCamera.copy(this.camera);
      if (!this.hologramView) {
        const depth = this.props?.playerBezel ? 4.84 : 4.43;
        this.hologramView=captureWindowView(this.camera,new T.Vector3(),
          new T.Box3(new T.Vector3(-4.43,-.58,-depth),new T.Vector3(4.43,0,depth)),
          {width:this.host.clientWidth,height:this.host.clientHeight},
          new T.Box3(new T.Vector3(-4.43,-.58,-depth),new T.Vector3(4.43,2.143,depth)));
        this.windowRoom.update(this.hologramView,this.screenSettings);
        const map=this.projectionMode!=='window'?null:this.screenSettings.background==='lines'?this.windowRoom.floorTexture:this.screenSettings.background==='cabinet'?this.windowRoom.cabinetFloorTexture:null;
        const material=this.assets.floor.material as T.MeshStandardMaterial;
        if(material.map!==map){material.map=map;material.color.setHex(map?0xffffff:0x0d0f13);material.roughness=map===this.windowRoom.cabinetFloorTexture ? .65 : .91;material.needsUpdate=true;}
      }
      if (this.hologramEnabled) {
        const delta=this.lastRender?Math.min(50,Math.max(1,now-this.lastRender)):1000/60;
        this.head.lerp(this.desiredHead,this.hologramTuning.smoothingMs===0?1:1-Math.exp(-delta/this.hologramTuning.smoothingMs));
        if(this.head.distanceToSquared(this.desiredHead)>.0000001)this.invalidate();else this.head.copy(this.desiredHead);
      }
      this.windowRoom.group.visible=this.projectionMode==='window';
      const pose=this.hologramEnabled?{x:this.head.x,y:this.head.y,distance:this.head.z}:{x:0,y:0,distance:1};
      if(this.projectionMode==='window')this.windowResponse=applyScreenWindow(this.renderCamera,this.hologramView,pose,this.hologramStrength,this.effectiveMapping(),this.screenSettings);
      else if(this.hologramEnabled)this.windowResponse=applyWindowView(this.renderCamera,this.hologramView,pose,this.hologramStrength,this.effectiveMapping(),this.hologramTuning);
      this.renderFrames++;
      this.lastRender=now;
      this.renderCamera.updateMatrixWorld();
      this.seasonal?.faceCamera(this.renderCamera);
      this.renderer.render(this.scene, this.renderCamera);
    }
    catch {
      this.failed();
      return;
    }
    const square = this.props?.badgeSquare ?? this.props?.lastMove?.slice(2, 4);
    const at = square ? squareWorld(square) : null;
    if (at) {
      at.y = 1.5;
      at.project(this.interactionCamera);
      this.badge.style.left = `${(at.x + 1) * 50}%`;
      this.badge.style.top = `${(1 - at.y) * 50}%`;
    }
    if (this.motions.length)
      this.invalidate();
    if (this.seasonal && !this.reducedMotion.matches && !this.frame) {
      window.clearTimeout(this.idleTimer);
      this.idleTimer = window.setTimeout(this.invalidate, Math.max(0, 1000 / 30 - (performance.now() - now)));
    }
  };
  dispose() {
    this.disposed = true;
    this.themeLoad.cancel();
    window.clearTimeout(this.idleTimer);
    this.seasonal?.dispose(); this.seasonal = null;
    cancelAnimationFrame(this.frame);
    this.observer.disconnect();
    this.intersection.disconnect();
    this.controls.dispose();
    document.removeEventListener('visibilitychange', this.visibilityChanged);
    this.reducedMotion.removeEventListener('change', this.motionPreferenceChanged);
    this.renderer.domElement.removeEventListener('webglcontextlost', this.contextLost);
    for (const template of this.templates.values())
      this.scene.add(template);
    this.playerBezel.dispose();
    this.windowRoom.dispose();
    disposeTree(this.scene);
    this.scene.traverse(o => { if (o instanceof T.DirectionalLight)
      o.shadow.dispose(); });
    this.assets.dispose();
    this.renderer.dispose();
    this.renderer.domElement.remove();
  }
}
