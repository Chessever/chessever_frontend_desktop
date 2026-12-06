export const HOLOGRAM_TUNING = {
  horizontal: { label: "Horizontal response", value: 1, min: 0, max: 2, step: .05, unit: "×" },
  vertical: { label: "Vertical response", value: 1, min: 0, max: 2, step: .05, unit: "×" },
  distanceGain: { label: "Distance response", value: .04, min: 0, max: .2, step: .005, unit: "×" },
  closerLimit: { label: "Closer travel limit", value: 2, min: 0, max: 20, step: .5, unit: "%" },
  fartherLimit: { label: "Farther travel limit", value: 2.5, min: 0, max: 20, step: .5, unit: "%" },
  positionLock: { label: "Board position lock", value: 0, min: 0, max: 100, step: 5, unit: "%" },
  sizeLock: { label: "Board size lock", value: 0, min: 0, max: 100, step: 5, unit: "%" },
  anchorDepth: { label: "Anchor depth offset", value: 0, min: -25, max: 25, step: 1, unit: "%" },
  smoothingMs: { label: "Smoothing", value: 75, min: 0, max: 300, step: 5, unit: " ms" },
  lateralDeadzone: { label: "X/Y jitter filter", value: .025, min: 0, max: .15, step: .005, unit: " eyes" },
  distanceDeadzone: { label: "Distance jitter filter", value: .012, min: 0, max: .08, step: .002, unit: "×" },
  headRange: { label: "Head travel to board edge", value: 0, min: .25, max: 20, step: .05, unit: " eyes" },
} as const;

export type HologramTuning = { [K in keyof typeof HOLOGRAM_TUNING]: number };
export const DEFAULT_HOLOGRAM_TUNING = Object.fromEntries(Object.entries(HOLOGRAM_TUNING).map(([key, field]) => [key, field.value])) as HologramTuning;

export function normalizeHologramTuning(input: HologramTuning): HologramTuning {
  return Object.fromEntries(Object.entries(HOLOGRAM_TUNING).map(([key, field]) => {
    const value = input[key as keyof HologramTuning];
    return [key, !Number.isFinite(value) ? field.value : key === "headRange" && value === 0 ? 0 : Math.max(field.min, Math.min(field.max, value))];
  })) as HologramTuning;
}
