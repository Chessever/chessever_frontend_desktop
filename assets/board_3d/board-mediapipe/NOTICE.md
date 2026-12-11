# MediaPipe assets

Face tracking runs locally; no camera frames are sent to a service.

- Runtime: `@mediapipe/tasks-vision` 1.0.1, Google MediaPipe, Apache-2.0.
- `vision_bundle.mjs`: the unmodified module from the same package; served directly to preserve its dynamic WASM loader import.
- `wasm/vision_wasm_module_internal.js` and `.wasm`: copied unchanged from that pinned npm package. Requires WebAssembly SIMD.
- `face_landmarker.task`: version 1, float16, downloaded from https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
- Model documentation: https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker
- License: `LICENSE` in this directory.

After changing the npm version, update the runtime assets together and verify the worker before publishing.
