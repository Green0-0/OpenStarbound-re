"""Tier 0: static checks of loose asset sources (no engine needed, except optional check-lua).

* every JSON-family file parses with the engine's dialect (sbjson)
* .patch / .patchN / .patchlist files are structurally valid JSON patches
* patch targets exist (when the unpacked vanilla cache is available)
* Lua syntax: `sbtest_tool check-lua` when built, else `luac5.4 -p` as an approximation
* scenario `--!` headers, profiles.json, impact.json, visual.json
"""
import concurrent.futures as cf
import os
import re
import shutil
import subprocess

from . import sbjson, scenarios, util, procrun
from .results import CaseResult, TierResult

# Surveyed from the unpacked vanilla assets (22k JSON files) + assets/opensb. Every one of
# these is read through Assets::json() / readJson().
JSON_EXTS = set("""
frames json object recipe animation monsterpart projectile config monstertype particle item head
npctype behavior activeitem dungeon statuseffect consumable material matitem chest legs effectsource
modularstem codex questtemplate tenant grass biome modularfoliage damage weaponability bush cinematic
back monsterskill structure augment matmod parallax achievement thrownitem terrain nodes stagehand
instrument tooltip itemdescription treasurepools dance weather cursor vehicle monstercolors bossability
miningtool event tech weaponcolors unlock liquid functions species partparams radiomessages liqitem
aimission collection namesource combofinisher spawntypes flashlight inspectiontool beamaxe currency
ridgeblocks macros configfunctions 2functions tillingtool harvestingtool wiretool painttool
particlesource treasurechests behavior-project sbvn binds disabled objectdisabled
""".split())
NON_JSON_EXTS = set("png ogg wav ttf otf woff woff2 lua ase aseprite xb1 txt md vert frag glsl ps "
                    "jpg jpeg bmp gif abc pak tmx tsx psd xcf zip db mp3 flac".split())
PATCH_RX = re.compile(r"\.patch\d?$", re.I)
PATCH_OPS = {"test", "remove", "add", "replace", "move", "copy", "merge"}
OP_KEYS = {"op", "path", "value", "from", "search", "inverse"}
NEEDS_VALUE = {"add", "replace", "merge"}
NEEDS_FROM = {"move", "copy"}
VANILLA_CACHE_REL = os.path.join(".cache", "unpacked-vanilla")


def classify(name):
    low = name.lower()
    if low.endswith(".patch.lua"):
        return "lua"
    if PATCH_RX.search(low):
        return "patch"
    if low.endswith(".patchlist"):
        return "patchlist"
    if low in ("_metadata", ".metadata"):
        return "json"
    ext = os.path.splitext(low)[1].lstrip(".")
    if ext == "lua":
        return "lua"
    if ext in JSON_EXTS:
        return "json"
    if ext in NON_JSON_EXTS or not ext:
        return None
    return "sniff"  # unknown extension: parse if it looks like JSON


def source_roots(ctx, extra=()):
    """(label, dir) asset source roots to lint."""
    roots = [("opensb", os.path.join(ctx.repo, "assets", "opensb")),
             ("sbtest", os.path.join(ctx.repo, "testing", "assets"))]
    seen = set()
    for pname in ctx.profiles:
        for d in ctx.profile_list("lintDirs", pname):
            seen.add(d)
    for d in list(seen) + list(extra):
        d = os.path.abspath(d)
        if not os.path.isdir(d):
            continue
        has_meta = any(os.path.exists(os.path.join(d, m)) for m in ("_metadata", ".metadata"))
        subs = [os.path.join(d, s) for s in sorted(os.listdir(d))
                if os.path.isdir(os.path.join(d, s)) and
                any(os.path.exists(os.path.join(d, s, m)) for m in ("_metadata", ".metadata"))]
        if not has_meta and subs:
            roots += [(os.path.basename(s), s) for s in subs]
        else:
            roots.append((os.path.basename(d.rstrip("/")), d))
    return [(l, d) for l, d in roots if os.path.isdir(d)]


# --- patch validation -------------------------------------------------------------------

def _pointer_problem(p):
    if not isinstance(p, str):
        return "must be a string"
    if p == "":
        return None
    if not p.startswith("/"):
        return "JSON pointer must start with '/' (got %r)" % p
    if re.search(r"~(?![01])", p):
        return "invalid '~' escape in JSON pointer %r (use ~0 or ~1)" % p
    return None


