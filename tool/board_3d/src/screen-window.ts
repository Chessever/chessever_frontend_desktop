import { MathUtils, PerspectiveCamera, Vector3 } from "three";
import type { HeadMapping, HeadPose, WindowResponse, WindowView } from "./hologram-math";
import { DEFAULT_SCREEN_WINDOW, normalizeScreenWindow } from "./screen-window-settings";

export {
  DEFAULT_SCREEN_WINDOW, normalizeScreenWindow,
  type ProjectionMode, type RoomBackground, type ScreenWindowSettings,
} from "./screen-window-settings";

export function screenWindowGeometry(view: WindowView, settings = DEFAULT_SCREEN_WINDOW) {
  const depths = view.motionPoints.map(point => -point.z);
  const nearest = Math.min(...depths);
  // The near plane is the glass, in front of the whole content envelope. Its
  // dimensions follow the canvas aspect ratio, never a hardcoded monitor size.
  const planeDistance = Math.max(.05, nearest - Math.max(.1, view.distance * normalizeScreenWindow(settings).recess / 100));
  const ratio = planeDistance / view.distance;
  return {
    planeDistance, halfWidth: view.halfWidth * ratio, halfHeight: view.halfHeight * ratio,
    nearest, backDistance: Math.max(...depths) + view.distance * .12,
  };
}

export function applyScreenWindow(camera: PerspectiveCamera, view: WindowView, pose: HeadPose, strength: number, mapping: HeadMapping, settings = DEFAULT_SCREEN_WINDOW): WindowResponse {
  const glass = screenWindowGeometry(view, settings);
  const response = MathUtils.clamp(Number.isFinite(strength) ? strength : 1, .25, 1.5);
  const halfRange = Number.isFinite(mapping.halfRange) ? Math.max(.25, mapping.halfRange) : 1;
  const gain = glass.halfWidth / halfRange;
  const x = (Number.isFinite(pose.x) ? pose.x : 0) * gain * response;
  const y = (Number.isFinite(pose.y) ? pose.y : 0) * gain * response;
  const distance = MathUtils.clamp(Number.isFinite(pose.distance) ? pose.distance : 1, .65, 1.65);
  const z = glass.planeDistance * (distance - 1) * response;
  camera.position.copy(view.position).add(new Vector3(x, y, z).applyQuaternion(view.rotation));
  camera.quaternion.copy(view.rotation);
  // A single eye/frustum model supplies all three axes. The glass never moves
  // and nothing is re-centered or rescaled after projection. Clipping at the
  // glass keeps the gallery floor and other geometry inside the display.
  camera.near = glass.planeDistance + z;
  camera.far = Math.max(camera.far, glass.backDistance + z + Math.max(10, view.distance * .5));
  camera.projectionMatrix.makePerspective(-glass.halfWidth - x, glass.halfWidth - x,
    glass.halfHeight - y, -glass.halfHeight - y, camera.near, camera.far);
  camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
  return { x, y, z, planeDistance: glass.planeDistance, zoom: 1, shiftX: 0, shiftY: 0 };
}
