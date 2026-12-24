import type { BezelText, BoardSurfaceProps } from './board-surface';
import { createFaceTracking } from './face-tracking';
import { cameraHeadMapping, type HeadMapping } from './hologram-pose';
import { DEFAULT_HOLOGRAM_TUNING } from './hologram-settings';
import { DEFAULT_SCREEN_WINDOW } from './screen-window-settings';
import { ThreeBoardScene } from './three-scene';

type State = BoardSurfaceProps & {
  revision: number;
  movable: string[];
  active: boolean;
  players?: Record<'white' | 'black', BezelText>;
  badge?: string;
  canAnnotate: boolean;
  hasPremove: boolean;
  diagnostics: boolean;
  projection: 'gallery' | 'window';
  tuning: typeof DEFAULT_HOLOGRAM_TUNING;
  screen: typeof DEFAULT_SCREEN_WINDOW;
  strength: number;
};

const host = document.querySelector<HTMLElement>('#board')!;
const badge = document.querySelector<HTMLElement>('#badge')!;
const preview = document.querySelector<HTMLVideoElement>('#preview')!;
const parentOrigin = location.origin;
const motion = matchMedia('(prefers-reduced-motion: reduce)');

function emit(type: string, fields: Record<string, unknown> = {}) {
  const message = JSON.stringify({ type, ...fields });
  if (parent !== window) parent.postMessage(message, parentOrigin);
  else {
    const channel = (window as Window & {
      Board3D?: { postMessage(value: string): void };
    }).Board3D;
    channel?.postMessage(message);
  }
}

let state: State | null = null;
let scene: ThreeBoardScene;
let tracking: ReturnType<typeof createFaceTracking> | null = null;
let telemetry = 0;
const edgeMappings = new Map<State['projection'], HeadMapping>();

function matchEdge(side: 'left' | 'right') {
  const diagnostics = tracking?.getDiagnostics();
  const x = diagnostics?.rawPose?.x;
  if (!state || !diagnostics || x == null || performance.now() - diagnostics.receivedAt > 250 ||
      (side === 'left' ? x > -.25 : x < .25)) return;
  const mapping = { halfRange: Math.abs(x), source: 'edge' } as const;
  edgeMappings.set(state.projection, mapping);
  scene.setHeadMapping(mapping);
  emit('edgeMatched');
}

let pointer: { id: number; from: string; x: number; y: number; revision: number; annotation: boolean; moved: boolean } | null = null;
// When the browser last ended a mouse capture with the button already up.
let earlyRelease = -Infinity;
const touchPoints = new Map<number, [number, number]>();
let pinchDistance: number | null = null;

function touchDistance() {
  const [first, second] = touchPoints.values();
  return first && second ? Math.max(1, Math.hypot(first[0] - second[0], first[1] - second[1])) : null;
}

function stopPinch() {
  if (pinchDistance === null) return;
  pinchDistance = null;
  for (const id of touchPoints.keys()) {
    if (host.hasPointerCapture(id)) host.releasePointerCapture(id);
  }
  touchPoints.clear();
  scene.setOrbitEnabled(true);
}

function release() {
  if (!pointer) return;
  const id = pointer.id;
  pointer = null;
  if (host.hasPointerCapture(id)) host.releasePointerCapture(id);
  scene.setOrbitEnabled(true);
  paint();
}

function finish(event: PointerEvent) {
  if (!pointer || event.pointerId !== pointer.id) return;
  const { from, revision, annotation, moved } = pointer;
  const to = scene.squareAt(event.clientX, event.clientY, annotation || moved);
  release();
  if (annotation) {
    if (to) emit('annotation', { from, to, revision, shift: event.shiftKey, control: event.ctrlKey, alt: event.altKey, meta: event.metaKey });
  } else {
    emit('square', { from, to, revision, drag: moved });
  }
}

function paint(x?: number, y?: number) {
  if (!state) return;
  const carried = pointer?.moved && !pointer.annotation && x != null && y != null
    ? { from: pointer.from, x, y }
    : null;
  const draft = pointer?.annotation && x != null && y != null
    ? { from: pointer.from, to: scene.squareAt(x, y, true) ?? pointer.from, color: '#39a982' }
    : null;
  scene.update({ ...state, drag: carried, draft });
}

function stopCamera() {
  tracking?.stop();
}

