import json,sys
out=sys.argv[1]; seen={}; ext=[]; attrs=None
for f in sys.argv[2:]:
    for g in json.load(open(f))['gl']:
        if g['k']!='recipe': continue
        k=json.dumps([g['src'],g['calls']]); seen.setdefault(k,{'src':g['src'],'calls':g['calls']}); ext=g['ext']; attrs=g.get('attrs')
json.dump({'items':list(seen.values()),'ext':ext,'attrs':attrs},open(out,'w'))
import gzip; print(len(seen),'programs',len(open(out).read())//1024,'KB, gz',len(gzip.compress(open(out,'rb').read()))//1024,'KB',attrs,len(ext))
