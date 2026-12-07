import pickle, collections
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
recs=pickle.load(open('recipes.pkl','rb')); pools,farm=pickle.load(open('plants.pkl','rb'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '?').lower()
def path(n): return items.get(n,{}).get('path','?')
prods=set()
for f in farm: prods|=set(f[4])
COOKG={'craftingfood','platingtable','campfire','fermenter','distillery','winepress','mashingtun','coffee','coffeemachine','honeytable','honeyextractor'}
cook=[r for r in recs if set(r['groups'])&COOKG and cat(r['out']) in FOODCAT]
shops=[r for r in recs if set(r['groups'])&{'fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','fushadowstore'}]
print('cooking recipes:',len(cook),' shop recipes:',len(shops))
outs=collections.Counter(r['out'] for r in cook)
foodouts=set(outs)
cls=collections.Counter(); ex=collections.defaultdict(collections.Counter)
def classify(n):
    p=path(n)
    if n in ('money',): return 'pixels'
    if n in prods and cat(n)!='seed': return 'produce'
    if '/meat/' in p or n.startswith('raw') or 'meat' in n: return 'meat'
    if 'fish' in p or 'fish' in n: return 'fish'
    if n in foodouts: return 'intermediate'
    if '/bees/' in p or 'honey' in n or 'comb' in n: return 'bee'
    if n in('egg','milk','goldenegg','cheese','butter') or 'egg' in n or 'milk' in n: return 'animalproduct'
    if p.startswith('/items/liquids') or n.startswith('liquid') or n=='bottledwater': return 'liquid'
    if cat(n) in FOODCAT: return 'otherfood('+cat(n)+')'
    return 'nonfood:'+cat(n)
for r in cook:
    for n,c in r['ins']:
        k=classify(n); cls[k]+=1; ex[k][n]+=1
for k,v in cls.most_common():
    print(f"{v:5} {k:30} distinct={len(ex[k])}: {', '.join(n for n,_ in ex[k].most_common(40))}")
# recipe stats
nin=[len(r['ins']) for r in cook]; print('ingredients per recipe hist', sorted(collections.Counter(nin).items()))
big=[(len(r['ins']),sum(c for _,c in r['ins']),r['out']) for r in cook]; big.sort(reverse=True); print('largest', big[:15])
pickle.dump(cook,open('cook.pkl','wb'))
