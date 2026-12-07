import pickle, json, collections
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb'))
D=json.load(open('/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/doc/cooking-overhaul/disposition.json'))
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def J(n): return items.get(n,{}).get('j',{})
def foodtype(n):
  j=J(n); return (j.get('category') or '').lower() in FOODCAT or 'foodValue' in j
CROPS=set(x for v in D['crops'].values() for x in v)|set(x for v in D['trees'].values() for x in v)|set(x for v in D['wild'].values() for x in v)
KEEP_EXCEPT={'bottledwater','slew','caramel','chocolate','blizzberry','capriole','crystalplantedible','darklightblossom','itahead','lumivine','vashtaclaw','zathitails'}
EXTRA={'malt','darkmalt','wheatsprout','soakedwheat'}
REMOVED=set(n for n in D['removed_cooked_foods'] if foodtype(n))-KEEP_EXCEPT|EXTRA
SHOPS={'fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','burgerfoolfood','burgerfooldrink','burgerfool'}
CAMPFIRE_KEPT=set(D['campfire_kept'])-EXTRA
neut=[]; decor=[]; 
for r in recs:
  o=r['out']; ins=[i[0] for i in r['ins']]; gs=set(r['groups'])
  why=None
  if o in REMOVED: why='removed food'
  elif gs&SHOPS and foodtype(o): why='food shop'
  elif 'platingtable' in gs and o in CROPS and any(i.endswith('basket') for i in ins): why='basket->crop'
  elif o=='liquidbeer': why='brewing liquid'
  if why: neut.append((r,why)); continue
  if 'platingtable' in gs and any(i in REMOVED for i in ins): decor.append(r)
if __name__=='__main__':
  print(len(REMOVED),'removed items;',len(neut),'neutralised recipes;',len(decor),'decor recipes')
  print(collections.Counter(w for _,w in neut))
  npaths=set(r['path'] for r,_ in neut)|set(r['path'] for r in decor)
  print('== other recipes consuming removed foods')
  for r in recs:
    if r['path'] in npaths: continue
    bad=[i for i in r['ins'] if i[0] in REMOVED]
    if bad: print('  ',r['out'],r['path'],r['groups'][:3],bad)
