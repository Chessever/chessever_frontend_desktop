# Stockfish engine

The desktop drives a bundled Stockfish binary over UCI
(`lib/desktop/services/engine/uci_engine.dart`); the pub `stockfish` package
is mobile-only.

- `pubspec.yaml` assets are shared by every platform. macOS and Windows
  engines are listed there. The Linux engine
  (`assets/engine/linux/stockfish`, about 100 MB) is committed but not listed;
  `scripts/codemagic_build_linux_release.sh` injects the asset line at build
  time. Do not add it to `pubspec.yaml`, or every mac and Windows download
  grows by that much.
- Stockfish 19+ ships one universal macOS binary. `scripts/fetch_stockfish.sh`
  thins it to arm64 for the Apple Silicon package only. The Intel package and
  the Mac App Store helper need the whole universal file, because the x86_64
  slice reads its NNUE network from the arm64 slice and crashes when thinned.
  Signing moves that slice, so both also ship the network as `nn-<sha>.nnue`.
  A start check does not notice a missing network, only a search does.
- The app copies the bundled engine to
  `Application Support/engine/stockfish-<version>`. Bump
  `kBundledStockfishVersion` with every engine update, or existing installs
  keep running the old copy.
- The Mac App Store edition uses only the sealed helpers in
  `Contents/Helpers` (see `docs/agents/distribution-editions.md`).
