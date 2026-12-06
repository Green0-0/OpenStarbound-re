"""Tolerant reading of `sbtest_tool validate-assets` output and baselines/assets_known.json.

Kept small and isolated on purpose: the exact formats are owned by the sim/tool side.
Identity of a failure = "kind:name" (name taken from name|id|path|asset|file); messages are
compared only for display, never for identity (they often contain volatile details).

Accepted report shapes: [items] | {"failures"|"errors"|"results"|"items": [items], ...}
  item: "kind:name" string | {"kind"|"type"|"category", "name"|"id"|"path"|"asset"|"file", "ok"?,
                             "error"|"message"|"msg"?}   (items with ok=true are ignored)
  a dict of {kind: [items]} (e.g. {"failures": {"items": [...]}}) is flattened with kind=key.
Accepted known-file shapes: same item forms, either a top-level list, {"known": [...]},
or {"<profile>": [...]} (profile-specific) / {"<profile>": {"known": [...]}}.
"""

LIST_KEYS = ("failures", "errors", "results", "items", "known")
NAME_KEYS = ("name", "id", "path", "asset", "file")
KIND_KEYS = ("kind", "type", "category")
MSG_KEYS = ("error", "message", "msg", "reason")


def _first(d, keys, default=""):
    for k in keys:
        if d.get(k) not in (None, ""):
            return d[k]
    return default


def _items(obj, kind=None):
    if isinstance(obj, list):
        for it in obj:
            if isinstance(it, str):
                k, _, n = it.partition(":") if ":" in it else ("", "", it)
                yield {"kind": k or kind or "", "name": n, "msg": ""}
            elif isinstance(it, dict):
                if it.get("ok") is True or it.get("status") in ("pass", "ok"):
                    continue
                yield {"kind": str(_first(it, KIND_KEYS, kind or "")), "name": str(_first(it, NAME_KEYS)),
                       "msg": str(_first(it, MSG_KEYS))}
    elif isinstance(obj, dict):
        for k in LIST_KEYS:
            if k in obj:
                yield from _items(obj[k], kind)
                return
        for k, v in obj.items():  # {kind: [items]}
            if isinstance(v, (list, dict)) and not k.startswith("_"):
                yield from _items(v, k)


def key(item):
    return "%s:%s" % (item.get("kind", ""), item.get("name", ""))


def read_report(data):
    """-> list of failure items from a validate-assets JSON report."""
    return list(_items(data))


def read_known(data, profile):
    if data is None:
        return set()
    if isinstance(data, dict) and profile in data:
        data = data[profile]
    elif isinstance(data, dict) and not any(k in data for k in LIST_KEYS):
        # profile-keyed file without this profile
        if all(isinstance(v, (list, dict)) for k, v in data.items() if not k.startswith("_")):
            return set()
    return {key(i) for i in _items(data)}


def diff(failures, known):
    """-> (new_failures, known_failures, fixed_keys)."""
    new = [f for f in failures if key(f) not in known]
    old = [f for f in failures if key(f) in known]
    fixed = sorted(known - {key(f) for f in failures})
    return new, old, fixed


def make_known(failures, profile, existing=None):
    """Baseline content for `sbtest baseline --assets` (keeps other profiles)."""
    out = dict(existing) if isinstance(existing, dict) and not any(k in existing for k in LIST_KEYS) else {}
    out[profile] = sorted({key(f): {"kind": f["kind"], "name": f["name"], "msg": f.get("msg", "")[:300]}
                           for f in failures}.values(), key=lambda d: (d["kind"], d["name"]))
    return out
