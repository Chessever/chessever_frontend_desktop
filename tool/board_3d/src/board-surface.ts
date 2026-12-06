import type { CameraPreset, LightingSettings, StudioTheme } from './studio-settings';

export interface BezelText {
  name: string;
  detail: string;
  clock: string;
  active: boolean;
  low?: boolean;
  flagUrl?: string | null;
}

export interface ImmersiveCameraView {
  direction: [number, number, number];
  zoomRatio: number;
  fov: number;
  normalViewDistance: number | null;
}

interface Shape {
  from: string;
  to: string;
  color: string;
  alpha: number;
  scale: number;
}

export interface BoardSurfaceProps {
  fen: string;
  flipped: boolean;
  coordinates: boolean;
  cutKey: string;
  animMs: number;
  lastMove?: string | null;
  checkSquare: string | null;
  selected: string | null;
  refusedSquare?: string | null;
  destinations: readonly string[];
  badgeSquare?: string;
  keyboardSquare?: string | null;
  drop?: { from: string; to: string } | null;
  drag?: { from: string; x: number; y: number } | null;
  shapes: readonly Shape[];
  highlights: readonly {square: string; color: string; alpha: number}[];
  draft?: Omit<Shape, 'alpha' | 'scale'> | null;
  ending?: {kind: 'draw'; kings: {file: number; rank: number}[]} |
    {kind: 'win'; loser: {file: number; rank: number}};
  immersive?: boolean;
  playerBezel?: boolean;
  studio: {
    theme: StudioTheme;
    lighting: LightingSettings;
    view: {preset: CameraPreset; key: number};
    fov: number;
    autoRotate?: boolean;
    zoom: {factor: number; key: number};
  };
  resetKey: number;
}
