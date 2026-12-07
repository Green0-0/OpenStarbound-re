import pickle,collections,re
items=pickle.load(open('items.pkl','rb')); refs=pickle.load(open('refs.pkl','rb')); cook=pickle.load(open('cook.pkl','rb')); pools,farm=pickle.load(open('plants.pkl','rb'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '?').lower()
foodish={n for n,i in items.items() if cat(n) in FOODCAT or 'foodValue' in i['j']}
crops=set()
for f in farm: crops|=set(f[4])
crops={c for c in crops if cat(c) in FOODCAT}
seeds={f[0] for f in farm}
byfile=collections.defaultdict(set)
for n in foodish|seeds:
    for p in refs.get(n,()):
        if p.startswith(('/items/generic/food','/items/generic/produce','/items/generic/meat','/items/generic/drinks','/items/generic/desserts','/objects/farmables','/items/generic/sides','/items/generic/entrees')): continue
        byfile[p].add(n)
groups=collections.defaultdict(list)
def grp(p):
    for pat,k in [(r'^/quests/generated','questgen'),(r'^/quests','quests'),(r'treasure','treasure'),(r'extractionlab|xenostation|centrifuge|liquidmixer|embalming|_recipes\.config','machine-recipes'),(r'/bees/','bees'),(r'farmable\.config|/monsters/farming|golemancer|farmbeast|/farmables/eggs','ranching'),(r'merchant|infinityexpress|/npcs/','merchants/npcs'),(r'cropshipper','cropshipper'),(r'researchTree','research'),(r'/biomes/','biomes'),(r'/species/|fr_diets|raceeffect','species/diets'),(r'/stats/','statuseffects'),(r'/codex','codex'),(r'/tenants/|colony','tenants'),(r'/monsters/','monsters'),(r'/interface/','interface'),(r'/dungeons/','dungeons'),(r'/objects/','objects'),(r'/items/','items'),(r'/tech/','tech')]:
        if re.search(pat,p): return k
    return 'other'
for p,ns in byfile.items(): groups[grp(p)].append((p,len(ns)))
for k,v in sorted(groups.items(),key=lambda kv:-len(kv[1])):
    v.sort(key=lambda x:-x[1])
    print(f"## {k}: {len(v)} files, {sum(x[1] for x in v)} refs")
    for p,c in v[:12]: print(f"     {c:4} {p}")
