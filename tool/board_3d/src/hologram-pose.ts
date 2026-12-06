/**
 * Head tracking arithmetic with no three.js in it.
 *
 * The board hook (`use-board-hologram`) and face tracking need only these, and
 * they used to import them from `hologram-math`, whose three.js import put the
 * renderer (~230 KB) in the first-load JavaScript of every board page even
 * though the 3D surface itself loads on demand. `hologram-math` re-exports
 * everything here, so its callers are unchanged.
 */
import { DEFAULT_HOLOGRAM_TUNING } from "./hologram-settings";

const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));

export type FaceSample = { x: number; y: number; span: number; aspect: number };
// Lateral movement is measured in calibrated eye separations, not video pixels.
export type HeadPose = { x: number; y: number; distance: number };
const FACE_FRAME_MARGIN = .08;
export const NEUTRAL_POSE: HeadPose = { x: 0, y: 0, distance: 1 };
type Landmark = { x: number; y: number; z: number };

export function measureFace(points: Landmark[], width: number, height: number): FaceSample | null {
  // Iris centers give a stable baseline. Include landmark depth to reduce yaw-induced zoom.
  const left = points[0], right = points[1];
  if (!left || !right || width <= 0 || height <= 0) return null;
  const aspect = width / height;
  const span = Math.hypot(left.x - right.x, (left.y - right.y) / aspect, left.z - right.z);
  const x = (left.x + right.x) / 2, y = (left.y + right.y) / 2;
  if (![x, y, span].every(Number.isFinite) || span < .025 || span > .45 || x < FACE_FRAME_MARGIN || x > 1 - FACE_FRAME_MARGIN || y < FACE_FRAME_MARGIN || y > 1 - FACE_FRAME_MARGIN) return null;
  return { x, y, span, aspect };
}

export function relativePose(sample: FaceSample, reference: FaceSample): HeadPose {
  const distance = clamp(reference.span / sample.span, .65, 1.65);
  // Dividing by eye separation cancels webcam resolution and focal length.
  // Account for relative distance before subtracting the calibrated eye center.
  return {
    x: -((sample.x - .5) * distance - (reference.x - .5)) / reference.span,
    y: -((sample.y - .5) * distance / sample.aspect - (reference.y - .5) / reference.aspect) / reference.span,
    distance,
  };
}

// A small hysteresis band absorbs landmark noise at any held head position.
// Movement outside the band remains continuous; the reference never drifts.
export function stabilizePose(pose: HeadPose, previous: HeadPose, tuning = DEFAULT_HOLOGRAM_TUNING): HeadPose {
  if (pose.x === 0 && pose.y === 0 && pose.distance === 1) return { ...NEUTRAL_POSE };
  const dx = pose.x - previous.x, dy = pose.y - previous.y;
  const movement = Math.hypot(dx, dy);
  const follow = movement > tuning.lateralDeadzone ? 1 - tuning.lateralDeadzone / movement : 0;
  const dz = pose.distance - previous.distance;
  return {
    x: previous.x + dx * follow, y: previous.y + dy * follow,
    distance: previous.distance + Math.sign(dz) * Math.max(0, Math.abs(dz) - tuning.distanceDeadzone),
  };
}

export type HeadMapping = { halfRange: number; source: "camera" | "edge" | "manual" };
// Fit half of the usable camera frame to each board edge. Calibrating near a
// camera edge must not amplify sensitivity. No physical monitor size is assumed.
export function cameraHeadMapping(reference: FaceSample): HeadMapping {
  return { halfRange: Math.max(.25, (.5 - FACE_FRAME_MARGIN) / reference.span), source: "camera" };
}
