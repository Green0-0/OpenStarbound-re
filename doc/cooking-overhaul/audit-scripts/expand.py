import pickle,collections,json
items=pickle.load(open('items.pkl','rb')); cook=pickle.load(open('cook.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb'))
D=json.load(open('disposition.json'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '?').lower()
TYPE={}
for t,l in D['crops'].items():
    for c in l: TYPE[c]=t
for t,l in D['trees'].items():
    for c in l: TYPE[c]=t
for t,l in D['wild'].items():
    for c in l: TYPE[c]=t
MEAT=set(D['meat'])-{'meatchunk'}
KEEP_GENERIC={'milk','cheese','fubutter','egg','liquidmilk','bottledwater'}|set(D['bee_products'])
# recipe used to make an intermediate: first non-plating recipe
make={}
for r in cook:
    if 'platingtable' in r['groups'] and not set(r['groups'])&{'craftingfood','campfire'}: continue
    make.setdefault(r['out'],[]).append(r)
def expand(n,c,depth=0,stack=()):
    """returns Counter of base ingredient -> count"""
    out=collections.Counter()
    if n in TYPE or n in MEAT or n in KEEP_GENERIC or n not in make or depth>6 or n in stack:
        out[n]+=c; return out
    r=make[n][0]
    per=c/ r['count']
    for i,k in r['ins']:
        out+=expand(i,k*per,depth+1,stack+(n,))
    return out
rows=[]
for r in cook:
    if 'platingtable' in r['groups'] and not set(r['groups'])&{'craftingfood','campfire'}: continue
    if 'campfire' in r['groups']: continue
    base=collections.Counter()
    for i,k in r['ins']: base+=expand(i,k)
    j=items.get(r['out'],{}).get('j',{})
    eff=[e if isinstance(e,str) else e.get('effect') for e in (j.get('effects') or [[]])[0]]
    rows.append(dict(out=r['out'],count=r['count'],groups=[g for g in r['groups'] if g in('craftingfood','fermenter','distillery','winepress','mashingtun','coffee','coffeemachine','honeytable','honeyextractor')],
        raw=r['ins'],base={k:round(v,2) for k,v in base.items()},fv=j.get('foodValue'),rarity=(j.get('rarity') or '').lower(),effects=eff,price=j.get('price'),name=j.get('shortdescription','')))
pickle.dump((rows,TYPE,MEAT,KEEP_GENERIC),open('expanded.pkl','wb'))
print(len(rows))
