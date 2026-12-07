import json, pickle, copy, sys, os
sys.argv=['x']
exec(open('load.py').read().split('for origin, root in ROOTS')[0])  # helpers
sys.path.insert(0, '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/testing')
from sbtest_py import sbjson
files=pickle.load(open('db.pkl','rb'))
OUT='/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/cook'
d=json.load(open('gen_out.json'))
extra=['/zb/researchTree/fu_craftsmanship.config.patch','/playermodes.config.patch','/stats/effects/food/wellfed/wellfed.statuseffect.patch']
bad=0; res={}
for p in d['written']+d['appended']+extra:
  tgt=p[:-6]; j=sbjson.parse_bytes(open(OUT+p,'rb').read())[0]
  doc=files[tgt][1]
  sets=j if isinstance(j[0],list) else [j]
  for s in sets:
    new=apply_patch(copy.deepcopy(doc),s)
    if new==doc:
      # C3/C4 sets may no-op legitimately; report only C1 ones
      if p in d['written'] or p in extra or 'cookFood' in json.dumps(s) or 'foodValue' in json.dumps(s) or 'learnBlue' in json.dumps(s) or 'blocking' in json.dumps(s) or 'effects' in json.dumps(s):
        print('NOOP',p,json.dumps(s)[:150]); bad+=1
    doc=new
  res[tgt]=doc
print('noop sets',bad)
pickle.dump(res,open('patched.pkl','wb'))
