"""report.json, summary.md (written for an LLM reader: failures first) and console output."""
import json
import os
import time

from . import util
from .results import FAILING, TierResult, run_verdict

STATUS_WORD = {"pass": "PASS", "fail": "FAIL", "error": "ERROR", "timeout": "TIMEOUT", "crash": "CRASH",
               "skip": "SKIP", "known": "KNOWN", "new": "NEW", "missing": "MISSING", "empty": "EMPTY"}


def status_colored(s):
    w = STATUS_WORD.get(s, s.upper())
    if s in FAILING:
        return util.red(w)
    if s in ("missing", "error", "new", "known", "skip", "empty"):
        return util.yellow(w)
    return util.green(w)


def case_line(c):
    t = util.fmt_secs(c.wallSeconds) if c.wallSeconds is not None else ""
    extra = ""
    if c.failed:
        fc = c.failed_checks()
        if fc:
            extra = " - " + ", ".join("%s" % x.get("name") for x in fc[:4])
        elif c.error:
            extra = " - " + str(c.error).splitlines()[0][:140]
    elif c.status == "missing":
        extra = " - " + str(c.error)
    return "  %-7s %-52s %7s%s" % (status_colored(c.status), c.id, t, extra)


def build(ctx, command, argv, tiers, started, extra=None):
    word, code = run_verdict(tiers)
    counts = {}
    for t in tiers:
        for c in t.cases:
            counts[c.status] = counts.get(c.status, 0) + 1
    rep = {
        "runId": ctx.run_id, "command": command, "argv": argv, "verdict": word, "exitCode": code,
        "counts": counts, "started": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(started)),
        "seconds": round(time.time() - started, 2), "repo": ctx.repo, "dist": ctx.dist,
        "profile": ctx.profile_name, "runDir": ctx.run_dir, "timeoutScale": ctx.timeout_scale,
        "tiers": [t.to_json() for t in tiers],
    }
    rep.update(extra or {})
    return rep


def write(ctx, rep):
    util.write_json(os.path.join(ctx.run_dir, "report.json"), rep)
    md = summary_md(rep)
    with open(os.path.join(ctx.run_dir, "summary.md"), "w", encoding="utf-8") as f:
        f.write(md)
    return md


def _abs(case, p):
    if not p:
        return p
    if os.path.isabs(p):
        return p
    return os.path.join(case.get("outDir") or "", p)


def verdict_line(rep):
    c = rep.get("counts", {})
    failed = sum(v for k, v in c.items() if k in FAILING)
    parts = ["%d failed" % failed] if failed else []
    parts.append("%d passed" % c.get("pass", 0))
    for k in ("missing", "known", "new", "skip"):
        if c.get(k):
            parts.append("%d %s" % (c[k], k))
    return "sbtest %s: %s (%s) in %s - %s" % (rep["command"], rep["verdict"], ", ".join(parts),
                                               util.fmt_secs(rep["seconds"]),
                                               os.path.join(rep.get("runDir") or "", "summary.md"))


