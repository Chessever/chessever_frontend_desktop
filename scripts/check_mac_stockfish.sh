#!/usr/bin/env bash
# check_mac_stockfish.sh <engine> <arm64|x86_64> [network]
#
# Asks one half of a packaged, signed Stockfish for a move. `uci` and `isready`
# still answer when the network is out of reach; only a search shows it.
set -euo pipefail
network="${3:-}"
answer="$(python3 - "$1" "$2" "$network" <<'PY'
import subprocess, sys, threading
engine, arch, network = sys.argv[1:4]
p = subprocess.Popen(["arch", "-" + arch, engine], stdin=subprocess.PIPE,
                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
limit = threading.Timer(90, p.kill)
limit.daemon = True
limit.start()
option = f"setoption name EvalFile value {network}\n" if network else ""
p.stdin.write(f"uci\n{option}isready\nposition startpos moves e2e4\ngo depth 8\n")
p.stdin.flush()
move, failed = "", False
for line in p.stdout:
    if "ERROR" in line:
        failed = True
        print(line.strip(), file=sys.stderr)
    if line.startswith("bestmove"):
        move = line.split()[1]
        break
if failed or move == "(none)":
    move = ""
p.kill()
print(move)
PY
)"
[[ -n "$answer" ]] || { echo "✗ Stockfish ($2) gives no move" >&2; exit 1; }
echo "✓ Stockfish ($2) plays $answer"