function startCamera() {
  if (tracking) return;
  if (!state?.active || document.hidden || motion.matches) {
    emit('camera', { message: motion.matches
      ? 'Turn off reduced motion to enable Depth View.'
      : 'Return to the board to enable Depth View.' });
    emit('cameraStopped');
    return;
  }
  tracking = createFaceTracking({
    onState: status => emit('camera', status),
    onReady: () => {
      scene.setHologram(true);
      telemetry = window.setInterval(() => {
        if (!tracking) return;
        const { fps, inferenceMs, latencyMs, missingFrames, calibrationSamples, rawPose, receivedAt, reference } = tracking.getDiagnostics();
        const mapping = state && reference
          ? edgeMappings.get(state.projection) ?? cameraHeadMapping(reference)
          : null;
        const x = performance.now() - receivedAt < 250 ? rawPose?.x ?? 0 : 0;
        emit('diagnostics', {
          edge: x <= -.25 ? 'left' : x >= .25 ? 'right' : null,
          headRange: mapping?.halfRange,
          calibrationSource: mapping?.source,
          ...(state?.diagnostics ? {
            fps, inferenceMs, latencyMs, missingFrames, calibrationSamples,
            view: scene.getHologramDiagnostics(),
          } : {}),
        });
      }, 300);
    },
    onCalibration: reference => {
      edgeMappings.clear();
      scene.setHeadMapping(cameraHeadMapping(reference));
    },
    onPose: pose => scene.setHeadPose(pose),
    onStream: stream => {
      preview.srcObject = stream;
      preview.hidden = !stream || !state?.diagnostics;
    },
    onStop: () => {
      clearInterval(telemetry);
      tracking = null;
      scene.setHologram(false);
      emit('cameraStopped');
    },
  });
  void tracking.start();
}

function receive(message: unknown) {
  if (typeof message !== 'string') return;
  let command;
  try { command = JSON.parse(message); } catch { return; }
  if (command?.type === 'state') {
    const next = command.value as State;
    if (!next || typeof next.fen !== 'string' || !Array.isArray(next.movable)) return;
    if (next.revision !== state?.revision || !next.active) {
      release();
      stopPinch();
      touchPoints.clear();
    }
    // The renderer compares these objects by identity to detect view commands.
    if (state) {
      if (JSON.stringify(next.ending) === JSON.stringify(state.ending)) next.ending = state.ending;
      if (next.studio.view.key === state.studio.view.key) next.studio.view = state.studio.view;
      if (next.studio.zoom.key === state.studio.zoom.key) next.studio.zoom = state.studio.zoom;
      if (JSON.stringify(next.studio.lighting) === JSON.stringify(state.studio.lighting)) {
        next.studio.lighting = state.studio.lighting;
      }
    }
    if (next.projection !== state?.projection) {
      scene.setProjectionMode(next.projection);
      const reference = tracking?.getDiagnostics().reference;
      if (reference) scene.setHeadMapping(edgeMappings.get(next.projection) ?? cameraHeadMapping(reference));
    }
    if (next.strength !== state?.strength) scene.setHologramStrength(next.strength);
    if (JSON.stringify(next.tuning) !== JSON.stringify(state?.tuning)) scene.setHologramTuning(next.tuning);
    if (JSON.stringify(next.screen) !== JSON.stringify(state?.screen)) scene.setScreenWindow(next.screen);
    if (next.players) {
      scene.setBezelPlayer('white', next.players.white);
      scene.setBezelPlayer('black', next.players.black);
    }
    next.playerBezel = Boolean(next.players);
    state = next;
    badge.textContent = next.badge ?? '';
    preview.hidden = !next.diagnostics || !preview.srcObject;
    if (!next.active) stopCamera();
    paint(pointer?.x, pointer?.y);
  } else if (command?.type === 'startCamera') startCamera();
  else if (command?.type === 'stopCamera') stopCamera();
  else if (command?.type === 'recenter') tracking?.recalibrate();
  else if (command?.type === 'resetHeadMapping' && state) {
    edgeMappings.delete(state.projection);
    const reference = tracking?.getDiagnostics().reference;
    if (reference) scene.setHeadMapping(cameraHeadMapping(reference));
  }
  else if (command?.type === 'retryTheme') scene.retryTheme();
  else if (command?.type === 'matchLeft') matchEdge('left');
  else if (command?.type === 'matchRight') matchEdge('right');
}

