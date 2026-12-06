import { Box3, MathUtils, PerspectiveCamera, Quaternion, Vector2, Vector3 } from "three";
import { DEFAULT_HOLOGRAM_TUNING } from "./hologram-settings";
import type { HeadMapping, HeadPose } from "./hologram-pose";

export {
  cameraHeadMapping, measureFace, NEUTRAL_POSE, relativePose, stabilizePose,
  type FaceSample, type HeadMapping, type HeadPose,
} from "./hologram-pose";
export type WindowView = {
  position: Vector3; rotation: Quaternion; distance: number; boardSize: Vector2;
  worldPerPixel: number; motionPoints: Vector3[]; boardPoints: Vector3[];
  boardCenterPixels: Vector2; lateralExtent: number; halfWidth: number; halfHeight: number;
};

export function captureWindowView(camera: PerspectiveCamera, boardCenter: Vector3, boardBounds: Box3, viewport: { width: number; height: number }, contentBounds = boardBounds): WindowView {
  const forward = new Vector3(0, 0, -1).applyQuaternion(camera.quaternion);
  camera.updateMatrixWorld();
  const localCorners = (bounds: Box3) => {
    const points: Vector3[] = [];
    for (const x of [bounds.min.x, bounds.max.x]) for (const y of [bounds.min.y, bounds.max.y]) for (const z of [bounds.min.z, bounds.max.z]) {
      points.push(new Vector3(x, y, z).applyMatrix4(camera.matrixWorldInverse));
    }
    return points;
  };
  const distance = boardCenter.clone().sub(camera.position).dot(forward);
  const boardPoints = localCorners(boardBounds), motionPoints = localCorners(contentBounds);
  const size = camera.getViewSize(distance, new Vector2());
  const worldPerPixel = size.y / viewport.height;
  const xs = boardPoints.map(p => p.x * distance / -p.z / worldPerPixel);
  const ys = boardPoints.map(p => p.y * distance / -p.z / worldPerPixel);
  return {
    position: camera.position.clone(), rotation: camera.quaternion.clone(), distance,
    boardSize: new Vector2(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys)),
    worldPerPixel, motionPoints, boardPoints,
    boardCenterPixels: new Vector2((Math.max(...xs) + Math.min(...xs)) / 2, (Math.max(...ys) + Math.min(...ys)) / 2),
    lateralExtent: Math.max(...boardPoints.map(p => Math.abs(p.x))),
    halfWidth: size.x / 2, halfHeight: size.y / 2,
  };
}

export function applyWindowView(camera: PerspectiveCamera, view: WindowView, pose: HeadPose, strength: number, mapping: HeadMapping = { halfRange: 1, source: "camera" }, tuning = DEFAULT_HOLOGRAM_TUNING) {
  const d = view.distance;
  const response = MathUtils.clamp(strength, .25, 1.5);
  // Map the usable camera travel to the board's current extent at the window
  // plane. An optional edge match measures this range directly on any display.
  // No lateral saturation: a viewer crossing g1 must cross its sightline.
  const gain = view.lateralExtent / Math.max(.25, mapping.halfRange) * response;
  const x = pose.x * gain * tuning.horizontal;
  let y = pose.y * gain * tuning.vertical;
  const z = d * MathUtils.clamp((pose.distance - 1) * response * tuning.distanceGain, -tuning.closerLimit / 100, tuning.fartherLimit / 100);
  // Independent vertical safety keeps the eye above the gallery floor. It never
  // rescales X, so leaning vertically or forward cannot erase a sideways lean.
  const up = new Vector3(0, 1, 0).applyQuaternion(view.rotation);
  const base = view.position.clone().add(new Vector3(x, 0, z).applyQuaternion(view.rotation));
  if (up.y > 1e-5) y = Math.max(y, (Math.min(.3, view.position.y) - base.y) / up.y);
  camera.position.copy(base).addScaledVector(up, y);
  camera.quaternion.copy(view.rotation);
  const planeDistance = d * (1 + tuning.anchorDepth / 100);
  const windowScale = planeDistance / d, scale = camera.near / (planeDistance + z);
  camera.projectionMatrix.makePerspective((-view.halfWidth * windowScale - x) * scale, (view.halfWidth * windowScale - x) * scale,
    (view.halfHeight * windowScale - y) * scale, (-view.halfHeight * windowScale - y) * scale, camera.near, camera.far);
  const result: WindowResponse = { x, y, z, planeDistance, zoom: 1, shiftX: 0, shiftY: 0 };
  if (tuning.positionLock || tuning.sizeLock) {
    const points = view.boardPoints.map(point => projectWindowPoint(view, result, point));
    const xs = points.map(p => p.x), ys = points.map(p => p.y);
    const width = Math.max(...xs) - Math.min(...xs);
    const centerX = (Math.max(...xs) + Math.min(...xs)) / 2, centerY = (Math.max(...ys) + Math.min(...ys)) / 2;
    result.zoom = MathUtils.lerp(1, view.boardSize.x / Math.max(1e-6, width), tuning.sizeLock / 100);
    result.shiftX = (view.boardCenterPixels.x - centerX * result.zoom) * tuning.positionLock / 100;
    result.shiftY = (view.boardCenterPixels.y - centerY * result.zoom) * tuning.positionLock / 100;
    // Correct framing in projection space. The eye position, piece geometry and
    // viewing-side angles stay unchanged when position/size locks are adjusted.
    const e = camera.projectionMatrix.elements;
    for (let i = 0; i < 16; i += 4) {
      e[i] = e[i] * result.zoom + result.shiftX * view.worldPerPixel / view.halfWidth * e[i + 3];
      e[i + 1] = e[i + 1] * result.zoom + result.shiftY * view.worldPerPixel / view.halfHeight * e[i + 3];
    }
  }
  camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
  return result;
}

export type WindowResponse = { x: number; y: number; z: number; planeDistance: number; zoom: number; shiftX: number; shiftY: number };

export function projectWindowPoint(view: WindowView, eye: WindowResponse, point: Vector3) {
  const depth = -point.z, d = eye.planeDistance;
  const pixelScale = view.worldPerPixel * d / view.distance;
  return new Vector2(
    ((d + eye.z) * point.x + eye.x * (depth - d)) / (depth + eye.z) / pixelScale * eye.zoom + eye.shiftX,
    ((d + eye.z) * point.y + eye.y * (depth - d)) / (depth + eye.z) / pixelScale * eye.zoom + eye.shiftY,
  );
}

export function windowPosition(view: WindowView, eye: WindowResponse) {
  const originX = projectWindowPoint(view, eye, new Vector3(0, 0, -view.distance)).x;
  const projectX = (point: Vector3) => projectWindowPoint(view, eye, point).x - originX;
  const edges = view.boardPoints.map(projectX);
  const left = Math.min(...edges), right = Math.max(...edges);
  const x = eye.x / (view.worldPerPixel * eye.planeDistance / view.distance) * eye.zoom + eye.shiftX - originX;
  const knight = new Vector3(2.5, 1.25, 3.5);
  const knightLocal = knight.clone().sub(view.position).applyQuaternion(view.rotation.clone().invert());
  const cameraPosition = new Vector3(eye.x, eye.y, eye.z).applyQuaternion(view.rotation).add(view.position);
  const ray = cameraPosition.sub(knight);
  return {
    x, left, right, fromLeft: x - left, fromRight: x - right,
    edgePercent: x / (x < 0 ? -left : right) * 100,
    knightX: projectX(knightLocal),
    knightAngle: MathUtils.radToDeg(Math.atan2(ray.x, Math.hypot(ray.y, ray.z))),
  };
}
