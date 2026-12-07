import pickle, collections
files=pickle.load(open('db.pkl','rb')); items=pickle.load(open('items.pkl','rb'))
recs=[]
for p,(o,j) in files.items():
    if p.endswith('.recipe') and isinstance(j,dict) and 'output' in j:
        out=j['output']; on=out.get('item') or out.get('name') if isinstance(out,dict) else out[0]
        cnt=out.get('count',1) if isinstance(out,dict) else 1
        ins=[]
        for e in j.get('input',[]):
            if isinstance(e,dict): ins.append((e.get('item') or e.get('name'), e.get('count',1)))
            else: ins.append((e[0], e[1] if len(e)>1 else 1))
        recs.append(dict(path=p,origin=o,out=on,count=cnt,ins=ins,groups=j.get('groups',[]),dur=j.get('duration')))
pickle.dump(recs,open('recipes.pkl','wb'))
g=collections.Counter()
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '-').lower()
for r in recs:
    if cat(r['out']) in FOODCAT:
        for x in r['groups']: g[x]+=1
print(len(recs),'recipes; groups on food-output recipes:')
for k,v in g.most_common(60): print(' ',v,k)
