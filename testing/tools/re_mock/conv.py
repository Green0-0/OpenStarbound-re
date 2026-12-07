import sys, os, json
R="/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re"
sys.path.insert(0, R+"/testing")
from sbtest_py import sbjson
def lua(v, ind=0):
    if v is None: return "nil"
    if isinstance(v,bool): return "true" if v else "false"
    if isinstance(v,(int,float)): return repr(v)
    if isinstance(v,str): return json.dumps(v)
    if isinstance(v,list): return "{"+",".join(lua(x) for x in v)+"}"
    if isinstance(v,dict): return "{"+",".join("[%s]=%s"%(json.dumps(k),lua(x)) for k,x in v.items())+"}"
    raise Exception(type(v))
out=["return {"]
base=R+"/assets/re"
for d,_,fs in os.walk(base):
    for f in fs:
        if f.endswith((".config",".retrait",".activeitem",".projectile",".tooltip",".frames")):
            p=os.path.join(d,f)
            r=sbjson.parse_bytes(open(p,"rb").read())
            v=r[0] if isinstance(r,tuple) else r
            out.append("[%s]=%s,"%(json.dumps(p[len(base):]),lua(v)))
# cooking overhaul source (assets/cook): its own files, never shadowing an assets/re path
cook=R+"/assets/cook"
seen=set(l.split("]=")[0] for l in out[1:])
for d,_,fs in os.walk(cook):
    for f in fs:
        if f.endswith((".config",".retrait",".activeitem",".projectile",".statuseffect")):
            p=os.path.join(d,f)
            k=json.dumps(p[len(cook):])
            if "["+k in seen: continue
            try:
                r=sbjson.parse_bytes(open(p,"rb").read())
                v=r[0] if isinstance(r,tuple) else r
                out.append("[%s]=%s,"%(k,lua(v)))
            except Exception as e:
                print("skip", p, e)
out.append("}")
open("assets.lua","w").write("\n".join(out))