def validate_patch(data, where="patch"):
    """-> (errors, warnings). Mirrors Assets::checkPatchArray + JsonPatching::applyOperation."""
    errors, warnings = [], []
    if isinstance(data, dict):
        return errors, warnings  # object patch = merge (jsonMergeNulling)
    if not isinstance(data, list):
        return ["patch must be an array of operations (or an object merge), got %s" % type(data).__name__], warnings

    def walk(arr, loc):
        for i, op in enumerate(arr):
            here = "%s[%d]" % (loc, i)
            if isinstance(op, list):
                walk(op, here)
            elif isinstance(op, str):
                continue  # external reference asset for following ops
            elif isinstance(op, dict):
                name = op.get("op")
                if not isinstance(name, str):
                    errors.append("%s: missing string 'op'" % here)
                    continue
                if name not in PATCH_OPS:
                    errors.append("%s: invalid op '%s' (valid: %s)" % (here, name, ", ".join(sorted(PATCH_OPS))))
                    continue
                if "path" not in op:
                    errors.append("%s: op '%s' has no 'path'" % (here, name))
                else:
                    prob = _pointer_problem(op["path"])
                    if prob:
                        errors.append("%s: path %s" % (here, prob))
                if name in NEEDS_VALUE and "value" not in op:
                    errors.append("%s: op '%s' needs 'value'" % (here, name))
                if name in NEEDS_FROM:
                    if "from" not in op:
                        errors.append("%s: op '%s' needs 'from'" % (here, name))
                    else:
                        prob = _pointer_problem(op["from"])
                        if prob:
                            errors.append("%s: from %s" % (here, prob))
                if "inverse" in op and not isinstance(op["inverse"], bool):
                    errors.append("%s: 'inverse' must be a boolean" % here)
                if "inverse" in op and name != "test":
                    warnings.append("%s: 'inverse' only has an effect on 'test' ops" % here)
                unknown = set(op) - OP_KEYS
                if unknown:
                    warnings.append("%s: unknown keys %s (ignored by the engine)" % (here, ", ".join(sorted(unknown))))
            else:
                errors.append("%s: Patch data is wrong type: %s" % (here, type(op).__name__))
    walk(data, where)
    return errors, warnings


def validate_patchlist(data):
    errors = []
    if not isinstance(data, list):
        return ["patchlist must be an array of {paths, patches} objects"], []
    warnings = []
    for i, entry in enumerate(data):
        if not isinstance(entry, dict):
            errors.append("[%d]: must be an object" % i)
            continue
        if not isinstance(entry.get("paths"), list):
            errors.append("[%d]: 'paths' must be an array of asset paths" % i)
        if not isinstance(entry.get("patches"), list):
            errors.append("[%d]: 'patches' must be an array" % i)
            continue
        for j, p in enumerate(entry["patches"]):
            if isinstance(p, str):
                continue
            e, w = validate_patch(p, "[%d].patches[%d]" % (i, j))
            errors += e
            warnings += w
    return errors, warnings


# --- per file ------------------------------------------------------------------------------

def check_file(path, kind):
    """-> dict(kind, errors[], warnings[]) for one file."""
    res = {"kind": kind, "errors": [], "warnings": []}
    try:
        with open(path, "rb") as f:
            data = f.read()
    except OSError as e:
        res["errors"].append("unreadable: %s" % e)
        return res
    if kind == "sniff":
        head = data.lstrip(b"\xef\xbb\xbf \t\r\n")[:1]
        if head not in (b"{", b"["):
            return None
    if not data.strip(b" \t\r\n\xef\xbb\xbf"):
        res["warnings"].append("empty file: the engine cannot parse it (fine only if nothing reads it)")
        return res
    try:
        value, warns = sbjson.parse_bytes(data)
        res["warnings"] += warns
    except sbjson.JsonError as e:
        msg = str(e)
        if kind == "sniff":
            res["warnings"].append("unknown extension looks like JSON but does not parse: %s" % msg)
        else:
            res["errors"].append("json: %s" % msg)
            res["line"] = e.line
        return res
    if data.startswith(b"\xef\xbb\xbf"):
        res["warnings"].append("UTF-8 BOM (accepted by the engine, but avoid)")
    if kind == "patch":
        e, w = validate_patch(value)
        res["errors"] += ["patch: " + x for x in e]
        res["warnings"] += ["patch: " + x for x in w]
    elif kind == "patchlist":
        e, w = validate_patchlist(value)
        res["errors"] += ["patchlist: " + x for x in e]
        res["warnings"] += ["patchlist: " + x for x in w]
    return res


