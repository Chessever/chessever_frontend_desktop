import { Plane, Raycaster, Vector2, Vector3, type Camera } from 'three';
import { isKey } from './cg-static';
export const BOARD_PLANE = new Plane(new Vector3(0, 1, 0), 0);
export const CAMERA_ELEVATION = 30 * Math.PI / 180;
export const CAMERA_DISTANCE = 17;
export function squareWorld(square: string): Vector3 | null {
  return isKey(square) ? new Vector3(square.charCodeAt(0) - 100.5, 0, 4.5 - Number(square[1])) : null;
}
export function worldSquare(x: number, z: number): string | null {
  if (!Number.isFinite(x + z) || x < -4 || x >= 4 || z < -4 || z >= 4)
    return null;
  return `${'abcdefgh'[Math.floor(x + 4)]}${8 - Math.floor(z + 4)}`;
}
export function boardPoint(clientX: number, clientY: number, rect: Pick<DOMRect, 'left' | 'top' | 'width' | 'height'>, camera: Camera): Vector3 | null {
  if (!rect.width || !rect.height)
    return null;
  const pointer = new Vector2((clientX - rect.left) / rect.width * 2 - 1, 1 - (clientY - rect.top) / rect.height * 2);
  const ray = new Raycaster();
  ray.setFromCamera(pointer, camera);
  return ray.ray.intersectPlane(BOARD_PLANE, new Vector3());
}
