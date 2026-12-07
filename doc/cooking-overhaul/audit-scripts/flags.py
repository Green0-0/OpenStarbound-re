import pickle,collections,json
items=pickle.load(open('items.pkl','rb'))
rows,TYPE,MEAT,GEN=pickle.load(open('expanded.pkl','rb'))
def cat(n): return (items.get(n,{}).get('j',{}).get('category') or '?').lower()
FOODCAT={'food','preparedfood','drink','cookingingredient'}
def kind(n):
    if n in TYPE: return 'plant:'+TYPE[n]
    if n in MEAT: return 'meat'
    if n in GEN: return 'generic'
    if n.startswith('liquid') or n in('bottle',): return 'liquid/bottle'
    if cat(n) in FOODCAT: return 'otherfood'
    return 'nonfood:'+cat(n)
for r in rows:
    r['kinds']={n:kind(n) for n in r['base']}
    r['total']=sum(r['base'].values())
    r['planetable']=[n for n,k in r['kinds'].items() if k.startswith('plant') or k=='meat']
pickle.dump(rows,open('rows.pkl','wb'))
fmt=lambda r: f"{r['out']:24} x{r['count']} fv={r['fv']!s:5} {r['rarity']:9} base={dict(r['base'])}"
print('=== A. biggest after squashing (total items >= 10 or distinct >= 6)')
for r in sorted(rows,key=lambda r:-r['total']):
    if r['total']>=10 or len(r['base'])>=6: print('  ',fmt(r))
print('=== B. nonfood / exotic inputs')
c=collections.Counter()
for r in rows:
    nf={n:v for n,v in r['base'].items() if r['kinds'][n].startswith('nonfood') or r['kinds'][n] in('otherfood',) or (r['kinds'][n]=='liquid/bottle' and n not in('liquidwater','bottle'))}
    if nf: print('  ',r['out'],nf)
