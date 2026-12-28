"""Engine check of data/traps.mjs. Prints the traps where the slip loses little
or the safe move is not safe. Usage: python3 tools/check_traps.py path/to/stockfish"""
import sys
import chess,chess.engine,subprocess
src=subprocess.run(['node','--input-type=module','-e',"const {traps}=await import('./data/traps.mjs');for(const t of traps)console.log(t.slice(0,5).join('|'))"],capture_output=True,text=True).stdout
E=chess.engine.SimpleEngine.popen_uci(sys.argv[1]); E.configure({'Hash':128,'Threads':2})
def ev(b,w):
    if b.is_checkmate(): return 30.0 if (b.turn!=w) else -30.0
    return E.analyse(b,chess.engine.Limit(nodes=250000))['score'].pov(w).score(mate_score=3000)/100
n=0
for l in src.splitlines():
    i,name,s,m,safe=l.split('|'); w=s=='w'; b=chess.Board()
    for x in m.split():
        if x.endswith('?'):
            p=ev(b,w); a=b.copy(); a.push_san(safe); av=ev(a,w); b.push_san(x[:-1]); sl=ev(b,w)
        else: b.push_san(x)
    e=ev(b,w); n+=1
    if sl<1.2 or sl-p<.7 or av>2.1 or e<1.2: print(f'{i:26} before {p:+.1f} slip {sl:+.1f} safe {safe} {av:+.1f} end {e:+.1f}')
print(n); E.quit()
