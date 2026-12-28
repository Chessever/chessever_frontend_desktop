#!/usr/bin/env bash
# export_stockfish_network.sh <universal Stockfish> <folder>
#
# Writes the engine's own evaluation network into the folder, under the name the
# engine asks for. That name starts with the file's SHA-256, which is checked.
# Needs an Apple Silicon Mac: only the arm64 half can read the network.
set -euo pipefail
engine="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
name="$(printf 'uci\nquit\n' | arch -arm64 "$engine" |
  sed -n 's/^option name EvalFile type string default \(nn-[0-9a-f]*\.nnue\)$/\1/p')"
[[ -n "$name" ]] || { echo "✗ Stockfish names no network" >&2; exit 1; }
# export_net ends its file name at a space, so write next to us and move.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$work" && printf 'export_net %s\nquit\n' "$name" | arch -arm64 "$engine" >/dev/null)
sum="$(shasum -a 256 "$work/$name")"
[[ "nn-${sum:0:12}.nnue" == "$name" ]] || {
  echo "✗ $name does not match its checksum" >&2
  exit 1
}
mv "$work/$name" "$2/$name"
echo "  ✓ $2/$name"
