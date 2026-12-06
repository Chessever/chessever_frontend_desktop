/**
 * Screen-window settings with no three.js in them, for the board hook that
 * runs on every board page (see hologram-pose.ts). `screen-window` re-exports
 * these.
 */
export type ProjectionMode = "window" | "gallery";
export type RoomBackground = "studio" | "lines" | "cabinet";
export type ScreenWindowSettings = { recess: number; background?: RoomBackground };
export const DEFAULT_SCREEN_WINDOW: ScreenWindowSettings = { recess: 5, background: "studio" };
export function normalizeScreenWindow(input: ScreenWindowSettings): ScreenWindowSettings {
  return { recess: Number.isFinite(input.recess) ? Math.min(30, Math.max(2, input.recess)) : DEFAULT_SCREEN_WINDOW.recess,
    background: input.background === "lines" || input.background === "cabinet" ? input.background : "studio" };
}
