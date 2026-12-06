"""`sbtest changed`: git diff (worktree-aware) + testing/impact.json -> tiers and tags."""
import os
import subprocess

from . import util

TIER_ORDER = ["static", "selftest", "unit", "assets", "sim", "client", "perf", "mp"]
SCENARIO_PREFIX = "testing/assets/sbtest/scenarios/"


def git(repo, *args):
    r = subprocess.run(["git", "-C", repo] + list(args), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("git %s failed: %s" % (" ".join(args), r.stderr.strip()))
    return r.stdout


def default_base(repo):
    """merge-base of HEAD with main (local main, then origin/main, then master); else HEAD."""
    for ref in ("main", "origin/main", "master", "origin/master"):
        try:
            return git(repo, "merge-base", "HEAD", ref).strip(), ref
        except RuntimeError:
            continue
    return "HEAD", "HEAD"


def changed_files(repo, base=None):
    """Files changed vs base: committed since base + staged + unstaged + untracked."""
    if base:
        base_sha, label = git(repo, "rev-parse", base).strip(), base
    else:
        base_sha, label = default_base(repo)
    files = set()
    files.update(git(repo, "diff", "--name-only", base_sha).split("\n"))       # base..worktree (incl. staged)
    files.update(git(repo, "ls-files", "--others", "--exclude-standard").split("\n"))
    files.discard("")
    return sorted(files), label, base_sha


def load_rules(ctx):
    data = util.read_json(os.path.join(ctx.testing, "impact.json"))
    if not data:
        raise RuntimeError("testing/impact.json missing or invalid")
    return data


def _tags_of(rule):
    t = rule.get("tags")
    if t is None:
        return {}
    if isinstance(t, list):  # list form applies to every scenario tier
        return {k: list(t) for k in ("sim", "client", "perf", "mp")}
    return t


def plan(files, data):
    """-> dict(tiers={tier: [reasons]}, tags={tier: set}, scenarios=[ids], files=[{file, rules}])"""
    tiers = {"static": ["always"]}
    tags = {}
    scenario_ids = []
    per_file = []
    for f in files:
        matched = []
        if f.startswith(SCENARIO_PREFIX) and f.endswith(".lua"):
            sid = f[len(SCENARIO_PREFIX):-4]
            scenario_ids.append(sid)
            top = sid.split("/")[0]
            tiers.setdefault(top if top in ("sim", "client") else "sim", []).append("changed scenario %s" % sid)
            per_file.append({"file": f, "rules": ["changed scenario: run it directly (%s)" % sid]})
            continue
        for rule in data.get("rules", []):
            if any(util.path_matches(f, p) for p in rule.get("paths", [])):
                matched.append(rule)
        if not matched:
            matched = [dict(data.get("fallback", {}), fallback=True)]
        for rule in matched:
            why = rule.get("why", "")
            for t in rule.get("tiers", []):
                tiers.setdefault(t, []).append("%s (%s)" % (f, why))
            for t, tg in _tags_of(rule).items():
                tags.setdefault(t, set()).update(tg)
        per_file.append({"file": f, "rules": [("[fallback] " if r.get("fallback") else "") + r.get("why", "")
                                              + " -> " + ",".join(r.get("tiers", []) or ["static only"])
                                              for r in matched]})
    for t in ("sim", "client", "perf", "mp"):
        if t in tiers and not tags.get(t):
            tags[t] = {"smoke"} if t in ("sim", "client") else {"*"}
    for t, v in tags.items():
        if "*" in v:
            tags[t] = {"*"}
    ordered = {t: tiers[t] for t in TIER_ORDER if t in tiers}
    return {"tiers": ordered, "tags": {k: sorted(v) for k, v in tags.items() if k in ordered},
            "scenarios": sorted(set(scenario_ids)), "files": per_file}


def print_plan(p, label, out):
    out("changed files vs %s: %d" % (label, len(p["files"])))
    for pf in p["files"][:80]:
        out("  %s" % pf["file"])
        for r in pf["rules"]:
            out("      %s" % util.dim(r))
    if len(p["files"]) > 80:
        out("  ... %d more" % (len(p["files"]) - 80))
    out("plan:")
    for t, reasons in p["tiers"].items():
        tg = p["tags"].get(t)
        tag_txt = (" tags=" + ",".join(tg)) if tg else ""
        uniq = list(dict.fromkeys(reasons))
        out("  %-8s%s  <- %s%s" % (t, tag_txt, "; ".join(uniq[:3]), " (+%d more)" % (len(uniq) - 3) if len(uniq) > 3 else ""))
    if p["scenarios"]:
        out("  scenarios run directly: " + ", ".join(p["scenarios"]))
