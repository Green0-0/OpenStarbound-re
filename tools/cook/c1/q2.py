import pickle, collections, json
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb'))
D=json.load(open('/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/doc/cooking-overhaul/disposition.json'))
REM=set(D['removed_cooked_foods'])
keepsets={k:set(D[k]) for k in ['campfire_kept','meat','animal_products','bee_products','effect_plants_kept','uncategorised_food']}
crops=set(x for v in D['crops'].values() for x in v)|set(x for v in D['trees'].values() for x in v)|set(x for v in D['wild'].values() for x in v)
G={'craftingfood','platingtable','fermenter','distillery','winepress','mashingtun','coffee','coffeemachine','honeytable','fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','fushadowstore','burgerfoolfood','burgerfooldrink','okeatoaster'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '-')
out=collections.defaultdict(list)
for r in recs:
  if not set(r['groups'])&G: continue
  o=r['out']
  if o in REM: out['REM'].append(r)
  else:
    k=[k for k,s in keepsets.items() if o in s]
    k=k[0] if k else ('crop' if o in crops else 'other:'+cat(o))
    out[k].append(r)
for k,l in out.items():
  print('==',k,len(l))
  if k!='REM':
    for r in l: print('   ',r['out'],r['path'],[g for g in r['groups'] if g in G],r['ins'][:3])
# recs outside G that output REM items
print('== REM outputs outside G')
for r in recs:
  if r['out'] in REM and not set(r['groups'])&G: print('   ',r['out'],r['path'],r['groups'],r['ins'][:3])
