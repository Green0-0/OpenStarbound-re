import sys, os, pickle, copy, json
sys.path.insert(0, '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/testing')
from sbtest_py import sbjson
ROOTS = [('vanilla','/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla'),
         ('fu','/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-fu')]
SKIP_EXT = {'.png','.ogg','.wav','.lua','.frag','.vert','.ttf','.otf','.txt','.tiled-project','.tsx','.abc','.md','.aseprite','.ase','.gpl','.psd','.db','.zip','.jpg','.py','.bak','.gif','.pdn','.xcf','.webm','.ini'}
files = {}   # path -> (origin, json)
patches = [] # (path, json)
errors = []
def ptr(path):
    if path in ('', '/'): return []
    return [p.replace('~1','/').replace('~0','~') for p in path.split('/')[1:]]
def get(doc, parts):
    for p in parts:
        doc = doc[int(p)] if isinstance(doc, list) else doc[p]
    return doc
def apply_op(doc, op):
    o = op['op']; parts = ptr(op['path'])
    if o == 'test':
        try: v = get(doc, parts); exists = True
        except Exception: exists = False; v=None
        inv = op.get('inverse', False)
        if 'value' in op: ok = exists and v == op['value']
        else: ok = exists
        if inv: ok = not ok
        if not ok: raise KeyError('test')
        return doc
    if o in ('add','replace'):
        val = copy.deepcopy(op['value'])
        if not parts: return val
        parent = get(doc, parts[:-1]); k = parts[-1]
        if isinstance(parent, list):
            if k == '-': parent.append(val)
            elif o == 'add': parent.insert(int(k), val)
            else: parent[int(k)] = val
        else:
            if o == 'replace' and k not in parent: raise KeyError(k)
            parent[k] = val
        return doc
    if o == 'remove':
        parent = get(doc, parts[:-1]); k = parts[-1]
        if isinstance(parent, list): del parent[int(k)]
        else: del parent[k]
        return doc
    if o in ('move','copy'):
        v = copy.deepcopy(get(doc, ptr(op['from'])))
        if o == 'move': doc = apply_op(doc, {'op':'remove','path':op['from']})
        return apply_op(doc, {'op':'add','path':op['path'],'value':v})
    return doc
def apply_patch(doc, patch):
    if isinstance(patch, list) and patch and isinstance(patch[0], list):
        for ps in patch: doc = apply_patch(doc, ps)
        return doc
    if not isinstance(patch, list): return doc
    trial = copy.deepcopy(doc)
    try:
        for op in patch: trial = apply_op(trial, op)
        return trial
    except Exception:
        return doc
for origin, root in ROOTS:
    for dp, dn, fn in os.walk(root):
        for f in fn:
            ext = os.path.splitext(f)[1].lower()
            if ext in SKIP_EXT: continue
            full = os.path.join(dp, f); rel = '/' + os.path.relpath(full, root)
            try:
                data = open(full,'rb').read()
                if len(data) > 20_000_000: continue
                j = sbjson.parse_bytes(data)[0]
            except Exception as e:
                errors.append((rel, str(e)[:80])); continue
            if f.endswith('.patch'): patches.append((origin, rel[:-6], j))
            else: files[rel] = (origin, j)
for origin, target, p in patches:
    if target in files:
        o, d = files[target]
        files[target] = (o if o=='fu' else o+'+fupatch' if origin=='fu' else o, apply_patch(d, p))
pickle.dump(files, open('/tmp/claude-1000/s/368780764203/scratchpad/audit/db.pkl','wb'))
print(len(files), 'files', len(patches), 'patches', len(errors), 'errors')
for e in errors[:15]: print(e)
