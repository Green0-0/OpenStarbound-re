import pickle, collections, os, re
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
names=set(items)
idx=collections.defaultdict(set)
def walk(j, p):
    if isinstance(j,dict):
        for k,v in j.items():
            if k in names: idx[k].add(p)
            walk(v,p)
    elif isinstance(j,list):
        for v in j: walk(v,p)
    elif isinstance(j,str):
        if j in names: idx[j].add(p)
for p,(o,j) in files.items():
    if p.endswith('.recipe'): continue
    walk(j,p)
# lua files too (raw text, word match)
LUA=[('/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla'),('/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-fu')]
tok=re.compile(r'"([a-z0-9_]+)"')
for root in LUA:
    for dp,dn,fn in os.walk(root):
        for f in fn:
            if f.endswith('.lua'):
                full=os.path.join(dp,f); rel='/'+os.path.relpath(full,root)
                for m in tok.findall(open(full,errors='replace').read()):
                    if m in names: idx[m].add(rel)
pickle.dump(dict(idx),open('refs.pkl','wb')); print(len(idx))
