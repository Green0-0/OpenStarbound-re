import pickle,collections,json
items=pickle.load(open('items.pkl','rb')); cook=pickle.load(open('cook.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb')); pools,farm=pickle.load(open('plants.pkl','rb'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '?').lower()
CROP={'starch':['wheat','rice','corn','potato','currentcorn','dunestalk'],
 'fruit':['banana','grapes','kiwi','pineapple','avesmingo','pussplum','neonmelon','oculemon','kadavancactus','solusberry','plasmango','phasefruit','thornfruit','fusnowberry','varanberry'],
 'vegetable':['carrot','tomato','automato','beakseed','feathercrown','toxictop','wartweed','dirturchin','boneboo','coralcreep','reefpod','diodia','boltbulb','eggshoot','violiroot','leafshell','whitespineshell'],
 'legume':['pearlpea','bolbohn'],
 'spice':['chili','cinnamon','avikanspices','mint'],
 'sweetener':['sugar','cocoa'],
 'brewing':['coffeebeans','hops'],
 'fungus':['shroom']}
TREE={'fruit':['redapple','cherry','peach','pear','orange','alienfruit','coconut'],'nut':['tearnut']}
WILD={'vegetable':['kelp','cacti']}
crops={c for l in CROP.values() for c in l}
campfire={r['out'] for r in recs if 'campfire' in r['groups']}
allfood={n for n,i in items.items() if cat(n) in FOODCAT or 'foodValue' in i['j']}
cookouts={r['out'] for r in cook}
shop={r['out'] for r in recs if set(r['groups'])&{'fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','fushadowstore'}}
prods=set()
for f in farm: prods|=set(f[4])
treeall={c for l in TREE.values() for c in l}|{c for l in WILD.values() for c in l}
meat={'alienmeat','rawpoultry','rawbacon','rawham','rawribmeat','rawtentacle','rawfish','fulobster','fupest','meatchunk'}
animal={'egg','milk','cheese','fubutter','liquidmilk','milkcarton'}
bee={n for n in allfood if items[n]['path'].startswith('/bees/') or 'honeyjar' in n or '/honeyextractor/' in items[n]['path']}
effectplants={p for p in prods if p in allfood and p not in crops and p not in meat}
removed=(cookouts|shop)-campfire-crops-treeall-meat-animal-bee
other=allfood-removed-campfire-crops-treeall-meat-animal-bee-effectplants
out=dict(crops=CROP,trees=TREE,wild=WILD,campfire_kept=sorted(campfire),meat=sorted(meat),animal_products=sorted(animal),bee_products=sorted(bee),
 effect_plants_kept=sorted(effectplants),removed_cooked_foods=sorted(removed),uncategorised_food=sorted(other))
json.dump(out,open('disposition.json','w'),indent=1)
for k,v in out.items(): print(k, sum(len(x) for x in v.values()) if isinstance(v,dict) else len(v))
print('uncategorised:', ' '.join(sorted(other)))
