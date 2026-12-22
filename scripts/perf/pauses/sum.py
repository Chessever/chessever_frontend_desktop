import json,sys
MIN=float(sys.argv[1])
def med(x): x=sorted(x); return x[len(x)//2] if x else 0
for f in [x for x in sys.argv[2:] if x!='-q']:
    d=json.load(open(f)); o=d['origin']; shown=[]
    for s in d['raw']['shown']:
        t=o+s[0]
        if not shown or t-shown[-1]>1: shown.append(t)
    cb=[(o+c[1],o+c[2],o+c[3]) for c in d['raw']['cb']]
    links=[g for g in d['gl'] if g['k']=='link']; bootend=[t for n,t in d['marks'] if n=='scroll1'][0]
    L=lambda a,b:[g for g in links if a<=g['t']<b]
    A,B=L(0,bootend),L(bootend,9e15)
    print(f"== {d['tag']} salt={bool(d['salt'])} load {d['load'][0]:.0f} idle {med([x['idle'] for x in d['os']]):.0f}% gpu {med([g[1] for g in d['gpu']])}% | boot links {len(A)} {sum(g['d'] for g in A):.0f} ms | later {len(B)} {sum(g['d'] for g in B):.0f} ms, >10: {[round(g['d']) for g in B if g['d']>10]} | warm {json.dumps(d.get('warm'))} failed {sum(g['k']=='COMPILE FAILED' for g in d['gl'])} | clock max {max([b[1] for b in d['beat']] or [0]):.0f}")
    F=[g for g in d['gl'] if g['k']=='frame']; gaps=[]
    print(f"   first drawing {F[0]['t']-o:.0f} ms after navigation, done {F[0]['t']+F[0]['d']-o:.0f}; first 5 drawings took {[round(g['d']) for g in F[:5]]}")
    for a,b in zip(shown,shown[1:]):
        c=[x for x in cb if a<x[1]<=b and x[1]-x[0]>.15]
        if not c: continue
        start=c[0][2] if c[0][2]-a>9 else a
        gaps.append(b-start)
        if b-start<MIN or '-q' in sys.argv: continue
        l=[g for g in links if g['t']<b and g['t']+g['d']>start]; w=[g for g in d['gl'] if g['k'] not in('link','frame','resize') and g['t']<b and g['t']+g['d']>start and g['d']>3]
        gc=0; other=[(g['k'],round(g['d'])) for g in w]
        print(f"   {[n for n,x in d['marks'] if x<=b][-1]:8} gap {b-start:4.0f}  shaders {sum(g['d'] for g in l):4.0f} ({len(l)})  dart {sum(x[1]-x[0] for x in c):4.0f} (max {max(x[1]-x[0] for x in c):.0f})  other waits {other[:4]}  resize {sum(g['k']=='resize' and start<=g['t']<=b for g in d['gl'])}")
    print('   pauses >50:',sum(g>50 for g in gaps),' >100:',sum(g>100 for g in gaps),' >200:',sum(g>200 for g in gaps),' worst:',[round(g) for g in sorted(gaps)[-5:]])
