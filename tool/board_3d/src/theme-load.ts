/** A superseded load can never replace the current theme or leak its assets. */
export class ThemeLoad<T extends { dispose(): void }> {
  private controller: AbortController | null = null;
  cancel() { this.controller?.abort(); this.controller = null; }
  async run(load: (signal: AbortSignal) => Promise<T>, accept: (value: T) => void, reject: () => void) {
    this.cancel();
    const controller = new AbortController();
    this.controller = controller;
    try {
      const value = await load(controller.signal);
      if (controller.signal.aborted) value.dispose();
      else accept(value);
    } catch {
      if (!controller.signal.aborted) reject();
    } finally {
      if (this.controller === controller) this.controller = null;
    }
  }
}
