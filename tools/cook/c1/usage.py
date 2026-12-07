import pickle, collections, sys, re
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
recs=pickle.load(open('recipes.pkl','rb')); refs=pickle.load(open('refs.pkl','rb')); pools,farm=pickle.load(open('plants.pkl','rb'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '-').lower()
def fv(n): return items.get(n,{}).get('j',{}).get('foodValue')
use=collections.defaultdict(lambda: {'food':[], 'non':[]})
for r in recs:
    oc=cat(r['out'])
    for n,c in r['ins']:
        use[n]['food' if oc in FOODCAT else 'non'].append(r)
def bucket(p):
    s=p.lower()
    for k,pat in [('treasure','treasure'),('biome','/biomes/'),('quest','quest'),('extract','extract'),('centrifuge','centrifuge'),('bees','bee'),('research','research'),('tenant','tenant'),('species','/species/'),('monster','/monsters/'),('npc','/npcs/'),('dungeon','/dungeons/'),('codex','codex'),('ranch','ranch|farmbeast|/farmables?beasts|robochicken|animalfeed|feed'),('xenolab','xeno|genelab|geneti'),('merchant','merchant|shop|store|vend'),('fuel','fuel|reactor|generator|furnace|combust'),('player','/player'),('stats','/stats/'),('scripts','/scripts/'),('objects','/objects/'),('items','/items/'),('interface','/interface/')]:
        if re.search(pat,s): return k
    return 'other'
def report(n, self_paths=()):
    u=use.get(n,{'food':[],'non':[]})
    ng=collections.Counter(); 
    for r in u['non']:
        ng[r['out']]+=1
    rb=collections.Counter(bucket(p) for p in refs.get(n,()) if p not in self_paths)
    return len(u['food']), sorted(ng)[:12], len(u['non']), dict(rb)
if __name__=='__main__':
    prods=collections.OrderedDict()
    for f in sorted(farm,key=lambda f:f[0]):
        for x in f[4]:
            if x in ('plantfibre',) or x.endswith('seed') and cat(x)=='seed': continue
            prods.setdefault(x,set()).add(f[0])
    for x,src in prods.items():
        selfp={items[s]['path'] for s in src if s in items}|({items[x]['path']} if x in items else set())
        nf,ng,nn,rb=report(x,selfp)
        print(f"{x:22} cat={cat(x):17} fv={fv(x)!s:5} foodRecipes={nf:3} nonFood={nn:3} {ng} refs={rb}")
