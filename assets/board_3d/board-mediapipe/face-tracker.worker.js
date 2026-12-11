// Keep MediaPipe's module and dynamic WASM imports outside the app bundler.
import { FaceLandmarker, FilesetResolver } from './vision_bundle.mjs';

let detector = null;
self.onmessage = async ({ data }) => {
  const { type, bitmap, timestamp } = data;
  try {
    if (type === 'init') {
      if (!await FilesetResolver.isSimdSupported(true)) throw new Error('WebAssembly SIMD is unavailable.');
      const files = await FilesetResolver.forVisionTasks(new URL('./wasm', import.meta.url).href, true);
      detector = await FaceLandmarker.createFromOptions(files, {
        baseOptions: { modelAssetPath: new URL('./face_landmarker.task', import.meta.url).href, delegate: 'CPU' },
        runningMode: 'VIDEO', numFaces: 1,
        minFaceDetectionConfidence: .6, minFacePresenceConfidence: .6, minTrackingConfidence: .6,
        outputFaceBlendshapes: false, outputFacialTransformationMatrixes: false,
      });
      self.postMessage({ type: 'ready' });
    } else if (type === 'frame') {
      try {
        const started = performance.now();
        const points = detector?.detectForVideo(bitmap, timestamp).faceLandmarks[0];
        // Only the two iris centers leave the worker. The bitmap is released here.
        self.postMessage({ type: 'landmarks', eyes: points ? [points[468], points[473]] : [], width: bitmap.width, height: bitmap.height, timestamp, inferenceMs: performance.now() - started });
      } finally { bitmap.close(); }
    }
  } catch (error) {
    detector?.close(); detector = null;
    self.postMessage({ type: 'error', message: error instanceof Error ? error.message : 'Face tracking could not start.' });
  }
};
