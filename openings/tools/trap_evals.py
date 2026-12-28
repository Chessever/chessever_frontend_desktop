"""Evaluate every position of the traps for tools/grade_traps.mjs: three lines,
depth 18 from two moves before the slip on, depth 15 in the opening moves before.
Usage: python3 tools/trap_evals.py path/to/stockfish
Keeps what data/trap-evals.json.gz already has, so a new trap takes seconds."""
import gzip, json, os, subprocess, sys
import chess, chess.engine

FILE = 'data/trap-evals.json.gz'
src = subprocess.run(['node', '--input-type=module', '-e',
    "const {traps}=await import('./data/traps.mjs');for(const t of traps)console.log(t[3]+'|'+t[4])"],
    capture_output=True, text=True, check=True).stdout
deep, light = {}, {}
for row in src.splitlines():
    moves, safe = row.split('|')
    b, hit = chess.Board(), False
    seen = [b.fen()]
    for m in moves.split():
        if m.endswith('?'):
            a = b.copy(); a.push_san(safe); deep[a.fen()] = 1
            hit = True
            for f in seen[-2:]: deep[f] = 1
        b.push_san(m.rstrip('?')); seen.append(b.fen())
        (deep if hit else light)[b.fen()] = 1
    light[seen[0]] = 1
done = json.loads(gzip.open(FILE).read()) if os.path.exists(FILE) else {}
E = chess.engine.SimpleEngine.popen_uci(sys.argv[1]); E.configure({'Hash': 256})
for fen in dict.fromkeys([*deep, *light]):
    if fen in done: continue
    b = chess.Board(fen)
    if b.is_checkmate(): done[fen] = [{'m': [], 'mate': -1 if b.turn else 1}]; continue
    if b.is_game_over(): done[fen] = [{'m': [], 'cp': 0}]; continue
    limit = chess.engine.Limit(depth=18, nodes=700000) if fen in deep else chess.engine.Limit(depth=15, nodes=200000)
    done[fen] = []
    for x in E.analyse(b, limit, multipv=3):
        s = x['score'].white()
        done[fen].append({'m': [m.uci() for m in x.get('pv', [])[:6]],
                          **({'mate': s.mate()} if s.is_mate() else {'cp': s.score()})})
E.quit()
open(FILE, 'wb').write(gzip.compress(json.dumps(done, separators=(',', ':')).encode(), 9, mtime=0))
print(len(done), 'positions')
