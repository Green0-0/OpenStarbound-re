import pickle, collections, json
items=pickle.load(open('items.pkl','rb'))
D=json.load(open('/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/doc/cooking-overhaul/disposition.json'))
REM=D['removed_cooked_foods']
FOOD={'food','preparedfood','drink','cookingingredient'}
c=collections.Counter()
for n in REM:
  j=items.get(n,{}).get('j',{})
  cat=(j.get('category') or '-')
  isf= cat.lower() in FOOD or 'foodValue' in j
  c[(cat,isf)]+=1
  if not isf: print(n,cat,items.get(n,{}).get('path'))
print(c)