def patch_target(asset_path):
    low = asset_path.lower()
    if low.endswith(".patch.lua"):
        return asset_path[:-len(".patch.lua")]
    m = PATCH_RX.search(asset_path)
    if m:
        return asset_path[:m.start()]
    return None


# --- Lua ---------------------------------------------------------------------------------------

def lua_with_luac(files, jobs):
    luac = shutil.which("luac5.4") or shutil.which("luac5.3")
    if not luac:
        return None, "no luac5.4/luac5.3 on PATH"
    problems = {}

    def one(p):
        r = subprocess.run([luac, "-p", p], capture_output=True, text=True)
        if r.returncode != 0:
            msg = (r.stderr or r.stdout).strip().replace(luac + ": ", "")
            return p, msg
        return p, None

    with cf.ThreadPoolExecutor(max_workers=max(2, jobs)) as ex:
        for p, msg in ex.map(one, files):
            if msg:
                problems[p] = msg
    return problems, os.path.basename(luac)


def lua_with_tool(ctx, tier, prefix=None):
    """sbtest_tool check-lua; tolerant reader of its JSON (list or {errors|failures|results})."""
    tool = ctx.binary("sbtest_tool")
    out_dir = ctx.case_dir("static", "check-lua")
    boot = ctx.bootconfig(out_dir)
    jpath = os.path.join(out_dir, "check-lua.json")
    cmd = [tool, "check-lua", "-bootconfig", boot, "--json", jpath]
    if prefix:
        cmd += ["--prefix", prefix]
    proc = procrun.run(cmd, cwd=ctx.dist, timeout=300 * ctx.timeout_scale, env={"SBTEST": "1"},
                       output_path=os.path.join(out_dir, "stdout.txt"))
    data = util.read_json(jpath)
    case = CaseResult("static", "lua (sbtest_tool check-lua)", "pass", outDir=out_dir,
                      wallSeconds=round(proc.wall, 2),
                      rerun="%s static --only lua" % ctx.sbtest_cmd())
    if data is None:
        case.status = "crash" if proc.crashed else "error"
        case.error = "check-lua produced no JSON (%s)" % proc.describe()
        case.extra["logTail"] = util.tail_file(os.path.join(out_dir, "stdout.txt"), 30)
        return case
    items = data
    if isinstance(data, dict):
        items = data.get("errors") or data.get("failures") or data.get("results") or []
        if "checked" in data:
            case.notes.append("checked %s Lua files" % data["checked"])
    for it in items:
        if isinstance(it, dict):
            if it.get("ok", False) is True:
                continue
            path = it.get("path") or it.get("file") or it.get("name") or "?"
            msg = it.get("error") or it.get("msg") or it.get("message") or ""
        else:
            path, msg = str(it), ""
        case.checks.append({"name": "lua_syntax", "ok": False, "msg": "%s: %s" % (path, msg), "path": path})
    if case.checks:
        case.status = "fail"
    elif proc.returncode not in (0,) and not proc.crashed:
        pass
    elif proc.crashed:
        case.status = "crash"
        case.error = proc.describe()
    return case


# --- tier ---------------------------------------------------------------------------------------

