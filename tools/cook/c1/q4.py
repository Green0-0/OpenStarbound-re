import pickle, collections, json
items=pickle.load(open('items.pkl','rb')); recs=pickle.load(open('recipes.pkl','rb'))
D=json.load(open('/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/doc/cooking-overhaul/disposition.json'))
REM=set(D['removed_cooked_foods'])
known=REM|set(D['campfire_kept'])|set(D['meat'])|set(D['animal_products'])|set(D['bee_products'])|set(D['effect_plants_kept'])
crops=set(x for v in D['crops'].values() for x in v)|set(x for v in D['trees'].values() for x in v)|set(x for v in D['wild'].values() for x in v)
known|=crops
FOOD={'food','preparedfood','drink','cookingingredient'}
for r in recs:
  o=r['out']; j=items.get(o,{}).get('j',{})
  isf=(j.get('category') or '').lower() in FOOD or 'foodValue' in j
  if isf and o not in known:
    print(o,j.get('category'),j.get('foodValue'),r['path'],r['groups'][:3],r['ins'][:3])
