import pickle, collections, json
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
pools={}
for p,(o,j) in files.items():
    if p.endswith('.treasurepools') and isinstance(j,dict): pools.update(j)
def pool_items(name, depth=0, seen=None):
    out=set()
    if depth>6 or name not in pools: return out
    for lvl in pools[name]:
        cfg=lvl[1] if isinstance(lvl,list) else lvl
        for key in ('fill','pool'):
            for e in cfg.get(key,[]) or []:
                if 'item' in e:
                    it=e['item']; out.add(it if isinstance(it,str) else it[0])
                if 'pool' in e: out|=pool_items(e['pool'],depth+1)
    return out
farm=[]
for n,i in items.items():
    j=i['j']
    if j.get('objectType')=='farmable':
        hp=set()
        for st in j.get('stages',[]):
            if 'harvestPool' in st: hp.add(st['harvestPool'])
        prod=set()
        for h in hp: prod|=pool_items(h)
        farm.append((n,i['origin'],i['path'],sorted(hp),sorted(prod)))
pickle.dump((pools,farm),open('plants.pkl','wb'))
print(len(farm),'farmables')
for f in sorted(farm,key=lambda f:f[2]): print(f[0],f[1],f[2].split('/')[3] if f[2].count('/')>3 else '', '->', ','.join(x for x in f[4] if not x.endswith('seed')), '| seeds:',','.join(x for x in f[4] if x.endswith('seed')))
