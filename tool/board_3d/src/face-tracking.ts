import { NEUTRAL_POSE, relativePose, measureFace, type FaceSample, type HeadPose } from "./hologram-pose";

export type TrackingPhase = "off" | "starting" | "calibrating" | "tracking" | "searching" | "paused" | "error";
export type TrackingState = { phase: TrackingPhase; message: string; distance: number | null };
export const TRACKING_OFF: TrackingState = { phase: "off", message: "Move your head to look around the pieces.", distance: null };
export const isTrackingActive = (phase: TrackingPhase) => ["starting", "calibrating", "tracking", "searching"].includes(phase);

export type TrackingDiagnostics = {
  startedAt: number; receivedAt: number; frame: number; fps: number; latencyMs: number; inferenceMs: number;
  width: number; height: number; missingFrames: number; calibrationSamples: number;
  sample: FaceSample | null; reference: FaceSample | null; rawPose: HeadPose | null;
  eyes: { x: number; y: number }[]; events: { time: number; message: string }[];
};

function cameraError(error: unknown) {
  const name = error instanceof Error ? error.name : "";
  if (name === "NotAllowedError" || name === "SecurityError") return "Camera access was blocked. Allow camera access in your browser, then try again.";
  if (name === "NotFoundError" || name === "OverconstrainedError") return "No front camera was found. Connect a webcam and try again.";
  if (name === "NotReadableError" || name === "AbortError") return "The camera is busy or unavailable. Close other camera apps and try again.";
  return error instanceof Error ? error.message : "Face tracking is unavailable. Try again in a recent browser.";
}