def run(ctx, extra_dirs=(), only=None, max_warnings=60):
    tier = TierResult("static", "Tier 0: static lint")
    jobs = os.cpu_count() or 4
    roots = source_roots(ctx, extra_dirs)
    tier.notes.append("sources: " + ", ".join("%s=%s" % (l, d) for l, d in roots))
    files = []  # (root_label, root_dir, path, asset_path, kind)
    lua_files = []
    for label, root in roots:
        for dp, dn, fn in os.walk(root, followlinks=False):
            dn[:] = [d for d in dn if not d.startswith(".git")]
            for f in fn:
                p = os.path.join(dp, f)
                kind = classify(f)
                if kind is None:
                    continue
                apath = "/" + os.path.relpath(p, root).replace(os.sep, "/")
                if kind == "lua":
                    lua_files.append(p)
                    continue
                files.append((label, root, p, apath, kind))

    want = lambda k: (not only) or k in only
    known_paths = set()
    vanilla = os.path.join(ctx.workspace, VANILLA_CACHE_REL)
    have_vanilla = os.path.isdir(vanilla)

    if want("json"):
        counts = {"json": 0, "patch": 0, "patchlist": 0, "sniff": 0}
        bad = 0
        warn_lines = []
        with cf.ThreadPoolExecutor(max_workers=min(8, jobs)) as ex:
            results = list(ex.map(lambda t: check_file(t[2], t[4]), files))
        for (label, root, p, apath, kind), res in zip(files, results):
            if res is None:
                continue
            counts[kind] = counts.get(kind, 0) + 1
            known_paths.add(apath.lower())
            if kind in ("patch",) and have_vanilla:
                target = patch_target(apath)
                if target and not _target_exists(target, vanilla, roots):
                    res["warnings"].append("patch target %s not found in vanilla or linted sources "
                                           "(the engine silently ignores this patch)" % target)
            rel = os.path.relpath(p, ctx.repo) if p.startswith(ctx.repo) else p
            if res["errors"]:
                bad += 1
                c = tier.add(CaseResult("static", "%s:%s" % (label, apath), "fail",
                                        rerun="%s static" % ctx.sbtest_cmd()))
                c.extra["file"] = rel
                c.checks = [{"name": "json" if not m.startswith("patch") else "patch", "ok": False, "msg": m}
                            for m in res["errors"]]
                c.error = res["errors"][0] + " (%s)" % rel
            for w in res["warnings"]:
                warn_lines.append("%s: %s" % (rel, w))
        total = sum(counts.values())
        pc = CaseResult("static", "json+patch lint", "pass" if not bad else "fail")
        pc.metrics = dict(counts, files=total, failedFiles=bad, warnings=len(warn_lines))
        pc.notes = warn_lines[:max_warnings] + (["... %d more warnings" % (len(warn_lines) - max_warnings)]
                                                  if len(warn_lines) > max_warnings else [])
        if bad:
            pc.status = "fail"
            pc.error = "%d of %d files failed (each listed as its own case)" % (bad, total)
        tier.add(pc)
        if not have_vanilla:
            tier.notes.append("patch target check skipped: no unpacked vanilla cache at %s" % vanilla)

    if want("lua"):
        if ctx.binary("sbtest_tool"):
            tier.add(lua_with_tool(ctx, tier))
        else:
            problems, how = lua_with_luac(lua_files, jobs)
            c = CaseResult("static", "lua syntax (%s fallback)" % (how if problems is not None else "none"), "pass")
            c.notes.append("sbtest_tool not built: Lua checked with %s -p (Lua 5.4 grammar, approximates the "
                           "engine's 5.3; no sandbox/require checks)" % how)
            if problems is None:
                c.status = "skip"
                c.error = how
            else:
                c.metrics = {"files": len(lua_files), "failed": len(problems)}
                for p, msg in sorted(problems.items()):
                    c.checks.append({"name": "lua_syntax", "ok": False, "msg": msg,
                                     "path": os.path.relpath(p, ctx.repo)})
                if problems:
                    c.status = "fail"
                    c.error = "%d Lua files have syntax errors" % len(problems)
            tier.add(c)
            tier.notes.append("NOTICE: sbtest_tool not found in %s; check-lua skipped, used luac fallback" % ctx.dist)

    if want("meta"):
        tier.add(_meta_checks(ctx))
    return tier.finish()


def _target_exists(target, vanilla, roots):
    if os.path.exists(os.path.join(vanilla, target.lstrip("/"))):
        return True
    for _, r in roots:
        if os.path.exists(os.path.join(r, target.lstrip("/"))):
            return True
    return False


def _meta_checks(ctx):
    c = CaseResult("static", "sbtest metadata (scenario headers, configs)", "pass")
    for name in ("profiles.json", "impact.json", "visual.json", os.path.join("baselines", "unit_known.json"),
                 os.path.join("baselines", "assets_known.json")):
        p = os.path.join(ctx.testing, name)
        if not os.path.exists(p):
            continue
        try:
            with open(p, "rb") as f:
                sbjson.parse_bytes(f.read())
        except sbjson.JsonError as e:
            c.checks.append({"name": "config_json", "ok": False, "msg": "testing/%s: %s" % (name, e)})
    scs = scenarios.discover(ctx)
    ids = {}
    for sc in scs:
        for prob in sc.problems:
            c.checks.append({"name": "scenario_header", "ok": False, "msg": "%s: %s" % (sc.id, prob)})
        ids.setdefault(sc.id, 0)
    c.metrics = {"scenarios": len(scs)}
    if c.checks:
        c.status = "fail"
        c.error = c.checks[0]["msg"]
    return c