def summary_md(rep):
    L = []
    L.append("# sbtest %s: %s" % (rep["command"], rep["verdict"]))
    L.append("")
    L.append("- run: `%s` (%s, %s)" % (rep["runId"], rep["started"], util.fmt_secs(rep["seconds"])))
    L.append("- tree: `%s`  dist: `%s`  profile: `%s`" % (rep["repo"], rep["dist"], rep["profile"]))
    L.append("- counts: %s" % ", ".join("%s=%d" % kv for kv in sorted(rep["counts"].items())))
    L.append("- verdict meaning: PASS = nothing failed; FAIL = a test failed; INCOMPLETE = a tier could not run "
             "(binary missing / infrastructure error), treat as not verified.")
    L.append("")
    failures = [(t, c) for t in rep["tiers"] for c in t["cases"] if c["status"] in FAILING]
    missing = [(t, c) for t in rep["tiers"] for c in t["cases"] if c["status"] == "missing"]
    if failures:
        L.append("## Failures (%d)" % len(failures))
        L.append("")
        for t, c in failures:
            L += _case_md(c)
    else:
        L.append("## Failures: none")
        L.append("")
    if missing:
        L.append("## Not run (missing prerequisites)")
        L.append("")
        for t, c in missing:
            L.append("- [%s] `%s`: %s" % (t["tier"], c["id"], c.get("error")))
        L.append("")
    notes = []
    for t in rep["tiers"]:
        for n in t.get("notes", []):
            notes.append("[%s] %s" % (t["tier"], n))
        for c in t["cases"]:
            if c["status"] in ("known", "new"):
                notes.append("[%s] %s `%s`: %s" % (t["tier"], c["status"].upper(), c["id"],
                                                    "; ".join(c.get("notes") or []) or (c.get("error") or "")))
            elif c.get("notes") and c["status"] not in FAILING:
                for n in c["notes"][:15]:
                    notes.append("[%s] `%s`: %s" % (t["tier"], c["id"], n))
                if len(c["notes"]) > 15:
                    notes.append("[%s] `%s`: ... %d more notes in report.json" % (t["tier"], c["id"], len(c["notes"]) - 15))
    if notes:
        L.append("## Notes")
        L.append("")
        L += ["- " + n for n in notes]
        L.append("")
    L.append("## Results")
    L.append("")
    L.append("| tier | id | status | time | metrics |")
    L.append("|---|---|---|---|---|")
    for t in rep["tiers"]:
        for c in t["cases"]:
            if c["status"] in FAILING:
                continue
            m = c.get("metrics") or {}
            ms = ", ".join("%s=%s" % (k, _num(v)) for k, v in list(m.items())[:5])
            L.append("| %s | %s | %s | %s | %s |" % (t["tier"], c["id"], c["status"],
                                                     util.fmt_secs(c.get("wallSeconds")), ms))
    L.append("")
    shots = []
    for t in rep["tiers"]:
        for c in t["cases"]:
            vis = {v.get("shot"): v for v in c.get("visual") or []}
            for a in c.get("artifacts") or []:
                if (a.get("type") or "") != "screenshot":
                    continue
                p = a.get("path") or ""
                if p and not os.path.isabs(p):
                    p = os.path.join(c.get("outDir") or "", p)
                st = (vis.get(a.get("name")) or {}).get("status", "uncompared")
                shots.append("| %s | %s | %s | `%s` |" % (c["id"], a.get("name"), st, p))
    if shots:
        L.append("## Screenshots (open with an image viewer / the Read tool)")
        L.append("")
        L.append("| scenario | shot | visual | path |")
        L.append("|---|---|---|---|")
        L += shots
        L.append("")
    L.append("## Tier timings")
    L.append("")
    for t in rep["tiers"]:
        L.append("- %s: %s in %s %s" % (t["tier"], t["status"], util.fmt_secs(t.get("seconds")), t.get("counts")))
    L.append("")
    if failures:
        L.append("## Re-run failures")
        L.append("")
        L.append("```sh")
        seen = set()
        for t, c in failures:
            if c.get("rerun") and c["rerun"] not in seen:
                seen.add(c["rerun"])
                L.append(c["rerun"])
        L.append("```")
        L.append("")
    return "\n".join(L)


def _num(v):
    if isinstance(v, float):
        return "%.4g" % v
    if isinstance(v, (dict, list)):
        return json.dumps(v)[:60]
    return str(v)