export function createFaceTracking(callbacks: {
  onState: (state: TrackingState) => void; onPose: (pose: HeadPose) => void; onReady: () => void; onStop: () => void;
  onCalibration?: (reference: FaceSample) => void;
  onStream?: (stream: MediaStream | null) => void;
}) {
  let stopped = false, worker: Worker | null = null, stream: MediaStream | null = null;
  let timer = 0, deadline = 0, busy = false, lastFrame = -1, lastSeen = performance.now(), lastResult = 0;
  let reference: FaceSample | null = null, samples: FaceSample[] = [], lastReport = 0;
  let phase: TrackingPhase = "starting";
  let previousRaw: HeadPose | null = null;
  const resultTimes: number[] = [];
  const diagnostics: TrackingDiagnostics = {
    startedAt: performance.now(), receivedAt: 0, frame: 0, fps: 0, latencyMs: 0, inferenceMs: 0,
    width: 0, height: 0, missingFrames: 0, calibrationSamples: 0,
    sample: null, reference: null, rawPose: null, eyes: [], events: [],
  };
  function recordEvent(message: string) {
    diagnostics.events = [{ time: performance.now() - diagnostics.startedAt, message }, ...diagnostics.events].slice(0, 8);
  }
  const video = document.createElement("video");
  video.muted = true; video.playsInline = true; video.autoplay = true;

  function report(next: TrackingPhase, message: string, distance: number | null = null) {
    if (stopped) return;
    if (phase !== next) recordEvent(next === "tracking" ? "Tracking active" : next === "calibrating" ? "Calibrating" : `${next}: ${message}`);
    phase = next; callbacks.onState({ phase: next, message, distance });
  }
  function stop() {
    if (stopped) return;
    stopped = true;
    window.clearTimeout(timer); window.clearTimeout(deadline);
    worker?.terminate(); worker = null;
    stream?.getTracks().forEach(track => track.stop()); stream = null;
    video.pause(); video.srcObject = null;
    callbacks.onStream?.(null);
    diagnostics.eyes = []; diagnostics.sample = null; diagnostics.rawPose = null; recordEvent("Camera stopped");
    document.removeEventListener("visibilitychange", onHidden);
    window.removeEventListener("pagehide", onPageHide);
    callbacks.onStop();
  }
  function finish(next: "paused" | "error", message: string) {
    if (stopped) return;
    report(next, message); stop();
  }
  function onHidden() { if (document.hidden) finish("paused", "Camera stopped while the tab was hidden. Enable it again to resume."); }
  function onPageHide() { finish("paused", "Camera stopped. Enable it again to resume."); }
  function receive(sample: FaceSample | null) {
    const now = performance.now();
    if (!sample) {
      if (diagnostics.missingFrames === 0) recordEvent("Face missing — holding last pose");
      diagnostics.missingFrames++;
      previousRaw = null;
      samples = [];
      if (now - lastSeen > 700) {
        callbacks.onPose(NEUTRAL_POSE);
        if (phase !== "searching") report("searching", "Face not visible. Look toward the camera in good light.");
      }
      if (now - lastSeen > 20000) finish("paused", "No face detected for 20 seconds. Camera stopped; enable it to try again.");
      return;
    }
    if (diagnostics.missingFrames > 0) recordEvent(`Face found after ${diagnostics.missingFrames} missing frames`);
    diagnostics.missingFrames = 0;
    lastSeen = now;
    if (reference && Math.abs(reference.aspect - sample.aspect) > .05) {
      recordEvent("Camera aspect changed — recalibrating");
      reference = null; samples = []; callbacks.onPose(NEUTRAL_POSE);
    }
    if (!reference) {
      if (samples.length && (Math.abs(sample.span / samples[0].span - 1) > .12 || Math.hypot(sample.x - samples[0].x, sample.y - samples[0].y) > .035)) { samples = []; recordEvent("Calibration samples restarted — movement"); }
      samples.push(sample);
      if (phase !== "calibrating") report("calibrating", "Look straight ahead and hold still for a moment.");
      if (samples.length < 12) return;
      reference = samples.reduce((sum, s) => ({ x: sum.x + s.x / 12, y: sum.y + s.y / 12, span: sum.span + s.span / 12, aspect: s.aspect }), { x: 0, y: 0, span: 0, aspect: sample.aspect });
      callbacks.onCalibration?.(reference);
      samples = [];
      previousRaw = null; recordEvent("Calibration complete: 12 stable samples");
    }
    const pose = relativePose(sample, reference);
    if (previousRaw) {
      const step = Math.hypot(pose.x - previousRaw.x, pose.y - previousRaw.y);
      const distanceStep = Math.abs(pose.distance - previousRaw.distance);
      if (step > .2 || distanceStep > .08) recordEvent(`Raw step: XY ${step.toFixed(2)}, distance ${distanceStep.toFixed(2)}×`);
    }
    previousRaw = pose;
    callbacks.onPose(pose);
    if (phase !== "tracking" || now - lastReport > 250) {
      lastReport = now;
      report("tracking", "Lean sideways, up, or closer to explore the depth.", pose.distance);
    }
  }
  async function capture() {
    if (stopped) return;
    if (performance.now() - lastResult > 8000) { finish("error", "Camera frames stopped arriving. Enable the hologram again to reconnect."); return; }
    // At most one frame in flight, capped at 20 Hz; inference never blocks the UI.
    timer = window.setTimeout(capture, 50);
    if (busy || video.readyState < 2 || video.currentTime === lastFrame) return;
    busy = true; lastFrame = video.currentTime;
    try {
      const bitmap = await createImageBitmap(video, { resizeWidth: 480, resizeHeight: Math.round(480 * video.videoHeight / video.videoWidth) });
      if (stopped) { bitmap.close(); return; }
      worker!.postMessage({ type: "frame", bitmap, timestamp: performance.now() }, [bitmap]);
    } catch (error) { finish("error", cameraError(error)); }
  }
  async function start() {
    report("starting", "Allow camera access to enable the hologram.");
    document.addEventListener("visibilitychange", onHidden);
    window.addEventListener("pagehide", onPageHide);
    try {
      if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) throw new Error("Camera access needs HTTPS or localhost. Open the published site in your browser.");
      if (!window.Worker || !window.OffscreenCanvas || !window.createImageBitmap) throw new Error("Face tracking needs a recent browser with worker graphics support. Try Chrome, Edge, or Safari.");
      deadline = window.setTimeout(() => finish("error", "Camera permission is still pending. Respond to your browser’s camera prompt, then try again."), 60000);
      const acquired = await navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: "user", width: { ideal: 640 }, height: { ideal: 480 }, frameRate: { ideal: 24, max: 30 } } });
      if (stopped) { acquired.getTracks().forEach(track => track.stop()); return; }
      window.clearTimeout(deadline);
      stream = acquired;
      callbacks.onStream?.(stream);
      deadline = window.setTimeout(() => finish("error", "The camera could not start playing. Close other camera apps and try again."), 15000);
      stream.getVideoTracks().forEach(track => track.addEventListener("ended", () => finish("error", "The camera disconnected. Reconnect it and enable the hologram again."), { once: true }));
      video.srcObject = stream;
      await video.play();
      if (stopped) return;
      window.clearTimeout(deadline);
      report("starting", "Loading face tracking on this device…");
      worker = new Worker("./board-mediapipe/face-tracker.worker.js", { type: "module" });
      deadline = window.setTimeout(() => finish("error", "Face tracking took too long to load. Check your connection and try again."), 30000);
      worker.onerror = () => finish("error", "Face tracking could not load. Try again in a recent browser.");
      worker.onmessage = event => {
        if (stopped) return;
        const data = event.data;
        if (data.type === "ready") {
          window.clearTimeout(deadline);
          callbacks.onReady(); lastSeen = lastResult = performance.now();
          report("calibrating", "Look straight ahead and hold still for a moment.");
          capture();
        } else if (data.type === "landmarks") {
          busy = false; lastResult = performance.now();
          if (diagnostics.receivedAt && lastResult - diagnostics.receivedAt > 250) recordEvent(`Frame gap: ${Math.round(lastResult - diagnostics.receivedAt)} ms`);
          resultTimes.push(lastResult);
          while (resultTimes.length > 1 && resultTimes[0] < lastResult - 1000) resultTimes.shift();
          diagnostics.fps = resultTimes.length > 1 ? (resultTimes.length - 1) * 1000 / (lastResult - resultTimes[0]) : 0;
          diagnostics.receivedAt = lastResult; diagnostics.frame++;
          diagnostics.latencyMs = Number.isFinite(data.timestamp) ? lastResult - data.timestamp : 0;
          diagnostics.inferenceMs = data.inferenceMs ?? 0;
          diagnostics.width = video.videoWidth; diagnostics.height = video.videoHeight;
          const sample = measureFace(data.eyes, data.width, data.height);
          diagnostics.sample = sample;
          diagnostics.eyes = sample ? data.eyes.map(({ x, y }: { x: number; y: number }) => ({ x, y })) : [];
          receive(sample);
          diagnostics.rawPose = sample && reference ? relativePose(sample, reference) : null;
        }
        else if (data.type === "error") finish("error", "Face tracking could not initialize on this device. Try a recent Chrome, Edge, or Safari.");
      };
      worker.postMessage({ type: "init", origin: window.location.origin });
    } catch (error) { if (!stopped) finish("error", cameraError(error)); }
  }
  return { start, stop, getDiagnostics(): TrackingDiagnostics {
    return { ...diagnostics, reference, calibrationSamples: reference ? 12 : samples.length };
  }, recalibrate() {
    if (stopped || phase === "starting") return;
    reference = null; samples = []; lastSeen = performance.now();
    previousRaw = null; diagnostics.rawPose = null; recordEvent("Recenter requested");
    callbacks.onPose(NEUTRAL_POSE);
    report("calibrating", "Look straight ahead and hold still for a moment.");
  } };
}
