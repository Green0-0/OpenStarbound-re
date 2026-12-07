import pickle, collections, json
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
FG={'craftingfood','campfire','platingtable','food','mains','snacks','drinks','alcohol','desserts','ale','sides','condiments','distillery','fermenter','winepress','mashingtun','coffee','coffeemachine','honeyextractor','honeytable','okeatoaster','fufoodstore','fufoodshopfloran','fustarbucks','fuburgerfool','fushadowstore','burgerfoolfood','burgerfooldrink'}
def walk(j):
    if isinstance(j,dict):
        for k,v in j.items():
            if k=='filter' and isinstance(v,list): yield v
            yield from walk(v)
    elif isinstance(j,list):
        for v in j: yield from walk(v)
res=collections.defaultdict(set)
for n,i in items.items():
    j=i['j']
    for f in walk(j):
        hit=set(x for x in f if isinstance(x,str)) & FG
        if hit: res[n]|=hit
# also interface configs referenced by path
for p,(o,j) in files.items():
    if p.endswith(('.config','.object')) and p.startswith('/interface'):
        for f in walk(j):
            hit=set(x for x in f if isinstance(x,str)) & FG
            if hit: res['IFACE '+p]|=hit
for n in sorted(res):
    i=items.get(n); print(n, (i['j'].get('shortdescription','') if i else ''), '|', i['j'].get('interactAction','') if i else '', sorted(res[n]))
