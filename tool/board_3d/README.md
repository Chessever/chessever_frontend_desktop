# Chessever 3D board renderer

The scene, geometry, seasonal artwork and local face tracker come from
`Chessever/chessever-web-frontend` at `3148828e`. This copy replaces the React
host with a bridge to the Flutter board and uses paths relative to the viewer.
Chess.js is only used to recognize the source renderer's seasonal capture
effects. Flutter owns legal moves, annotations and game state.

Use Node 22 or newer. From this folder, run `npm ci`, `npm test` and
`npm run bundle`. Commit the updated `assets/board_3d/board.js` with renderer
source changes so Flutter runners and release jobs can use the same bundle
without a Node build. The MediaPipe model and runtime stay separate and are
loaded by the local worker after the reader enables Depth View.

The bundle and assets retain the Three.js, Chess.js and MediaPipe notices.
The Halloween, Diwali and Christmas manifests identify the original Chessever models.

Regenerate the twelve Christmas models and their manifest with
`node scripts/christmas.mjs`. The script uses the pinned Three.js exporter.
The Christmas renderer test loads the resulting files through the seasonal
loader and exercises capture effects, reduced motion and material restoration.
