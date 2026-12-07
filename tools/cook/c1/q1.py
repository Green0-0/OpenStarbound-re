import pickle, collections
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb'))
G={'craftingfood','platingtable','fermenter','distillery','winepress','mashingtun','coffee','coffeemachine','honeytable','fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','fushadowstore','burgerfoolfood','burgerfooldrink','burgerfool','honeyextractor','honeyjarrer','campfire','okeatoaster'}
def it(n): return items.get(n,{})
def cat(n): return (it(n).get('j',{}).get('category') or '-')
by=collections.defaultdict(list)
for r in recs:
  gs=set(r['groups'])&G
  for g in gs: by[g].append(r)
for g,l in sorted(by.items()):
  c=collections.Counter(cat(r['out']) for r in l)
  print(g,len(l),dict(c))
import sys
want=sys.argv[1:] 
for g in want:
  print('==',g)
  for r in sorted(by[g],key=lambda r:r['out']):
    print(' ',r['out'],cat(r['out']),it(r['out']).get('j',{}).get('foodValue'),r['path'],r['groups'],r['ins'][:4])