function attach() {
  scene = new ThreeBoardScene(host, badge, () => emit('error'), status => emit('theme', { status }));
  host.addEventListener('contextmenu', event => event.preventDefault());
  host.addEventListener('pointerdown', event => {
    if (!state?.active) return;
    if (event.pointerType === 'touch') {
      touchPoints.set(event.pointerId, [event.clientX, event.clientY]);
      // OrbitControls handles pinching on empty board space. If the first
      // touch was on a piece, take over so the pinch cannot submit a move.
      if (pointer && pointer.id !== event.pointerId) {
        release();
        pinchDistance = touchDistance();
        if (pinchDistance !== null) {
          for (const id of touchPoints.keys()) host.setPointerCapture(id);
          scene.setOrbitEnabled(false);
          event.stopPropagation();
        }
        return;
      }
      if (pinchDistance !== null) return;
    }
    if (pointer || (event.button !== 0 && event.button !== 2)) return;
    if (event.button === 0 && !event.altKey) emit('primaryDown', { revision: state.revision });
    if (event.button === 0 && event.altKey) return;
    const annotation = event.button === 2;
    if (annotation && !state.canAnnotate) return;
    const square = scene.squareAt(event.clientX, event.clientY, annotation);
    if (!square && !annotation) return;
    const movable = square && state.movable.includes(square);
    if (!annotation && !movable && !state.selected && !state.hasPremove) return;
    if (!square) return;
    event.stopPropagation();
    scene.setOrbitEnabled(false);
    host.setPointerCapture(event.pointerId);
    pointer = { id: event.pointerId, from: square, x: event.clientX, y: event.clientY, revision: state.revision, annotation, moved: false };
  }, true);
  host.addEventListener('pointermove', event => {
    if (touchPoints.has(event.pointerId)) {
      touchPoints.set(event.pointerId, [event.clientX, event.clientY]);
      const nextDistance = touchDistance();
      if (pinchDistance !== null && nextDistance !== null) {
        scene.zoomBy(pinchDistance / nextDistance);
        pinchDistance = nextDistance;
        event.stopPropagation();
        return;
      }
    }
    if (!pointer || event.pointerId !== pointer.id) return;
    // Chrome on macOS reports the released button in a move of its own, just
    // before pointerup (flutter/flutter#198698). That move is the release. One
    // that comes later was released out of sight, so it must not play a move.
    if (event.pointerType === 'mouse' && event.buttons === 0) {
      if (event.timeStamp - earlyRelease < 100) finish(event);
      else release();
      return;
    }
    if (Math.hypot(event.movementX, event.movementY) > 2 ||
        Math.hypot(event.clientX - pointer.x, event.clientY - pointer.y) > 4) pointer.moved = true;
    if (pointer.moved) {
      pointer.x = event.clientX;
      pointer.y = event.clientY;
      paint(pointer.x, pointer.y);
    }
  });
  host.addEventListener('pointerup', event => {
    touchPoints.delete(event.pointerId);
    if (pinchDistance !== null) {
      if (touchPoints.size < 2) stopPinch();
      return;
    }
    finish(event);
  });
  host.addEventListener('lostpointercapture', event => {
    // The mouse button is already up: the event behind this one ends the press.
    if (event.pointerType === 'mouse' && event.buttons === 0) earlyRelease = event.timeStamp;
    else release();
  });
  host.addEventListener('pointercancel', event => {
    touchPoints.delete(event.pointerId);
    if (pinchDistance !== null) stopPinch();
    release();
  });
  window.addEventListener('keydown', event => {
    if (!['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', 'Space', 'KeyF', 'Escape'].includes(event.code) &&
        !(event.code === 'KeyF' && event.shiftKey && (event.metaKey || event.ctrlKey))) return;
    event.preventDefault();
    emit('key', { code: event.code, shift: event.shiftKey, control: event.ctrlKey, alt: event.altKey, meta: event.metaKey });
  });
  new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) stopCamera();
  }).observe(host);
  window.addEventListener('pagehide', () => { stopCamera(); scene.dispose(); }, { once: true });
  motion.addEventListener('change', () => { if (motion.matches) stopCamera(); });
  // The native view and browser iframe both receive only local commands.
  Object.defineProperty(window, 'receiveBoard3D', { value: receive });
  window.addEventListener('message', event => {
    if (event.source === parent && parent !== window && event.origin === parentOrigin) receive(event.data);
  });
  emit('ready');
}

try { attach(); } catch { emit('error'); }