def _case_md(c):
    L = ["### [%s] %s: %s" % (c["tier"], c["id"], c["status"].upper())]
    if c.get("error"):
        err = str(c["error"]).strip()
        if "\n" in err:
            L.append("- error:")
            L.append("```")
            L += err.splitlines()[:30]
            L.append("```")
        else:
            L.append("- error: %s" % err)
    for k in ("exit", "seed", "ticks", "file", "peakRssMB"):
        if c.get(k) not in (None, ""):
            L.append("- %s: %s" % (k, c[k]))
    fc = [x for x in c.get("checks") or [] if not x.get("ok", True)]
    if fc:
        L.append("- failed checks:")
        for x in fc[:25]:
            tick = (" @tick %s" % x["tick"]) if x.get("tick") is not None else ""
            L.append("  - `%s`%s: %s" % (x.get("name"), tick, x.get("msg") or ""))
        if len(fc) > 25:
            L.append("  - ... %d more" % (len(fc) - 25))
    for v in c.get("visual") or []:
        if v.get("status") == "fail":
            L.append("- visual `%s`: %s; heatmap `%s`, side-by-side `%s`" % (
                v.get("shot"), v.get("reason"), v.get("images", {}).get("heatmap"), v.get("images", {}).get("sideBySide")))
    for p in c.get("perf") or []:
        if p.get("status") == "regressed":
            L.append("- perf `%s`: %s vs baseline %s (%+.1f%%, tolerance %s%%, %s is better)" % (
                p["metric"], _num(p["current"]), _num(p["baseline"]), p["deltaPct"], p["tolerancePct"], p["better"]))
    el = c.get("engineLog") or {}
    if el.get("errors"):
        L.append("- engine log: %d errors, %d warnings; first errors:" % (el["errors"], el.get("warnings", 0)))
        L.append("```")
        L += el.get("errorExcerpts", [])[:8]
        L.append("```")
    if c.get("stackTrace"):
        L.append("- stack trace / fatal lines (first 16):")
        L.append("```")
        L += [x[:220] for x in c["stackTrace"][:16]]
        L.append("```")
    if c.get("output"):
        outl = c["output"]
        if c.get("stackTrace"):
            outl = [x for x in outl if not x.lstrip().startswith("#")]
        if outl:
            L.append("- test output (tail):")
            L.append("```")
            L += [x[:300] for x in outl[-12:]]
            L.append("```")
    if c.get("logTail") and c["status"] in ("crash", "timeout", "error"):
        L.append("- log tail:")
        L.append("```")
        L += c["logTail"][-15:]
        L.append("```")
    if c.get("log"):
        L.append("- scenario log (last lines): " + " | ".join(str(x) for x in c["log"][-5:]))
    arts = c.get("artifacts") or []
    if arts:
        L.append("- artifacts: " + ", ".join("%s `%s`" % (a.get("name") or a.get("type"), _abs(c, a.get("path"))) for a in arts[:12]))
    for n in c.get("notes") or []:
        L.append("- note: %s" % n)
    if c.get("outDir"):
        L.append("- outDir: `%s`" % c["outDir"])
    if c.get("rerun"):
        L.append("- re-run: `%s`" % c["rerun"])
    L.append("")
    return L


def print_console(rep, out):
    failures = [c for t in rep["tiers"] for c in t["cases"] if c["status"] in FAILING]
    if failures:
        out("")
        out(util.red("Failures:"))
        for c in failures[:30]:
            fc = [x for x in c.get("checks") or [] if not x.get("ok", True)]
            first = (fc[0].get("name") + ": " + str(fc[0].get("msg") or "")) if fc else (str(c.get("error") or "").splitlines() or [""])[0]
            out("  [%s] %s %s: %s" % (c["tier"], c["id"], c["status"].upper(), first[:200]))
            if c.get("rerun"):
                out("      re-run: %s" % c["rerun"])
        if len(failures) > 30:
            out("  ... %d more in summary.md" % (len(failures) - 30))
    out("")
    line = verdict_line(rep)
    out(util.red(line) if rep["verdict"] == "FAIL" else (util.yellow(line) if rep["verdict"] != "PASS" else util.green(line)))


def load(ctx, which="latest"):
    if os.path.isabs(which) and os.path.isdir(which):
        d = which
    else:
        d = os.path.join(ctx.out_root, which)
    path = os.path.join(d, "report.json")
    rep = util.read_json(path)
    if rep is None:
        raise FileNotFoundError("no report at %s" % path)
    return rep, d


def tiers_from(rep):
    return [TierResult.from_json(t) for t in rep["tiers"]]
