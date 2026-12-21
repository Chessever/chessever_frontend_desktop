export type CameraPreset = "studio" | "white" | "black" | "overhead";
export type LightingPreset = "studio" | "dramatic" | "soft";
export type StudioTheme = 'classic' | 'halloween' | 'diwali' | 'christmas';

export interface CameraSettings {
  preset: CameraPreset | null;
  fov: number;
  autoRotate: boolean;
}

export interface LightingSettings {
  preset: LightingPreset;
  brightness: number;
  direction: number;
  shadows: boolean;
  softness: number;
}

// Start centered on White at 30° above the board.
export const DEFAULT_CAMERA: CameraSettings = { preset: "white", fov: 36, autoRotate: false };
export const DEFAULT_LIGHTING: LightingSettings = { preset: "studio", brightness: 1, direction: 145, shadows: true, softness: 60 };
export const CAMERA_LABELS: Record<CameraPreset, string> = { studio: "Studio", white: "White side", black: "Black side", overhead: "Top View" };

export const CAMERA_CYCLE: readonly CameraPreset[] = ["overhead", "studio", "white", "black"];

export const STUDIO_THEME_LABELS: Record<StudioTheme, string> = { classic: 'Classic', halloween: 'Halloween', diwali: 'Diwali', christmas: 'Christmas' };
export function isStudioTheme(value: unknown): value is StudioTheme {
  return value === 'classic' || value === 'halloween' || value === 'diwali' || value === 'christmas';
}
