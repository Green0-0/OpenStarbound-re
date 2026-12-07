import pickle, collections, json
files = pickle.load(open('db.pkl','rb'))
ITEM_EXT = ('.item','.consumable','.object','.activeitem','.matitem','.liqitem','.augment','.currency','.thrownitem','.instrument','.harvestingtool','.flashlight','.miningtool','.beamaxe','.tillingtool','.painttool','.wiretool','.inspectiontool','.legs','.chest','.head','.back','.codexitem','.unlock')
items = {}
for p,(o,j) in files.items():
    if p.endswith(ITEM_EXT) and isinstance(j, dict):
        n = j.get('itemName') or j.get('objectName')
        if n: items[n] = dict(path=p, origin=o, j=j)
pickle.dump(items, open('items.pkl','wb'))
cat = collections.Counter()
for n,i in items.items():
    cat[(i['j'].get('category') or '-').lower()] += 1
for c,k in cat.most_common(): print(k, c)
